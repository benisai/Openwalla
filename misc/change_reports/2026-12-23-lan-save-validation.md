# LAN Save Validation

## Scope
- Confirmed existing LAN address and subnet-mask validation already rejects incomplete addresses and octets above 255 before saving.
- Centralize IPv4 parsing on four decimal octets of one to three digits, each in 0-255.
- Fix DHCP start/end validation: require complete IPv4 addresses rather than silently falling back to previous offsets or clamping invalid ranges. Keep existing subnet, broadcast, ordering, and router-address exclusion checks.
- Disabled DHCP retains existing pool settings without validating disabled fields.
- Shared editor covers Manage Device and Network settings. Version: 1.0.601+503.

## Verification
- Seven LAN-input/Wi-Fi layout tests passed.
- Both entry-point tests now exercise invalid, incomplete, empty, and numeric-only values across all four IPv4 fields (40 rejected-save cases total), assert the displayed warning, and verify no save callback occurs.
- Valid address and DHCP range save exactly once with correct offsets.
- flutter analyze --no-pub: no issues.
- Formatting and git diff --check: clean.
- No APK generated; no live router configuration changed.
