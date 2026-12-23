import { readfile, lsdir, stat } from 'fs';
import * as rtnl from 'rtnl';
import * as socket from 'socket';
import * as ubus from 'ubus';
import { create_session } from 'snmp-client';
import { detect_device, detect_snmp_version, resolve_metadata, resolve_wireless } from 'snmp-scraper.metadata';

export function load_profiles(path) {
	let st = stat(path);
	if (!st) return null;

	if (st.type == 'file') {
		let raw = readfile(path);
		return raw ? json(raw) : null;
	}

	if (st.type != 'directory') return null;

	let dir = rtrim(path, '/');
	let entries = lsdir(dir);
	if (!entries) return null;

	let profiles = {};
	for (let file in entries) {
		let m = match(file, /^profile_(.+)\.json$/);
		if (!m) continue;

		let raw = readfile(dir + '/' + file);
		if (!raw) continue;

		let parsed;
		try {
			parsed = json(raw);
		} catch (e) {
			warn(sprintf("JSON syntax error in %s/%s: %s\n", dir, file, e));
			continue;
		}

		if (parsed) {
			let profile_name = parsed.name || m[1];
			profiles[profile_name] = parsed;
		}
	}

	return length(keys(profiles)) > 0 ? profiles : null;
};

export function scrape(host, profiles, opts) {
	opts = opts || {};
	let community = opts.community || 'public';
	let timeout_ms = opts.timeout_ms || 1500;
	let debug = !!opts.debug;

	let ctx = create_session(host, community, timeout_ms, debug);
	if (!ctx) return { error: 'Failed to open UDP socket to ' + host };

	ctx.log("UDP socket initialized: local=%J peer=%J", ctx.sock.sockname(), ctx.sock.peername());

	let profile_name = opts.profile;
	if (profile_name) {
		if (!exists(profiles, profile_name)) {
			ctx.sock.close();
			return { error: sprintf("Could not resolve profile '%s'", profile_name) };
		}
		if (!detect_snmp_version(ctx)) {
			ctx.sock.close();
			return { error: sprintf("No SNMP response from %s", host) };
		}
	} else {
		profile_name = detect_device(ctx, profiles);
		if (!profile_name || !exists(profiles, profile_name)) {
			ctx.sock.close();
			return { error: sprintf("Could not resolve profile '%s'", profile_name) };
		}
	}

	let hostname = ctx.get('.1.3.6.1.2.1.1.5.0', false);
	let profile_obj = profiles[profile_name];
	let meta = resolve_metadata(ctx, profile_obj);
	let wireless = resolve_wireless(ctx, profile_obj);

	let defs = (type(profile_obj) == 'array') ? profile_obj : (profile_obj.metrics || []);
	let label_cache = {};
	let peer = ctx.sock.peername();
	let peer_ip = (peer && peer.address) ? peer.address : host;

	let output = {
		synopsys: {
			hostname: hostname != null ? sprintf("%s", hostname) : null,
			ip: peer_ip,
			model: meta.model,
			model_name: meta.model_name,
			firmware: meta.firmware,
			kernel: meta.kernel
		},
		metadata: {
			_device_profile: profile_name,
			_snmp_version: ctx.ver == 0 ? 'v1' : 'v2c'
		},
		wireless
	};

	let apply_value_map = (v, vmap) => {
		if (!vmap || v == null) return v;
		let k = sprintf("%s", v);
		return exists(vmap, k) ? vmap[k] : v;
	};

	let set_metric = (def, val) => {
		if (def.group) {
			if (type(output[def.group]) != 'object')
				output[def.group] = {};
			output[def.group][def.name] = val;
		} else {
			output[def.name] = val;
		}
	};

	for (let d in defs) {
		ctx.log("--- Metric: %s (table=%s) ---", d.name, d.table);
		let scale = d.scale || 1;

		if (!d.table) {
			let val = null;
			let active_scale = scale;
			for (let entry in d.oids) {
				let target_oid = (type(entry) == 'object') ? entry.oid : entry;
				let entry_scale = (type(entry) == 'object' && entry.scale != null) ? entry.scale : scale;
				let v = ctx.get(target_oid, true);
				if (v != null) {
					val = v;
					active_scale = entry_scale;
					break;
				}
			}
			if (val != null) {
				let out_val = (type(val) == 'int' || type(val) == 'double') ? val * active_scale : val;
				set_metric(d, apply_value_map(out_val, d.value_map));
			}
		} else {
			let walked_cols = map(d.oids, o => ctx.walk(o, true));
			let first_col = slice(walked_cols, 0, 1)[0] || {};
			let active_label_oid = d.label_oid;
			let active_override_oid = d.label_override_oid;

			// Fallback table support (e.g., MikroTik 60G AP .8.1 vs Client .9.1)
			if (length(keys(first_col)) == 0 && d.fallback) {
				walked_cols = map(d.fallback.oids, o => ctx.walk(o, true));
				first_col = slice(walked_cols, 0, 1)[0] || {};
				if (d.fallback.label_oid) active_label_oid = d.fallback.label_oid;
				if (exists(d.fallback, 'label_override_oid')) active_override_oid = d.fallback.label_override_oid;
			}

			if (active_label_oid && !exists(label_cache, active_label_oid)) {
				label_cache[active_label_oid] = ctx.walk(active_label_oid, false);
			}
			let labels = active_label_oid ? label_cache[active_label_oid] : {};

			// Optional index-based override (e.g., replace wlan60-1 with peer MAC)
			if (active_override_oid && !exists(label_cache, active_override_oid)) {
				label_cache[active_override_oid] = ctx.walk(active_override_oid, false);
			}
			let label_overrides = active_override_oid ? label_cache[active_override_oid] : {};

			// Secondary index-based override (e.g., MikroTik AP .8.1.5 when .9.1.3 is empty)
			if (d.label_fallback_override_oid && !exists(label_cache, d.label_fallback_override_oid)) {
				label_cache[d.label_fallback_override_oid] = ctx.walk(d.label_fallback_override_oid, false);
			}
			let label_fallback_overrides = d.label_fallback_override_oid ? label_cache[d.label_fallback_override_oid] : {};

			// Optional secondary lookup table (e.g., MAC -> Neighbor Identity)
			let label_lookup = null;
			if (d.label_map_key_oid && d.label_map_val_oid) {
				let cache_key = d.label_map_key_oid + '->' + d.label_map_val_oid;
				if (!exists(label_cache, cache_key)) {
					let keys_tbl = ctx.walk(d.label_map_key_oid, false);
					let vals_tbl = ctx.walk(d.label_map_val_oid, false);
					let map_obj = {};
					for (let k_idx, k_val in keys_tbl) {
						if (k_val != null && exists(vals_tbl, k_idx) && length(trim(sprintf("%s", vals_tbl[k_idx]))) > 0) {
							map_obj[lc(trim(sprintf("%s", k_val)))] = trim(sprintf("%s", vals_tbl[k_idx]));
						}
					}
					label_cache[cache_key] = map_obj;
				}
				label_lookup = label_cache[cache_key];
			}

			let table_res = {};
			let filter_rx = d.label_filter_regex ? regexp(d.label_filter_regex, 'i') : null;
			let exclude_rx = d.label_exclude_regex ? regexp(d.label_exclude_regex, 'i') : null;

			for (let idx, val in first_col) {
				if (d.omit_zero && (val == null || val == 0)) continue;

				let orig_lbl = exists(labels, idx) ? sprintf("%s", labels[idx]) : '';
				if (length(orig_lbl) == 0 && match(idx, /^[0-9]+\.([0-9]+)$/)) {
					let short_idx = replace(idx, /^[0-9]+\./, '');
					if (exists(labels, short_idx)) orig_lbl = sprintf("%s", labels[short_idx]);
				}

				if (filter_rx && !match(orig_lbl, filter_rx)) continue;
				if (exclude_rx && match(orig_lbl, exclude_rx)) continue;

				let override_val = null;
				if (exists(label_overrides, idx) && length(sprintf("%s", label_overrides[idx])) > 0) {
					override_val = label_overrides[idx];
				} else if (exists(label_fallback_overrides, idx) && length(sprintf("%s", label_fallback_overrides[idx])) > 0) {
					override_val = label_fallback_overrides[idx];
				} else if (active_override_oid && match(orig_lbl, /^wlan60/i)) {
					for (let o_idx, o_val in label_overrides) {
						if (o_val != null && length(sprintf("%s", o_val)) > 0) {
							override_val = o_val;
							break;
						}
					}
				}

				let raw_lbl = (override_val != null)
					? override_val
					: (length(orig_lbl) > 0 ? orig_lbl : null);

				let instance_name = (raw_lbl != null && length(sprintf("%s", raw_lbl)) > 0)
					? sprintf("%s", raw_lbl)
					: idx;

				if (label_lookup) {
					let norm = lc(trim(instance_name));
					if (exists(label_lookup, norm)) instance_name = label_lookup[norm];
				}

				if (length(walked_cols) == 1) {
					let out_val = (type(val) == 'int' || type(val) == 'double') ? val * scale : val;
					table_res[instance_name] = apply_value_map(out_val, d.value_map);
				} else {
					table_res[instance_name] = map(walked_cols, col => {
						let v = col[idx];
						let out_val = (type(v) == 'int' || type(v) == 'double') ? v * scale : v;
						return apply_value_map(out_val, d.value_map);
					});
				}
			}
			set_metric(d, table_res);
		}
	}

	ctx.sock.close();
	ctx.log("Done.");
	return output;
};

