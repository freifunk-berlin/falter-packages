export function parse_oid_str(s) {
	let parts = split(ltrim(s, '.'), '.');
	return map(parts, x => int(x));
};

export function format_oid(arr) {
	return '.' + join('.', arr);
};

function encode_len(len) {
	if (len < 0x80) return chr(len);
	let bytes = '';
	while (len > 0) {
		bytes = chr(len & 0xff) + bytes;
		len >>= 8;
	}
	return chr(0x80 | length(bytes)) + bytes;
}

function tlv(tag, val) {
	return chr(tag) + encode_len(length(val)) + val;
}

function encode_int(num) {
	if (num == 0) return tlv(0x02, '\x00');
	let bytes = '';
	while (num > 0) {
		bytes = chr(num & 0xff) + bytes;
		num >>= 8;
	}
	if (ord(bytes, 0) & 0x80) bytes = '\x00' + bytes;
	return tlv(0x02, bytes);
}

function encode_oid(oid) {
	let out = chr(oid[0] * 40 + oid[1]);
	for (let i = 2; i < length(oid); i++) {
		let v = oid[i];
		if (v == 0) { out += '\x00'; continue; }
		let sub = [];
		while (v > 0) {
			unshift(sub, (v & 0x7f) | (length(sub) ? 0x80 : 0));
			v >>= 7;
		}
		for (let b in sub) out += chr(b);
	}
	return tlv(0x06, out);
}

export function build_packet(ver, community, req_id, pdu_type, oid) {
	let varbind = tlv(0x30, encode_oid(oid) + '\x05\x00');
	let pdu = tlv(pdu_type, encode_int(req_id) + encode_int(0) + encode_int(0) + tlv(0x30, varbind));
	return tlv(0x30, encode_int(ver) + tlv(0x04, community) + pdu);
};

function read_tlv(buf, pos) {
	if (pos >= length(buf)) return null;
	let tag = ord(buf, pos++);
	let len = ord(buf, pos++);
	if (len & 0x80) {
		let n = len & 0x7f;
		len = 0;
		for (let i = 0; i < n; i++) len = (len << 8) | ord(buf, pos++);
	}
	return { tag, val: substr(buf, pos, len), next: pos + len };
}

function decode_oid(bytes) {
	let b0 = ord(bytes, 0);
	let oid = [int(b0 / 40), b0 % 40];
	let val = 0;
	for (let i = 1; i < length(bytes); i++) {
		let b = ord(bytes, i);
		val = (val << 7) | (b & 0x7f);
		if (!(b & 0x80)) {
			push(oid, val);
			val = 0;
		}
	}
	return oid;
}

function decode_ieee754(bytes) {
	if (length(bytes) == 4) return unpack('>f', bytes)[0];
	if (length(bytes) == 8) return unpack('>d', bytes)[0];
	return null;
}

function decode_value(tag, val, coerce_num) {
	if (tag == 0x02 || tag == 0x41 || tag == 0x42 || tag == 0x43 || tag == 0x46) {
		let num = 0;
		let neg = (tag == 0x02 && length(val) > 0 && (ord(val, 0) & 0x80));
		for (let i = 0; i < length(val); i++) {
			num = (num * 256) + ord(val, i);
		}
		if (neg) num -= (1 << (length(val) * 8));
		return num;
	}

	if (tag == 0x06) {
		return format_oid(decode_oid(val));
	}

	if (tag == 0x44) {
		if (length(val) >= 7 && ord(val, 0) == 0x9f && (ord(val, 1) == 0x78 || ord(val, 1) == 0x79)) {
			let flen = ord(val, 2);
			return decode_ieee754(substr(val, 3, flen));
		}
		return decode_ieee754(val);
	}

	if (tag == 0x04) {
		let clean_val = rtrim(val, "\x00");
		let printable = true;
		for (let i = 0; i < length(clean_val); i++) {
			let c = ord(clean_val, i);
			if (c < 32 || c > 126) { printable = false; break; }
		}
		if (printable) {
			let trimmed = trim(clean_val);
			if (coerce_num && match(trimmed, /^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?$/)) {
				return +trimmed;
			}
			return clean_val;
		}
		let hex = [];
		for (let i = 0; i < length(val); i++) push(hex, sprintf("%02x", ord(val, i)));
		return join(':', hex);
	}

	return null;
}

export function parse_response(buf, coerce_num, log) {
	let msg = read_tlv(buf, 0);
	if (!msg) { log("Parse error: empty message"); return null; }
	let ver = read_tlv(msg.val, 0);
	let comm = read_tlv(msg.val, ver.next);
	let pdu = read_tlv(msg.val, comm.next);
	let req_id = read_tlv(pdu.val, 0);
	let err_stat = read_tlv(pdu.val, req_id.next);
	let err_idx = read_tlv(pdu.val, err_stat.next);

	let err = ord(err_stat.val, 0);
	if (err != 0) {
		log("SNMP Agent returned error-status=%d at index=%d", err, ord(err_idx.val, 0));
		return null;
	}

	let vbl = read_tlv(pdu.val, err_idx.next);
	let vb = read_tlv(vbl.val, 0);
	let oid_tlv = read_tlv(vb.val, 0);
	let val_tlv = read_tlv(vb.val, oid_tlv.next);

	if (val_tlv.tag >= 0x80) {
		log("SNMP Exception tag 0x%02x", val_tlv.tag);
		return null;
	}

	return {
		oid: decode_oid(oid_tlv.val),
		tag: val_tlv.tag,
		val: decode_value(val_tlv.tag, val_tlv.val, coerce_num)
	};
};
