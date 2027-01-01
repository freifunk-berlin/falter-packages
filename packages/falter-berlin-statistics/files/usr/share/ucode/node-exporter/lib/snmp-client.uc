import { glob, readfile } from "fs";

const path = "/tmp/snmpclientbot";

let metrics = {};
let files = glob(path + "/*json");

function get_metric(name, type) {
	if (!metrics[name]) {
		if (type == "gauge")
			metrics[name] = gauge("snmp_" + name);
		else if (type == "counter" )
			metrics[name] = counter("snmp_" + name);
	}
	return metrics[name];
}

for (let file in files) {
	let data = json(readfile(file));

	let hostname = data.synopsys.hostname || "unknown";
	let ip = data.synopsys.ip;

	let metric = get_metric("synopsys", "gauge");
	metric({hostname: hostname,
		ip: ip,
		model: data.synopsys.model || "unknown",
		modle_name: data.synopsys.model_name || "unknown",
		firmware: data.synopsys.firmware || "unknown",
		kernel: data.synopsys.kernel || "unknoown"}, 1);

	if (data?.wireless) {
		metric = get_metric("wireless", "gauge");
		metric({hostname: hostname,
			ip: ip,
			mode: data.wireless.mode,
			ssid: data.wireless.ssid}, 1);
	}

	for (let metric_type in ["gauge", "counter"]) {
		for (let table in keys(data[metric_type])) {
			metric = get_metric(table, metric_type);
			if (type(data[metric_type][table]) == "object") {
				for (let id in keys(data[metric_type][table])) {
					metric({hostname: hostname,
						ip: ip,
						id: id}, data[metric_type][table][id]);
				}
			}
			else {
				metric({hostname: hostname,
					ip: ip}, data[metric_type][table]);
			}
		}
	}
}

