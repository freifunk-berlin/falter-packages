function matches_rule(ctx, rule, oid_str, sys_descr) {
	if (!rule) return false;

	let has_meta = (rule.oid_prefixes && length(rule.oid_prefixes) > 0) || rule.descr_regex;
	if (has_meta) {
		let meta_ok = false;
		for (let p in (rule.oid_prefixes || [])) {
			if (index(oid_str, p) == 0) { meta_ok = true; break; }
		}
		if (!meta_ok && rule.descr_regex && match(sys_descr, regexp(rule.descr_regex, 'i'))) {
			meta_ok = true;
		}
		if (!meta_ok) return false;
	}

	if (rule.probe_get && ctx.get(rule.probe_get, true) == null) {
		return false;
	}

	if (rule.probe_walk) {
		let rows = ctx.walk(rule.probe_walk, false);
		if (length(keys(rows)) == 0) return false;

		if (rule.probe_walk_regex) {
			let rx = regexp(rule.probe_walk_regex, 'i');
			let matched = false;
			for (let idx, val in rows) {
				if (match(sprintf("%s", val || ''), rx)) {
					matched = true;
					break;
				}
			}
			if (!matched) return false;
		}
	}

	return true;
}

export function detect_snmp_version(ctx) {
	ctx.log("--- Probing SNMP version ---");
	ctx.ver = 1;
	let sys_oid = ctx.get('.1.3.6.1.2.1.1.2.0', false);

	if (sys_oid == null) {
		ctx.log("SNMPv2c probe failed, falling back to SNMPv1...");
		ctx.ver = 0;
		sys_oid = ctx.get('.1.3.6.1.2.1.1.2.0', false);
	}

	if (sys_oid == null) {
		ctx.log("Device did not respond to SNMPv2c or SNMPv1 sysObjectID probe");
		return null;
	}

	return sprintf("%s", sys_oid);
};

export function detect_device(ctx, profiles) {
	ctx.log("--- Auto-detecting device type and SNMP version ---");
	let oid_str = detect_snmp_version(ctx);
	if (!oid_str) return null;

	ctx.sys_descr = sprintf("%s", ctx.get('.1.3.6.1.2.1.1.1.0', false) || '');
	ctx.log("Detected sysObjectID=%s, sysDescr='%s' (using SNMPv%s)",
		oid_str, ctx.sys_descr, ctx.ver == 0 ? "1" : "2c");

	let names = sort(keys(profiles), (a, b) => (profiles[a].priority ?? 100) - (profiles[b].priority ?? 100));

	for (let name in names) {
		if (matches_rule(ctx, profiles[name].detect, oid_str, ctx.sys_descr)) {
			return name;
		}
	}

	return null;
};

function lookup_string_meta(ctx, oids_field, walk_field) {
	if (oids_field) {
		let candidates = (type(oids_field) == 'array') ? oids_field : [oids_field];
		for (let oid in candidates) {
			let val = ctx.get(oid, false);
			if (val != null && length(trim(sprintf("%s", val))) > 0) {
				return trim(sprintf("%s", val));
			}
		}
	}
	if (walk_field) {
		let rows = ctx.walk(walk_field, false);
		for (let idx, val in rows) {
			if (type(val) == 'string') {
				let s = trim(val);
				if (length(s) > 0) return s;
			}
		}
	}
	return null;
}

function clean_firmware(raw) {
	if (!raw) return null;
	let s = trim(raw);

	let m = match(s, /(^|[^0-9A-Za-z])(v[0-9]+\.[0-9]+(\.[0-9]+)?)/i);
	if (m) return m[2];

	m = match(s, /,[[:space:]]*([0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z]+)?)[[:space:]]*,/);
	if (m) return m[1];

	s = replace(s, /[[:space:]]+Build[[:space:]].*$/i, '');
	s = replace(s, /[[:space:]]*\([^)]*\)$/, '');
	s = replace(s, /[+-][0-9a-fA-F]{7,}.*$/, '');
	return s;
}

