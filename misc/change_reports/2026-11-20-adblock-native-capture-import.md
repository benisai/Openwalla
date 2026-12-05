# Native AdBlock Capture to SQLite

## Cause and Direction

The app's AdBlock save and installer forced `adb_report=0`, disabling native LuCI
capture. The custom collector used dnsmasq logs, independently of tcpdump. Replace
that collector with a batch importer of native AdBlock captures. No second capture
daemon is launched. Native report generation remains owned by AdBlock/LuCI.

## Implementation

- Remove the native report-off write from the app's settings save.
- Install tcpdump-mini when no tcpdump exists; request full tcpdump for configured
  interface `any`, as upstream requires full tcpdump to decode that capture format.
- When Openwalla collection is enabled, enable native reporting if needed and
  restart AdBlock to start capture. Disabling only the importer leaves LuCI enabled.
- Stop the previous collector before deploying updated files. Restore dnsmasq
  logging only where the previous helper recorded ownership; do not enable query
  logging again or require the dnsmasq backend.
- Keep the existing procd service. Import immediately and then wait 60 seconds
  between batches by default. The interval is configurable and clamped to 10-3600s.
- Read native `adb_reportdir` (default `/tmp/adblock-report`). Make private bounded
  snapshots under `/tmp/openwalla`, decode them with tcpdump, and sort packet times.
- Correlate client/server endpoints plus DNS transaction IDs across rotated files.
- Follow native A/AAAA result semantics: positive A/AAAA/CNAME responses are allowed,
  NXDOMAIN is blocked, failures/unanswered queries are omitted. NXDOMAIN is not proof
  that a specific AdBlock rule caused the answer; the UI now says so instead of
  displaying a nonexistent matched rule.
- Save events, identities, progress, and heartbeat atomically in SQLite. Re-importing
  the same ring does not reinsert events removed by the row cap. SQLite errors roll
  back progress. Keep fractional packet times in deduplication keys.
- Preserve existing history and migrate blocked-only schemas. Begin native import
  after the latest legacy event's second to avoid double-counting the transition;
  older allowed traffic is not retroactively backfilled into that history.
- Remove the obsolete derived `rules` table, not event history. SQLite can reuse its
  freed pages without a disruptive VACUUM.
- Keep device identity lookup, retained totals, hourly stats, search, and pagination.
  Device labels reflect the current discovery snapshot, not a historical DHCP ledger.
- Pass polling interval to the app so slower configured imports are not incorrectly
  flagged inactive after two minutes. Old helper responses remain readable.
- Do not generate/overwrite native JSON, truncate captures, or delete native paths.
  Remove installer cleanup that could delete a user-configured capture directory.

## Controls

```sh
uci set openwalla.adblock_reports.interval_seconds='60'
uci set openwalla.adblock_reports.max_snapshot_mb='16'
uci commit openwalla
/etc/init.d/openwalla-adblock-reports restart

# Optional one-shot import / diagnostic read
/usr/bin/openwalla-adblock-reports collect
/usr/bin/openwalla-adblock-reports query --limit 20
```

SQLite retention remains 24 hours / 10,000 rows by default. The native ring remains
under native UCI control (normally five 1 MB files). max_snapshot_mb limits total
capture input copied per batch, not total peak RAM: decoded/sorted text and SQLite
also consume temporary space. The service runs at its existing nice priority 10.

## Verification

- 61 focused tests passed across collector, report model/API, AdBlock UI, and device
  exclusions; the final migration changes also passed all 12 collector tests.
- Real generated Ethernet/IP/UDP, TCP, and IPv6 PCAP fixtures are decoded by the
  system tcpdump, not a mocked packet decoder.
- Covers interleaved replies, split/rotated captures, more than 50 requests,
  overlapping imports, row pruning, partial live tails, corruption, missing/oversize
  captures, write rollback/retry, lock exclusion, and service shutdown.
- Verifies native capture bytes and LuCI report files stay unchanged.
- Verifies owned logging restoration, native setting preservation, and legacy history.
- Targeted Flutter analyzer, shell syntax, and whitespace checks passed.
- No APK built, GitHub push performed, or live-router deployment/test performed.

## Deployment

Router Setup fetches scripts from GitHub `main`, not bundled APK assets. Publish the
updated scripts there first, then run the AdBlock installer from the updated app.
Rebuilding the APK alone does not deploy this collector. Wait at least one polling
interval after generating DNS traffic before comparing SQLite and LuCI.

## Limits and Comparison

The native capture interface/filter must include both query and reply directions.
Packets overwritten before import cannot be recovered; busy networks may need a
larger ring or shorter interval. Partially written live tails are retried later.
Current upstream uses a single pending-query parser and second-resolution report
deduplication; this importer correlates transaction endpoints/IDs and fractional
times, so exact counts can differ under interleaving or repeated queries. SQLite
history and LuCI's current ring are also different windows. Encrypted DNS is not
decoded. This change does not promise lossless DNS accounting or bounded peak RAM
equal to the capture budget. No additional persistent JSON is introduced.

## Sources and Rollback

Parser interpretation is attributed to Dirk Brenken's GPL-3.0-or-later AdBlock
f_report implementation; this repository is GPLv3.

- https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.sh
- https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.init
- https://github.com/openwrt/packages/blob/master/net/adblock/README.md

For rollback, stop this importer, restore the previous helper/parser/service files,
and reconfigure the prior collector. Keep the SQLite file. The old helper recreates
its derived rules table. Do not turn native reporting off unless explicitly desired.
