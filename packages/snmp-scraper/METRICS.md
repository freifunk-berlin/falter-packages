# Standardized Metric Matrix

All profiles normalize raw vendor MIB values into consistent field names, data types, and units. See [PROFILES.md](PROFILES.md) for details on each device profile.

## 1. Top-Level Device Metadata

| Field | Type | Description / Source | Coverage |
| :--- | :--- | :--- | :--- |
| `hostname` | `string \| null` | `SNMPv2-MIB::sysName.0` | All 12 profiles |
| `ip` | `string` | Resolved IPv4 address of the target device | All 12 profiles |
| `model` | `string \| null` | Hardware/board identifier (e.g., `UBNT-ES24`, `CubeG-5ac60ad`, `TL-SG2424 1.0`, `EdgeRouter X SFP`) | All 12 profiles |
| `model_name` | `string \| null` | Marketing/product name (e.g., `EdgeSwitch 24 250W`, `Cube 60G ac`; falls back to `model`) | All 12 profiles |
| `firmware` | `string \| null` | Cleaned OS/firmware version string | All 12 profiles |
| `kernel` | `string \| null` | Linux kernel version parsed from `sysDescr` (on Linux-based devices) | `airos_6`, `airos_8`, `af60`, `edgeswitch`, `edgerouter` |
| `wireless` | `object \| null` | `{"mode": "ap" \| "client" \| null, "ssid": "..."}` on wireless; `null` on wired | All 4 wireless profiles (`null` on all 8 wired) |
| `_device_profile` | `string` | Matched profile name | All 12 profiles |
| `_snmp_version` | `string` | `"v1"` or `"v2c"` | All 12 profiles |

## 2. System & Interface Metrics

| Metric | Type | Unit | Wired Profiles (`edgerouter`, `edgeswitch`, `netgear`, `routeros`, `swos`, `swos_lite`, `tplink`, `zyxel`) | Wireless Profiles (`airos_6`, `airos_8`, `af60`, `mikrotik_60g`) |
| :--- | :--- | :--- | :--- | :--- |
| `sys_uptime` | `number` | days | All 8 | All 4 |
| `temp` | `number` | °C | `edgeswitch`, `netgear`, `routeros`, `swos`, `swos_lite`, `tplink`, `zyxel` *(when sensor present)* | `mikrotik_60g` |
| `if_oper_status` | `map<int>` | `1`=up, `2`=down | All 8 | All 4 |
| `if_speed` | `map<number>` | kbps | All 8 | All 4 |
| `if_tx_errors` | `map<int>` | packets | All 8 | All 4 |
| `if_rx_errors` | `map<int>` | packets | All 8 | All 4 |
| `if_tx_bytes` | `map<int>` | bytes (`omit_zero: true`) | All 8 | All 4 |
| `if_rx_bytes` | `map<int>` | bytes (`omit_zero: true`) | All 8 | All 4 |

## 3. Wireless RF & Station Metrics

| Metric | Type | Unit | `airos_6` | `airos_8` | `af60` | `mikrotik_60g` |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: |
| `rf_freq` | `map<number>` | MHz | Yes | Yes | Yes | Yes |
| `rf_width` | `map<number>` | MHz | Yes | Yes | Yes | — |
| `rf_tx_power` | `number` | dBm | Yes | Yes | Yes | — |
| `rf_tx_sector` | `map<int>` | sector ID | — | — | — | Yes |
| `rf_sta_count` | `int` | stations | Yes | Yes | Yes | — |
| `rf_sta_signal` | `map<number>` | dBm | Yes | Yes | Yes | Yes |
| `rf_sta_noise` | `map<number>` | dBm | Yes | — | — | — |
| `rf_sta_cinr` | `map<number>` | dB | — | Yes | — | — |
| `rf_sta_distance` | `map<number>` | meters | Yes | Yes | Yes | Yes |
| `rf_sta_ccq` | `map<number>` | % (`0`–`100`) | Yes | — | — | Yes |
| `rf_sta_tx_mcs` | `map<int>` | MCS index | — | — | Yes | Yes |
| `rf_sta_rx_mcs` | `map<int>` | MCS index | — | — | Yes | — |
| `rf_sta_tx_capacity` | `map<number>` | bps | Yes | Yes | Yes | Yes |
| `rf_sta_rx_capacity` | `map<number>` | bps | Yes | Yes | Yes | — |
| `rf_sta_tx_latency` | `map<number>` | ms | — | Yes | — | — |
| `rf_sta_tx_bytes` | `map<int>` | bytes | Yes | Yes | Yes | Yes *(reports `0` when down)* |
| `rf_sta_rx_bytes` | `map<int>` | bytes | Yes | Yes | Yes | Yes *(reports `0` when down)* |
| `rf_sta_uptime` | `map<number>` | days | Yes | Yes | Yes | Yes |
| `gps_*` (`fix`, `altitude`, `sats_tracked`, `lat`, `lon`, `hdop`) | `number` | bool / m / deg | Yes | Yes | — | — |

## 4. PoE Metrics (Switch Profiles)

| Metric | Type | Unit | `routeros` | `tplink` | `zyxel` | `netgear` | `edgeswitch` / `swos` / `swos_lite` |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| `poe_total_power` | `number` | Watts (`W`) | — | Yes | Yes | Yes | — |
| `poe_used_power` | `number` | Watts (`W`) | — | Yes | Yes | Yes | — |
| `poe_port_status` | `map<int>` | `1`=disabled, `2`=searching, `3`=delivering, `4`=fault *(normalized via `value_map`)* | Yes | Yes | Yes | Yes | — |
| `poe_port_power` | `map<number>` | Watts (`W`, `omit_zero: true`) | Yes | Yes | Yes | Yes | — |