function ip_to_int(ip) {
	let p = map(split(ip, '.'), (o) => int(o));
	if (length(p) != 4) return null;
	return ((p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3]) & 0xffffffff;
}

function int_to_ip(n) {
	return sprintf('%d.%d.%d.%d',
		(n >> 24) & 0xff,
		(n >> 16) & 0xff,
		(n >> 8) & 0xff,
		n & 0xff
	);
}

function asn1_tlv(tag, val) {
	let len = length(val);
	let len_bytes;

	if (len < 0x80) {
		len_bytes = chr(len);
	} else if (len <= 0xff) {
		len_bytes = chr(0x81, len);
	} else {
		len_bytes = chr(0x82, (len >> 8) & 0xff, len & 0xff);
	}

	return chr(tag) + len_bytes + val;
}

function build_snmp_get(version, community, req_id) {
	let oid_bytes = "\x2b\x06\x01\x02\x01\x01\x01\x00";
	let oid_tlv = asn1_tlv(0x06, oid_bytes);
	let null_tlv = "\x05\x00";

	let varbind = asn1_tlv(0x30, oid_tlv + null_tlv);
	let varbind_list = asn1_tlv(0x30, varbind);

	let req_id_bytes = chr(
		(req_id >> 24) & 0xff,
		(req_id >> 16) & 0xff,
		(req_id >> 8) & 0xff,
		req_id & 0xff
	);
	let req_id_tlv = asn1_tlv(0x02, req_id_bytes);
	let err_stat_tlv = "\x02\x01\x00";
	let err_idx_tlv = "\x02\x01\x00";

	let pdu = asn1_tlv(0xa0, req_id_tlv + err_stat_tlv + err_idx_tlv + varbind_list);
	let version_tlv = asn1_tlv(0x02, chr(version));
	let comm_tlv = asn1_tlv(0x04, community);

	return asn1_tlv(0x30, version_tlv + comm_tlv + pdu);
}

