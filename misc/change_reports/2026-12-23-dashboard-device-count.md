# Dashboard Device Count

## Scope
- Match the dashboard Devices count to the Devices page Online category, excluding offline and blocked entries through a shared Client predicate.
- Prefer the selected router's preloaded discovery list on the dashboard; notify listeners when that list finishes loading. Do not use aggregate results from other routers.
- Filter the database-based fallback count the same way. Keep the existing lease/station fallback when no device records exist, until discovery completes.
- Recalculate restored dashboard counts from saved device lists, including an authoritative empty list.
- No additional router requests or polling added. Version: 1.0.599+501.

## Verification
- flutter analyze --no-pub: no issues.
- 25 offline-state and Devices-page tests passed with --concurrency=1, including a new regression for two online devices plus offline/blocked history and zero online devices.
- Initial concurrent run encountered an intermittent snapshot .json.new rename failure in the existing offline reconnect test; serial rerun passed.
- git diff --check: clean.
- No APK generated; live router confirmation remains to be tested.
