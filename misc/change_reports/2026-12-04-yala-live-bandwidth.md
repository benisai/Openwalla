# YALA-Inspired Live Device Bandwidth

Version: 1.0.590+492

## Scope

- Adapted YALA's connection-first delta strategy, station-counter preference,
  elapsed-time validation, counter reset/wrap handling, and rate sanity checks.
  Attribution is retained in the GPL-3.0-or-later tracker model.
- The existing one-shot router helper supports `--flows`, returning separate
  connection counters with stable tuple keys. Closing a large connection no
  longer cancels smaller active connections when calculating device rates.
- AP station counters come from `iw ... station dump` when available. AP TX is
  device download; AP RX is device upload. Repeater/client-mode interfaces are
  excluded. Conntrack is the fallback when station byte counters are unavailable.
- Station samples replace conntrack samples for the same MAC, avoiding double
  counting. Existing client discovery supplies device names and missing MACs.
- Live polling is serialized, refreshes client metadata every 30 seconds, and
  resets baselines across router changes, pause/resume and app lifecycle changes.
  Hidden routes are not sampled. Failed reads no longer masquerade as empty data.
- Retained the current UI, historical SQLite/nlbwmon collection and old aggregate
  helper mode. No additional daemon or packet capture is introduced.

## Deployment And Limits

- Update the router's live device speed helper (also deployed by the device
  bandwidth installer/basic setup) to use the new flow/station response. An older
  helper remains usable, but retains its previous aggregate-counter limitations.
- Station support requires `iw` and driver-provided byte counters. Wired traffic
  still requires conntrack accounting. Existing wired IPv4 subnet restrictions
  remain; this change does not add wired IPv6 accounting.
- Polling cannot recover connections that begin and end between samples.
  Offloaded traffic may be absent from kernel counters. Large per-flow responses
  remain subject to router RPC message limits; malformed/truncated JSON fails
  explicitly rather than producing fabricated speeds.
- No physical-router, Android or iOS validation was performed. No APK was built.

## Verification

- 27 tests passed across live device delta tracking, actual helper AWK fixtures,
  and existing client discovery tests. Coverage includes 2,000 connection
  baselines, connection closure, new connections, source changes, AP directions,
  DNAT, stable tuple keys, counter resets/wraps, timing gaps and legacy responses.
- Focused Flutter analysis: no issues.
- Router helper `sh -n`: passed.
- `git diff --check`: passed.
