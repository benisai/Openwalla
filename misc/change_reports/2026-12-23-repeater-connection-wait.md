# Repeater Connection Wait

## Scope
- Add a non-dismissible connection popup with a 30-second countdown after settings are submitted for verification.
- Show verified success immediately, or explain that the router may have connected when confirmation times out. Both provide a Back to dashboard action that closes the repeater sheets and selects the dashboard.
- Keep definite configuration errors distinct, with an action back to Wi-Fi settings.
- Preserve router configuration and reconnection verification; avoid awaiting a full dashboard refresh before showing the result. The dashboard refreshes on return.
- Guard against duplicate submissions and late asynchronous results; dispose countdown timers.
- Increment app version to 1.0.598+500.

## Verification
- 39 targeted tests passed across repeater dialog, reconnect, association status, removal, and Wi-Fi layout suites.
- Dialog tests cover preparation versus countdown timing, uncertainty, early verified success, definite failure, late completion after dismissal, and 320/800-pixel layouts with larger text.
- flutter analyze --no-pub: no issues.
- git diff --check: clean.
- No APK generated. Live router/radio transition still needs device testing.
