# ucode-mod-snmp-client

A lightweight, pure-[ucode](https://mein.io) SNMPv1 and SNMPv2c client library for OpenWrt. It implements ASN.1/BER packet encoding/decoding and UDP socket session management with zero external C libraries (`net-snmp` is not required).

## Features

* **Pure `ucode` implementation:** Runs natively on OpenWrt using only built-in `ucode` and `ucode-mod-socket`.
* **SNMPv1 & SNMPv2c support:** Switch protocol versions per session (`ctx.ver = 0` for SNMPv1, `ctx.ver = 1` for SNMPv2c).
* **Scalar `GET` & Subtree `GETNEXT` walks:** Query single OIDs or walk entire MIB tables with automatic type coercion.
* **Built-in debug tracing:** Optional verbose hex/varbind logging to `stderr`.

## Package Layout

```text
/usr/share/ucode/
├── snmp-client.uc          # Public entry point re-exporting session and BER helpers
└── snmp-client/
    ├── ber.uc              # ASN.1/BER packet builder, parser, and OID string utilities
    └── session.uc          # UDP socket wrapper, poll() timeout handling, get(), and walk()
```

## Quick Start

```javascript
#!/usr/bin/env ucode

import { create_session } from 'snmp-client';

// Open a session: create_session(host, community, timeout_ms, debug)
let ctx = create_session('192.0.2.10', 'public', 1500, false);
if (!ctx) {
	warn("Failed to create SNMP session\n");
	exit(1);
}

// Fetch a scalar OID (coerce_num = false returns raw string)
let sys_name = ctx.get('.1.3.6.1.2.1.1.5.0', false);
printf("Hostname: %s\n", sys_name);

// Walk an entire MIB subtree (coerce_num = true converts numeric values)
let if_oper = ctx.walk('.1.3.6.1.2.1.2.2.1.8', true);
printf("Interface statuses: %.2J\n", if_oper);

ctx.sock.close();
```

## API Reference

### `create_session(host, community, timeout_ms, debug)`
Creates and connects a UDP socket session to `<host>:161`.

* **`host`** *(string)*: Target IPv4 address or hostname.
* **`community`** *(string)*: SNMP community string (e.g., `'public'`).
* **`timeout_ms`** *(int)*: Socket `poll()` timeout in milliseconds per packet.
* **`debug`** *(bool)*: When `true`, prints TX/RX byte counts and parsed varbinds to `stderr`.

#### Session Methods & Properties
* **`ctx.ver`** *(int)*: Protocol version (`1` = SNMPv2c default, `0` = SNMPv1). Can be changed dynamically before calling `get()` or `walk()`.
* **`ctx.get(oid_str, coerce_num)`**: Sends an SNMP `GET` request for a single dotted OID (e.g., `'.1.3.6.1.2.1.1.1.0'`). Returns the decoded value or `null` on timeout/error.
* **`ctx.walk(base_oid_str, coerce_num)`**: Walks all entries beneath `base_oid_str` using sequential `GETNEXT` requests. Returns an object keyed by the relative OID suffix (e.g., `{ "1": 1, "2": 2 }`).
* **`ctx.sock`**: Underlying `ucode` UDP socket instance (`ctx.sock.close()` when finished).

### Low-Level BER Helpers
For custom PDU construction (such as parallel broadcast discovery), `snmp-client` also exports:

* **`parse_oid_str(oid_str)`**: Converts `".1.3.6.1.2.1.1.1.0"` into an integer array.
* **`format_oid(oid_arr)`**: Converts an integer OID array back into a dotted string.
* **`build_packet(ver, community, req_id, pdu_type, oid_arr)`**: Encodes a raw SNMP `GET` (`0xA0`) or `GETNEXT` (`0xA1`) packet.
* **`parse_response(pkt, coerce_num, log_fn)`**: Decodes a raw SNMP `GetResponse` (`0xA2`) packet into `{ oid, val, tag }`.

## AI Usage & Human Review Disclosure

* **Scope:** Entire package (`src/`, `files/`, `Makefile`)
* **Provenance:** Initial implementation and boilerplate drafted with AI assistance (Google Gemini).
* **Human Verification:** Every file, init script, UCI config, and `Makefile` rule has been manually reviewed, compiled against the OpenWrt SDK, and tested on target hardware by **Perry Melange (@pmelange)**.
* **Accountability:** Maintained under `PKG_MAINTAINER` in accordance with OpenWrt contribution standards.

## License

GPL-2.0-only
