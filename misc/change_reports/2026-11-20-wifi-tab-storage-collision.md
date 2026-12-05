# Wi-Fi Tab Storage Collision

## Cause

The unkeyed Disabled Wi-Fi ExpansionTile inherited its tab scroll view's
PageStorageKey. Flutter stored expansion state (bool) at the same storage address
used for scroll position (double). Recreating the Wi-Fi tab could then throw
`type 'bool' is not a subtype of type 'double?'` during scroll restoration.

## Scoped Fix

- Give the Disabled Wi-Fi expansion section its own PageStorageKey. The parent
  tab keys continue to distinguish access points from repeaters.
- Preserve the existing scroll isolation fix and expansion/scroll restoration.
- No changes to password saving, router configuration, or Wi-Fi reload behavior.

Files: `lib/screens/interfaces_screen.dart`, `test/wifi_layout_stability_test.dart`.

## Verification

- Added a regression with an active AP, disabled radio, and repeater. Expand the
  disabled section, update the password fixture, then repeatedly switch tabs.
- Before the fix, the scroll storage entry was incorrectly `true`; the new test failed.
- After the fix, the scroll entry is not a bool and repeated tab switching raises
  no Flutter exception.
- All 38 focused Wi-Fi layout, interface visibility, repeater reconnect/removal,
  and Wi-Fi sharing cache tests passed.
- Targeted Flutter analysis and whitespace checks passed.
- No APK built and no live-router changes made.

## Deployment and Rollback

Rebuild the app to deploy this UI-only change; no router script reinstall is needed.
Rollback only the added expansion key and regression test if necessary. Leave
unrelated AdBlock work untouched.
