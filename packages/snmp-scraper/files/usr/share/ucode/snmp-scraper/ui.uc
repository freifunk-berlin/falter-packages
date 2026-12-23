import { scrape } from 'snmp-scraper';

const BARS = [' ', '▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'];

function now_str() {
	let tm = localtime();
	return sprintf("%02d:%02d:%02d", tm.hour, tm.min, tm.sec);
}

export function sparkline(vals, max_val) {
	if (max_val <= 0) max_val = 1;
	let out = '';
	for (let v in vals) {
		let idx = int((v / max_val) * 8);
		if (idx < 0) idx = 0;
		if (idx > 8) idx = 8;
		out += BARS[idx];
	}
	return out;
};

export function fmt_rate(mbps) {
	if (mbps >= 1000) return sprintf("%6.2f Gbps", mbps / 1000.0);
	if (mbps >= 1)    return sprintf("%6.2f Mbps", mbps);
	return sprintf("%6.1f kbps", mbps * 1000.0);
};

export function print_target_ports(targets, profiles, community) {
	for (let t in targets) {
		let res = scrape(t.host, profiles, { community, timeout_ms: 1500 });
		if (!res || res.error) {
			warn(sprintf("Error polling %s: %s\n", t.host, res ? res.error : "unknown"));
			continue;
		}

		printf("Host: %s (%s) [%s] | Profile: %s\n",
			res.synopsys?.hostname || t.host,
			res.synopsys?.model || 'unknown',
			t.host,
			res.metadata?._device_profile);
		printf("--------------------------------------------------------------------------------\n");

				let c = res.counter || {};
		let g = res.gauge || {};

		let rf_tx = c.rf_sta_tx_bytes || {};
		let rf_rx = c.rf_sta_rx_bytes || {};
		if (length(keys(rf_tx)) > 0 || length(keys(rf_rx)) > 0) {
			printf("Wireless Links (rf_sta_*):\n");
			let seen = {};
			for (let k in keys(rf_tx)) seen[k] = true;
			for (let k in keys(rf_rx)) seen[k] = true;
			for (let k in sort(keys(seen))) {
				printf("  %-28s  TX: %10.2f MB | RX: %10.2f MB\n",
					k, (rf_tx[k] || 0) / 1048576.0, (rf_rx[k] || 0) / 1048576.0);
			}
			printf("\n");
		}

		let if_tx = c.if_tx_bytes || {};
		let if_rx = c.if_rx_bytes || {};
		let if_st = g.if_oper_status || {};
		let if_sp = g.if_speed || {};
		let all_ifs = {};
		for (let k in keys(if_tx)) all_ifs[k] = true;
		for (let k in keys(if_rx)) all_ifs[k] = true;
		for (let k in keys(if_st)) all_ifs[k] = true;

		if (length(keys(all_ifs)) > 0) {
			printf("Interfaces (if_*):\n");
			for (let k in sort(keys(all_ifs))) {
				let state = (if_st[k] == 1) ? 'UP  ' : (if_st[k] != null ? 'DOWN' : '    ');
				let mbps = (if_sp[k] != null && if_sp[k] > 0) ? sprintf("%6.0f Mbps", if_sp[k] / 1000.0) : '          -';
				printf("  %-28s  [%s] %s  TX: %10.2f MB | RX: %10.2f MB\n",
					k, state, mbps, (if_tx[k] || 0) / 1048576.0, (if_rx[k] || 0) / 1048576.0);
			}
		} else {
			printf("No wireless links or interfaces found.\n");
		}
		printf("\n");
	}
};

export function render_dashboard(samples, interval) {
	let ts = now_str();
	printf("\033[2J\033[H");
	printf("SNMP Live Monitor (%d target%s | Interval: %gs | %s) — Ctrl+C to exit\n",
		length(samples), length(samples) == 1 ? "" : "s", interval, ts);
	printf("================================================================================\n");

	for (let s in samples) {
		if (s.error) {
			printf("[%s] %s\n", ts, s.error);
		} else {
			printf("%s (%s) [%s] | Target: %s | Tot: %.1f/%.1f MB\n",
				s.hostname, s.model, s.host, s.label, s.total_tx_mb, s.total_rx_mb);
			if (!s.has_data) {
				printf("  Collecting baseline sample...\n");
			} else {
				printf("  TX %s (pk %s) |%s|\n", fmt_rate(s.tx_mbps), fmt_rate(s.max_tx), sparkline(s.tx_hist, s.max_tx));
				printf("  RX %s (pk %s) |%s|\n", fmt_rate(s.rx_mbps), fmt_rate(s.max_rx), sparkline(s.rx_hist, s.max_rx));
			}
		}
		printf("--------------------------------------------------------------------------------\n");
	}
};

export function print_table(headers, rows, footer) {
	let widths = map(headers, h => length(sprintf("%s", h)));
	for (let r in rows) {
		for (let i = 0; i < length(headers); i++) {
			let len = length(sprintf("%s", r[i] ?? ''));
			if (len > widths[i]) widths[i] = len;
		}
	}

	let pad = (str, w) => {
		let s = sprintf("%s", str ?? '');
		while (length(s) < w) s += ' ';
		return s;
	};

	let fmt_row = (cols) => {
		let parts = [];
		for (let i = 0; i < length(headers); i++) {
			let val = sprintf("%s", cols[i] ?? '');
			push(parts, (i == length(headers) - 1) ? val : pad(val, widths[i]));
		}
		return join("  ", parts);
	};

	let hdr_line = fmt_row(headers);
	let sep = '';
	for (let i = 0; i < length(hdr_line); i++) sep += '-';

	printf("%s\n%s\n", hdr_line, sep);
	for (let r in rows) {
		printf("%s\n", fmt_row(r));
	}
	printf("%s\n", sep);
	if (footer) printf("%s\n", footer);
};

function fmt_bytes(b) {
	if (b >= 1073741824) return sprintf("%.2f GB", b / 1073741824.0);
	if (b >= 1048576)    return sprintf("%.2f MB", b / 1048576.0);
	if (b >= 1024)       return sprintf("%.1f KB", b / 1024.0);
	return sprintf("%d B", b);
}

export function render_summary(summaries) {
	printf("\n\nSNMP Monitor Session Summary\n");
	let rows = map(summaries, s => [
		sprintf("%s (%s)", s.hostname, s.host),
		s.label,
		sprintf("%.1fs (%d)", s.elapsed, s.samples),
		fmt_bytes(s.tx_bytes),
		fmt_bytes(s.rx_bytes),
		trim(fmt_rate(s.avg_tx_mbps)),
		trim(fmt_rate(s.avg_rx_mbps)),
		trim(fmt_rate(s.peak_tx_mbps)),
		trim(fmt_rate(s.peak_rx_mbps))
	]);

	print_table(
		["HOST", "TARGET", "DURATION", "TX TOTAL", "RX TOTAL", "TX AVG", "RX AVG", "TX PEAK", "RX PEAK"],
		rows,
		null
	);
};