function extract_version(buf) {
	let idx = index(buf, "\x02\x01");
	if (idx < 0 || idx + 2 >= length(buf))
		return 'v?';

	let ver = ord(buf, idx + 2);
	if (ver == 0) return 'v1';
	if (ver == 1) return 'v2c';
	return `v${ver}`;
}

function extract_sysdescr(buf) {
	let oid_marker = "\x06\x08\x2b\x06\x01\x02\x01\x01\x01\x00";
	let idx = index(buf, oid_marker);
	if (idx < 0)
		return null;

	let pos = idx + length(oid_marker);
	if (pos + 2 > length(buf) || ord(buf, pos) != 0x04)
		return null;

	let len_byte = ord(buf, pos + 1);
	let val_start = pos + 2;
	let val_len = len_byte;

	if (len_byte == 0x81 && pos + 3 <= length(buf)) {
		val_len = ord(buf, pos + 2);
		val_start = pos + 3;
	} else if (len_byte == 0x82 && pos + 4 <= length(buf)) {
		val_len = (ord(buf, pos + 2) << 8) | ord(buf, pos + 3);
		val_start = pos + 4;
	}

	let raw = substr(buf, val_start, val_len);
	return replace(raw, /[\r\n\t]+/g, ' ');
}

export function discover(opts) {
	opts = opts || {};
	let community = opts.community || 'public';
	let timeout_ms = opts.timeout_ms || 1500;
	let min_prefix = opts.min_prefix || 22;
	let profiles = opts.profiles || null;
	let debug = !!opts.debug;
	let log = debug ? (fmt, ...args) => warn(sprintf("[DISCOVER] " + fmt + "\n", ...args)) : () => {};

	let targets = [];
	let seen_ips = {};
	let seen_subnets = {};
	let local_ips = {};

	let add_target = (ip) => {
		if (!local_ips[ip] && !seen_ips[ip]) {
			seen_ips[ip] = true;
			push(targets, ip);
		}
	};

	let add_subnet = (cidr, dev) => {
		let parts = split(cidr, '/');
		let ip_str = parts[0];
		let prefix = length(parts) > 1 ? int(parts[1]) : 32;

		// Skip loopback and all /32 networks
		if (!ip_str || substr(ip_str, 0, 4) == '127.' || prefix >= 32)
			return;

		// Guard against huge scans on overly broad masks
		if (prefix < min_prefix)
			prefix = min_prefix;

		let mask = (0xffffffff << (32 - prefix)) & 0xffffffff;
		let ip_int = ip_to_int(ip_str);
		if (ip_int == null) return;
		let net_int = (ip_int & mask) & 0xffffffff;
		let bcast_int = (net_int | (~mask & 0xffffffff)) & 0xffffffff;
		let subnet_key = `${int_to_ip(net_int)}/${prefix}`;

		if (seen_subnets[subnet_key])
			return;
		seen_subnets[subnet_key] = true;

		log("Scanning %s (via %s)...", subnet_key, dev || 'unknown');

		if (prefix == 31) {
			add_target(int_to_ip(net_int));
			add_target(int_to_ip(bcast_int));
		} else {
			for (let h = net_int + 1; h < bcast_int; h++)
				add_target(int_to_ip(h));
		}
	};

	// 0. Identify Linux netdevs configured via DHCP in OpenWrt netifd
	let dhcp_devs = {};
	let ubus_conn = ubus.connect();
	if (ubus_conn) {
		let dump = ubus_conn.call('network.interface', 'dump');
		if (dump && type(dump.interface) == 'array') {
			for (let iface_obj in dump.interface) {
				if (iface_obj.proto == 'dhcp') {
					if (iface_obj.l3_device) dhcp_devs[iface_obj.l3_device] = true;
					if (iface_obj.device) dhcp_devs[iface_obj.device] = true;
				}
			}
		}
		ubus_conn.disconnect();
	}

	// 1. Collect all local static interface addresses via netlink
	let addrs = rtnl.request(rtnl.const.RTM_GETADDR, rtnl.const.NLM_F_DUMP, {
		family: rtnl.const.AF_INET
	});
	if (!addrs) return { error: `Failed to query local addresses: ${rtnl.error()}` };

	for (let entry in addrs) {
		if (opts.iface && entry.dev != opts.iface) continue;
		if (entry.local)
			local_ips[entry.local] = true;

		if (entry.dev && dhcp_devs[entry.dev]) {
			log("Skipping DHCP interface %s...", entry.dev);
			continue;
		}

		let cidr = entry.address || entry.local;
		if (cidr)
			add_subnet(cidr, entry.dev);
	}

	// 2. Also inspect directly attached non-/32 static routes (skip DHCP routes: RTPROT_DHCP = 16)
	let routes = rtnl.request(rtnl.const.RTM_GETROUTE, rtnl.const.NLM_F_DUMP, {
		family: rtnl.const.AF_INET
	});
	if (routes) {
		for (let r in routes) {
			if (r.gateway || !r.dst || r.type != 1 || r.protocol == 16)
				continue;
			if (opts.iface && r.oif != opts.iface) continue;
			if (r.oif && dhcp_devs[r.oif]) continue;
			add_subnet(r.dst, r.oif || 'route');
		}
	}

	if (length(targets) == 0)
		return [];

	// 3. Create UDP socket and send both SNMPv1 and SNMPv2c probes
	let sock = socket.create(socket.AF_INET, socket.SOCK_DGRAM);
	if (!sock) return { error: `Socket creation failed: ${socket.error()}` };

	let pkt_v1 = build_snmp_get(0, community, 0x13370001);
	let pkt_v2 = build_snmp_get(1, community, 0x13370002);
	let found = {};

	for (let ip in targets) {
		sock.send(pkt_v1, 0, { address: ip, port: 161 });
		sock.send(pkt_v2, 0, { address: ip, port: 161 });
	}

	// 4. Collect responses until timeout
	while (true) {
		let events = socket.poll(timeout_ms, [ sock, socket.POLLIN ]);
		if (!events || length(events) == 0 || !(events[0][1] & socket.POLLIN))
			break;

		let peer = {};
		let data = sock.recv(2048, 0, peer);
		if (!data || !peer.address)
			continue;

		let sender = peer.address;
		let ver = extract_version(data);
		let descr = extract_sysdescr(data);

		if (descr != null) {
			if (!found[sender]) {
				found[sender] = { versions: [ ver ], descr };
			} else if (!(ver in found[sender].versions)) {
				push(found[sender].versions, ver);
			}
		}
	}
	sock.close();

	// 5. Build sorted result list with IP, supported SNMP versions, and matched profile
	let results = [];
	for (let ip in sort(keys(found))) {
		let info = found[ip];
		let profile = null;

		if (profiles) {
			let ver = ('v2c' in info.versions) ? 1 : 0;
			let ctx = create_session(ip, community, timeout_ms, false, ver);
			if (ctx) {
				ctx.sys_descr = info.descr;
				profile = detect_device(ctx, profiles, info.descr);
				ctx.sock.close();
			}
		}

		push(results, {
			ip,
			snmp_versions: info.versions,
			profile
		});
	}

	return results;
};
