# Cached Dashboard After Login

Version: 1.0.596+498

- Manual and saved-profile sign-in still authenticate and check router identity
  before navigation. A verified profile can open with its saved dashboard, or
  with a loading state if no snapshot is available.
- The first visible dashboard performs one shared live refresh, including
  deferred router preferences. Device, notification, and ACL warmups follow.
  Unverified profiles retain the existing login flow.
- Tests cover the identity wait, cached-to-live handoff, shared refresh, missing
  snapshot, and rejection of a mismatched router.
- 35 targeted tests passed; full Flutter analysis and git diff checks passed.
  No device timing measurement or APK build was performed.
