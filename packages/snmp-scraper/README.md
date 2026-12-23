# snmp-scraper

A profile-driven SNMP telemetry scraper, local subnet discovery tool, and real-time terminal monitor written in pure [ucode](https://mein.io) for OpenWrt routers. Built on top of [`ucode-mod-snmp-client`](../ucode-mod-snmp-client), it normalizes hardware metadata, interface counters, wireless radio stats, and PoE metrics across heterogeneous network gear into a consistent JSON schema.

## Features

* **Automatic Device Fingerprinting:** Detects device profiles automatically (or negotiates SNMPv2c/v1 when forcing a profile via `-p`) and falls back seamlessly from SNMPv2c to SNMPv1. See [Device Profiles](PROFILES.md) for the full list of supported hardware and detection priorities.
* **Normalized Metadata & Units:** Groups point-in-time readings under `gauge` and monotonic totals under `counter`, alongside `synopsys` (`hostname`, `ip`, `model`, `model_name`, `firmware`, `kernel`), `metadata` (`_device_profile`, `_snmp_version`), and `wireless` (`mode` and `ssid`). See the [Standardized Metric Matrix](METRICS.md) for all fields, types, and units.
* **Local Subnet Discovery (`snmpdiscover`):** Queries static local non-`/32` IPv4 interfaces and directly attached routes via netlink (`rtnl`) while excluding DHCP-configured interfaces (`ubus` / `RTPROT_DHCP`), sweeps hosts in parallel for SNMPv1/v2c responses, and maps each responder to its matching profile.
* **Live Multi-Host Monitor (`snmpmon`):** Polls one or more hosts (`host[:iface_or_peer|*]`), caches scrapes per host per tick, handles 32-bit counter wraparound, renders rolling Unicode sparkline throughput graphs in the terminal, and prints a session summary table upon `Ctrl+C`.

## Package Layout

```text
/usr/share/ucode/
├── snmp-scraper.uc             # Profile loader, metric scraper, scaling/labeling engine, and discover()
└── snmp-scraper/
    ├── metadata.uc             # Device fingerprinting, SNMPv1/v2c fallback, and metadata extraction
    ├── tracker.uc              # Interface/peer auto-selection, counter delta math, and session statistics
    └── ui.uc                   # Terminal sparklines, rate formatting, ASCII tables, and dashboard/summary UI
/etc/snmp-scraper/
└── *.json                      # Device profile definitions
/usr/bin/
├── snmpscrape                  # CLI tool for scraping a single host to JSON
├── snmpdiscover                # CLI tool for local subnet SNMP discovery (table or JSON)
└── snmpmon                     # CLI tool for real-time terminal throughput monitoring
```

## Dependencies

* `ucode`
* `ucode-mod-rtnl`
* `ucode-mod-ubus`
* `ucode-mod-snmp-client`

## CLI Usage

### 1. Scrape a Device (`snmpscrape`)
```sh
# Auto-detect profile and SNMP version
snmpscrape 192.0.2.10

# Specify a custom community string, force a profile, or enable debug tracing
snmpscrape 192.0.2.20 -c public -p edgeswitch -d
```

### 2. Discover Local SNMP Devices (`snmpdiscover`)
```sh
# Print a formatted table of reachable SNMP devices on local static non-/32 subnets
snmpdiscover

# Restrict discovery to a specific interface or output raw JSON
snmpdiscover -i br-mgmt
snmpdiscover -j
```

### 3. Live Throughput Monitor (`snmpmon`)
```sh
# List all monitorable wireless links and switch/router interfaces on one or more hosts
snmpmon --list 198.51.100.10 192.0.2.10

# Monitor live TX/RX throughput (auto-selects active wireless peer or busiest port; press Ctrl+C for summary)
snmpmon 192.0.2.10

# Monitor all active ports/peers on a device (quote '*' so the shell does not expand it)
snmpmon 'switch-core:*'

# Monitor specific interfaces/peers across multiple hosts with a 2-second interval
snmpmon 198.51.100.10:wlan0 "192.0.2.20:peer-uplink" 192.0.2.10 -i 2
```

## Documentation

* **[PROFILES.md](PROFILES.md)** — Supported device profiles, priority evaluation order, and JSON profile schema.
* **[METRICS.md](METRICS.md)** — Complete standardized metric matrix, data types, units, and per-profile coverage.

## AI Usage & Human Review Disclosure

* **Scope:** Entire package (`src/`, `files/`, `Makefile`)
* **Provenance:** Initial implementation and boilerplate drafted with AI assistance (Google Gemini).
* **Human Verification:** Every file, init script, UCI config, and `Makefile` rule has been manually reviewed, compiled against the OpenWrt SDK, and tested on target hardware by **Perry Melange (@pmelange)**.
* **Accountability:** Maintained under `PKG_MAINTAINER` in accordance with OpenWrt contribution standards.

## License

GPL-2.0-only
