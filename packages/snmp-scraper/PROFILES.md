# Device Profiles (`/etc/snmp-scraper/*.json`)

Device profiles define how `snmp-scraper` fingerprints a target device and which OIDs it queries to produce normalized metrics. Profiles are stored as JSON files in `/etc/snmp-scraper/` and evaluated in ascending `priority` order (lower numbers have higher precedence).

## Supported Profiles

| Profile | Priority | Target Devices | SNMP Versions |
| :--- | :---: | :--- | :---: |
| `mikrotik_60g` | `10` | MikroTik 60 GHz (`CubeG-5ac60ad`, `CubeG-5ac60ay`, `CubeSA 60Pro ac`) | `v2c` / `v1` |
| `swos` | `20` | MikroTik SwOS switches (`CRS318-16P-2S+`) | `v2c` / `v1` |
| `swos_lite` | `30` | MikroTik SwOS Lite switches (`CSS106-1G-4P-1S`, `CSS610`, `GPER14i`) | `v2c` / `v1` |
| `routeros` | `40` | MikroTik RouterOS routers and switches | `v2c` / `v1` |
| `tplink` | `50` | TP-Link Smart/Managed switches (`TL-SG2424`) | `v2c` / `v1` |
| `zyxel` | `52` | Zyxel Smart/Managed switches (`GS1900`, `XMG1915-10EP`) | `v2c` / `v1` |
| `netgear` | `54` | Netgear Smart/Managed switches | `v2c` / `v1` |
| `edgerouter` | `56` | Ubiquiti EdgeRouter (`EdgeRouter X`, `EdgeRouter X SFP`) | `v2c` / `v1` |
| `edgeswitch` | `60` | Ubiquiti EdgeSwitch (`ES-10XP`, `ES-24`, `ES-24-250W`) | `v2c` / `v1` |
| `af60` | `70` | Ubiquiti 60 GHz (`GigaBeam LR`, `AF60`, `AF60 LR`) | `v2c` / `v1` |
| `airos_8` | `80` | Ubiquiti airMAX AC (`v8.x` / `WA` / `XC`) | `v1` |
| `airos_6` | `90` | Ubiquiti airMAX M (`v6.x` / `XM` / `XW`) | `v1` |

## Profile JSON Structure

Each profile JSON file supports the following top-level keys:

* **`priority`** *(int)*: Evaluation order during `detect_device()` (lower runs first; default `100`).
* **`detect`** *(object)*: Fingerprinting rules (`oid_prefixes`, `descr_regex`, `probe_get`, `probe_walk`, `probe_walk_regex`).
* **`model_oids` / `model_walk` / `model_rules`** *(optional)*: Ordered OID candidates or interface-based rules to extract the hardware/board identifier (`model`).
* **`model_name_oids` / `model_name_walk` / `model_name_descr_regex`** *(optional)*: Ordered OID candidates or regex to extract the marketing product name (`model_name`; falls back to `model`).
* **`firmware_oids` / `firmware_walk`** *(optional)*: Ordered OID candidates for OS/firmware version (`firmware`).
* **`wireless`** *(optional)*: Configuration for extracting `wireless.mode` (`"ap"` / `"client"`) and `wireless.ssid`.
* **`metrics`** *(array)*: List of scalar (`"table": false`) and tabular (`"table": true`) metric definitions with optional `scale`, `label_oid`, `label_exclude_regex`, and `omit_zero` options.

See [METRICS.md](METRICS.md) for the exact output fields produced across all profiles.
