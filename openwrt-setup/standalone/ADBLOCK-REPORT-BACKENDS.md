# AdBlock Report Backends

Update AdBlock through Router Setup to deploy both importers. Existing installs
stay on `tcpdump`, and both backends use the same SQLite database and retention
settings. No history is deleted by switching.

In **AdBlock > View details > Reporting backend** (the sliders icon), select
`dnsmasq (experimental)` or `tcpdump (native)`. Selecting dnsmasq asks for
confirmation: it restarts DNS/AdBlock and pauses native LuCI DNS capture.
Switching back restores the previous dnsmasq logging options and enables native
capture again. Disabling Openwalla reporting also restores logging options.

Equivalent CLI commands:

```sh
/usr/bin/openwalla-adblock-reports set-backend dnsmasq
/usr/bin/openwalla-adblock-reports set-backend tcpdump
uci -q get openwalla.adblock_reports.backend
```

Use the helper, not just `uci set`: it applies/restores logging and service
settings. Existing user logging settings are saved before changes. This backend
supports one selected AdBlock dnsmasq instance, with `adb_dns='dnsmasq'`.

## Collection

- Service: `openwalla-adblock-reports`; interval defaults to 60 seconds.
- Log: `/tmp/openwalla-dnsmasq.log`, rotated to `.1` after a successful import
  when it reaches 1 MiB. Rotation is checked once per interval, not a hard
  instantaneous size cap. Logging can grow if the importer is stopped/failing.
- Rotation preserves the log inode for OpenWrt's dnsmasq jail. Like standard
  copy/truncate rotation, it has a small window where arriving log lines may be
  lost; it is diagnostic reporting, not an audit-grade DNS archive.
- SQLite byte offsets and pending request/reply correlations commit with event
  inserts. A failed transaction retries the same input; partial lines are deferred.
- Up to 4096 pending queries are retained, expiring after 120 seconds. A backlog
  beyond `max_snapshot_mb` fails visibly rather than skipping data. Shorten
  `interval_seconds` on especially busy routers.
- Rule matching keeps at most 32768 candidate domain suffixes per batch, rather
  than loading the entire blocklist into memory. Limit warnings go to service logs.
- Only completed A/AAAA queries with known allowed/blocked outcomes are stored.
  Unknown, failed, local `.lan`, and reverse lookups are skipped, as in the
  existing capture importer.
- Blocked events need a local/cache denial and a matching active AdBlock rule;
  suffix rules and allow exceptions are respected. External NXDOMAIN alone is
  not classified as blocked. Rules are evaluated at import time, so changes to
  the blocklist during a batch can affect attribution.
- Only requests handled by dnsmasq are visible. External/encrypted DNS bypasses
  are not covered. LuCI cannot generate fresh native capture reports in this mode.
- Old helpers remain readable but do not offer the backend selector. Legacy
  apps can continue using the original query output format after router updates.

## Comparison

The Reports page displays the selected backend, but its totals include retained
history from both backends. `event_key` prefixes identify the original source:

```sql
SELECT CASE WHEN event_key LIKE 'dnsmasq:%' THEN 'dnsmasq'
            WHEN event_key LIKE 'pcap:%' THEN 'tcpdump' ELSE 'legacy' END AS source,
       outcome, count(*)
FROM events GROUP BY source, outcome;
```

Compare CPU/RAM over similar workloads before choosing a default. File logging
adds work to dnsmasq, and the importer scans the active blocklist for relevant
rules each interval. Lower overhead is not guaranteed. tcpdump's existing
NXDOMAIN-based reporting semantics are unchanged, so block counts can differ.

References: [dnsmasq logging documentation](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html)
and [OpenWrt AdBlock backend/rule generation](https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.sh).
