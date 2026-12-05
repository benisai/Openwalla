# Restore Network and Wi-Fi Shortcuts

## Scope

Reviewed removals in commits `60d8a60` (Network) and `0894b7f` (Wi-Fi).
Restore their original dashboard shortcut entries, icons, colors, and navigation:
Network opens Interfaces; Wi-Fi opens wireless-only Interfaces.

## Changes

- Restore default order beginning Network, DNS, Wi-Fi.
- Migrate the previous saved default order back to these positions.
- Preserve custom order; append missing entries without duplicates.
- Retain the existing Wi-Fi visibility preference, shared with the Network panel.
- Update its settings label to reflect both locations.
- Preserve the Network overview panel, its visibility setting, and 3/6/9 paging.

Files: dashboard_screen.dart, dashboard_preferences.dart,
router_dashboard_settings_screen.dart, dashboard_shortcut_visibility_test.dart.

## Verification

- 27 focused shortcut preference and Network panel tests passed.
- Targeted Flutter analysis and whitespace checks passed.
- No APK built or router changes made. Rebuild the app to deploy.

## Rollback

Remove the two shortcut entries and their order migration, restore the previous
settings label and tests. No router configuration or data migration is required.
Unrelated Wi-Fi and AdBlock changes were left untouched.
