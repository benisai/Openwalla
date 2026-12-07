# Pause Hidden And Background Live Polling

Version: 1.0.595+497

## Changes

- Dashboard throughput/system timers now run only while the dashboard is visible
  and the app is resumed. Login, cache restoration and other dashboard fetches
  cannot restart these timers behind another screen or in the background.
- A shared lifecycle/route-aware mixin cancels screen polling when backgrounded,
  covered by another page/dialog, or disposed, and resumes sampling on return.
  Applied to Dashboard, Live Throughput, System Resources and AdBlock Reports.
- Dashboard/system/throughput samples do not overlap slow requests. Responses
  from a previous visibility session are ignored for live-rate updates.
- Reset throughput baselines on return without deleting graph history. Both
  overall and per-interface histories remain bounded across repeated resumes.
- Visible-screen refresh intervals are unchanged. Router collectors, historical
  records, explicit one-shot actions and reboot recovery probes are unchanged.
- A request already in progress may finish; this change stops periodic work,
  rather than disconnecting the router or cancelling unrelated operations.

## Verification

- Lifecycle tests verify background/foreground, covered routes, dialogs,
  disposal, initially backgrounded screens and one-time resume behavior.
- AppState tests verify no hidden polls, idempotent activation, fresh polls on
  return, serialized slow requests and ignoring stale responses.
- Throughput tests verify baseline reset, retained history and bounded memory.
- Full Flutter suite: 595 passed; one unchanged AdBlock runner test encountered
  SQLite lock contention. Its entire 12-test file passed when rerun separately.
- Full Flutter analysis: no issues. `git diff --check`: passed.
- No APK built or on-device battery measurement performed. Actual tablet battery
  improvement still needs a foreground/background comparison on the new build.
