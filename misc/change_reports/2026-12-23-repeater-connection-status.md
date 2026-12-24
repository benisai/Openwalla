# Repeater Connection Status

Version: 1.0.597+499

- Separated saved/enabled repeater configuration from live Wi-Fi association.
  Connected requires the saved SSID, a valid associated BSSID and no explicit
  down/disabled state. A pinned BSSID must also match. This indicates Wi-Fi
  association, not internet reachability.
- Enabled repeaters without a current association show Inactive instead of a
  green connection indicator. Disabled and saved/offline states are distinct.
- Preserve saved SSID/password and existing enable/disable/removal behavior.
  An enabled inactive repeater offers Disable rather than implying it is connected.
- Refresh once on entering the Repeater tab; show Checking while refreshing.
  No background polling or router configuration changes were introduced.
- Info sheet uses the same connection status. Associated repeaters sort first.

Verification: 32 targeted tests passed across association, Wi-Fi layouts,
reconnection and removal. Widget tests cover 390/800-pixel widths, losing the
upstream network, SSID mismatch and saved/offline data. Full Flutter analysis
and git diff checks passed. No APK build or physical-router test performed.
