import { connect, poll, SOCK_DGRAM, POLLIN, POLLERR } from 'socket';
import { parse_oid_str, format_oid, build_packet, parse_response } from 'snmp-client.ber';

export function create_session(host, community, timeout_ms, debug) {
	let log = debug
		? (fmt, ...args) => warn(sprintf("[DEBUG] " + fmt + "\n", ...args))
		: () => {};

	let sock = connect(host, 161, { socktype: SOCK_DGRAM }, timeout_ms);
	if (!sock) return null;

	let ctx = {
		sock,
		host,
		community,
		timeout_ms,
		ver: 1,
		req_id: 1,
		sys_descr: null,
		log
	};

	ctx.send_and_recv = function(pkt, desc) {
		let sent = sock.send(pkt);
		if (!sent) {
			log("TX FAILED (%s): %s", desc, sock.error());
			return null;
		}
		log("TX %d bytes [SNMPv%s] (%s), waiting up to %dms...",
			sent, ctx.ver == 0 ? "1" : "2c", desc, timeout_ms);

		let events = poll(timeout_ms, [sock, POLLIN | POLLERR]);
		let first_ev = events ? shift(events) : null;
		let revents = first_ev ? first_ev[1] : 0;

		if (!(revents & POLLIN)) {
			log("RX TIMEOUT/ERROR (%s): revents=0x%02x (no reply from %s:161)", desc, revents, host);
			return null;
		}

		let resp = sock.recv(1500);
		if (!resp) {
			log("RX ERROR (%s): %s", desc, sock.error());
			return null;
		}
		log("RX %d bytes (%s)", length(resp), desc);
		return resp;
	};

	ctx.get = function(oid_str, coerce_num) {
		let oid = parse_oid_str(oid_str);
		let pkt = build_packet(ctx.ver, community, ctx.req_id++, 0xA0, oid);
		let resp = ctx.send_and_recv(pkt, "GET " + oid_str);
		if (!resp) return null;

		let parsed = parse_response(resp, coerce_num != false, log);
		if (parsed) {
			log("  -> %s = %J (tag 0x%02x, type=%s)", format_oid(parsed.oid), parsed.val, parsed.tag, type(parsed.val));
			return parsed.val;
		}
		return null;
	};

	ctx.walk = function(base_oid_str, coerce_num) {
		log("WALK start: %s", base_oid_str);
		let base_oid = parse_oid_str(base_oid_str);
		let base_len = length(base_oid);
		let curr_oid = base_oid;
		let rows = {};
		let count = 0;

		while (true) {
			let pkt = build_packet(ctx.ver, community, ctx.req_id++, 0xA1, curr_oid);
			let resp = ctx.send_and_recv(pkt, "GETNEXT " + format_oid(curr_oid));
			if (!resp) break;

			let parsed = parse_response(resp, coerce_num, log);
			if (!parsed || length(parsed.oid) <= base_len) {
				log("  -> Walk ended (end of MIB or shorter OID)");
				break;
			}

			let in_subtree = true;
			for (let i = 0; i < base_len; i++) {
				if (parsed.oid[i] != base_oid[i]) { in_subtree = false; break; }
			}
			if (!in_subtree) {
				log("  -> Walk ended (left subtree at %s)", format_oid(parsed.oid));
				break;
			}

			let idx = join('.', slice(parsed.oid, base_len));
			rows[idx] = parsed.val;
			count++;
			log("  -> Row [%s] = %J (tag 0x%02x, type=%s)", idx, parsed.val, parsed.tag, type(parsed.val));
			curr_oid = parsed.oid;
		}
		log("WALK complete: %s (%d rows)", base_oid_str, count);
		return rows;
	};

	return ctx;
};