function extract_kernel(sys_descr) {
	if (!sys_descr) return null;
	let m = match(sys_descr, /Linux[[:space:]]+([0-9]+\.[0-9]+(\.[0-9]+)?(-[^[:space:]#,]+)?)/i);
	return m ? m[1] : null;
}

export function resolve_metadata(ctx, profile_obj) {
	let sys_descr = ctx.sys_descr ?? sprintf("%s", ctx.get('.1.3.6.1.2.1.1.1.0', false) || '');
	let is_obj = (type(profile_obj) == 'object');

	let raw_fw = is_obj ? lookup_string_meta(ctx, profile_obj.firmware_oids, profile_obj.firmware_walk) : null;
	let firmware = clean_firmware(raw_fw || sys_descr);

	let model = is_obj ? lookup_string_meta(ctx, profile_obj.model_oids, profile_obj.model_walk) : null;
	let rule_model_name = null;
	// 1b. Optional rule-based model inference (e.g., inferring EdgeRouter X vs X SFP from interface list)
	if (!model && profile_obj && type(profile_obj.model_rules) == 'array') {
		for (let rule in profile_obj.model_rules) {
			if (!rule.walk || !rule.model) continue;
			let rows = ctx.walk(rule.walk, false);
			let matched_all = true;
			if (rule.has_all) {
				for (let req in rule.has_all) {
					let rx = regexp(req);
					let found = false;
					for (let idx, val in rows) {
						if (val != null && match(sprintf("%s", val), rx)) { found = true; break; }
					}
					if (!found) { matched_all = false; break; }
				}
			}
			if (matched_all && rule.has_none) {
				for (let forbid in rule.has_none) {
					let rx = regexp(forbid);
					for (let idx, val in rows) {
						if (val != null && match(sprintf("%s", val), rx)) { matched_all = false; break; }
					}
					if (!matched_all) break;
				}
			}
			if (matched_all) {
				model = rule.model;
				if (rule.model_name) rule_model_name = rule.model_name;
				break;
			}
		}
	}

	if (!model && is_obj && profile_obj.model_descr_regex && length(trim(sys_descr)) > 0) {
		let m = match(sys_descr, regexp(profile_obj.model_descr_regex));
		if (m && m[1]) model = trim(m[1]);
	}

	// Resolve marketing/product model_name
	let model_name = is_obj ? lookup_string_meta(ctx, profile_obj.model_name_oids, profile_obj.model_name_walk) : null;
	if (!model_name && rule_model_name) {
		model_name = rule_model_name;
	}
	if (!model_name && is_obj && profile_obj.model_name_descr_regex && length(trim(sys_descr)) > 0) {
		let m = match(sys_descr, regexp(profile_obj.model_name_descr_regex));
		if (m && m[1]) model_name = trim(m[1]);
	}
	if ((!model_name || model_name == model) && model && is_obj && type(profile_obj.model_name_map) == 'object' && exists(profile_obj.model_name_map, model)) {
		model_name = profile_obj.model_name_map[model];
	}
	if (model && is_obj && type(profile_obj.model_map) == 'object' && exists(profile_obj.model_map, model)) {
		if (!model_name) model_name = model;
		model = profile_obj.model_map[model];
	}

	if (!model_name) model_name = model;

	let kernel = extract_kernel(sys_descr);

	return { firmware, model, model_name, kernel };
};

function read_wireless_str(ctx, spec) {
	if (!spec) return null;
	if (type(spec) == 'string') {
		let v = ctx.get(spec, false);
		if (v != null && length(trim(sprintf("%s", v))) > 0) return trim(sprintf("%s", v));
	} else if (type(spec) == 'array') {
		for (let oid in spec) {
			let v = ctx.get(oid, false);
			if (v != null && length(trim(sprintf("%s", v))) > 0) return trim(sprintf("%s", v));
		}
	} else if (type(spec) == 'object') {
		if (spec.oid) {
			let v = ctx.get(spec.oid, false);
			if (v != null && length(trim(sprintf("%s", v))) > 0) return trim(sprintf("%s", v));
		} else if (spec.walk) {
			for (let idx, val in ctx.walk(spec.walk, false)) {
				if (val != null && length(trim(sprintf("%s", val))) > 0) return trim(sprintf("%s", val));
			}
		}
	}
	return null;
}

export function resolve_wireless(ctx, profile_obj) {
	if (type(profile_obj) != 'object' || !profile_obj.wireless) return null;
	let w = profile_obj.wireless;
	let ssid = read_wireless_str(ctx, w.ssid);

	// Method A: Compare AP BSSID against device's own interface MACs (airOS 6/8)
	if (w.ap_mac_oid && w.local_macs_walk) {
		let ap_mac = ctx.get(w.ap_mac_oid, false);
		if (ap_mac != null) {
			let target = lc(trim(sprintf("%s", ap_mac)));
			if (length(target) > 0 && target != '00:00:00:00:00:00') {
				let macs = ctx.walk(w.local_macs_walk, false);
				for (let idx, mac in macs) {
					if (lc(trim(sprintf("%s", mac || ''))) == target) {
						return { mode: 'ap', ssid };
					}
				}
				return { mode: 'client', ssid };
			}
		}
	}

	// Method B: Enum lookup (AF60, Wave, MikroTik 60GHz)
	let raw_mode = null;
	if (type(w.mode) == 'string') {
		raw_mode = ctx.get(w.mode, true);
	} else if (type(w.mode) == 'array') {
		for (let oid in w.mode) {
			let v = ctx.get(oid, true);
			if (v != null) { raw_mode = v; break; }
		}
	} else if (type(w.mode) == 'object') {
		if (w.mode.oid) raw_mode = ctx.get(w.mode.oid, true);
		else if (w.mode.walk) {
			for (let idx, val in ctx.walk(w.mode.walk, true)) {
				if (val != null) { raw_mode = val; break; }
			}
		}
	}

	let mode = null;
	if (raw_mode != null && w.mode_map) {
		let k = sprintf("%s", raw_mode);
		if (exists(w.mode_map, k)) mode = w.mode_map[k];
	}

	return { mode, ssid };
};
