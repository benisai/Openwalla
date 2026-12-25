# Router Mode

## Scope

- Added More > Manage Router > Router Mode with Router/AP selection, validated
  static AP addressing, a reconnect/confirmation view, and saved-profile return
  to Router mode. Router identity is checked at the new management address.
- Added a small persistent router-side transaction helper and procd recovery
  service. An armed watchdog, 180-second confirmation window, bounded commands,
  boot-order checks, and pre-network boot recovery protect unconfirmed changes.
- DHCP/RA is disabled before bridging WAN; return/rollback isolates WAN before
  re-enabling LAN DHCP. Wi-Fi, firewall configuration, SQLite data, and the
  external Netify collector are not rewritten. DNS service runtime states are
  preserved; gateway-only dashboard shortcuts are hidden in confirmed AP mode.
- Basic Setup deploys helper/init/ACL and dependencies. Component updates include
  existing mode helpers. Install/update/uninstall reject pending transactions.
- Unsupported vendor-managed/complex network layouts are refused rather than
  converted speculatively. Saved Router LAN/upstream conflicts are refused.
- App version: 1.0.604+506. Helper version: 2026.12.24.1.
- Operator documentation: openwrt-setup/standalone/ROUTER-MODE.md.

## Verification

- Targeted Flutter tests cover helper round trips, independent watchdog rollback,
  reboot recovery, failure ordering, missing watchdog readiness, subnet conflicts,
  identity/nonce checks, lost acknowledgments, profile persistence, responsive
  screens, install/ACL behavior, and related existing regressions: 67 passed.
  The four screen tests also passed again after bounding the recovery window.
- Full Flutter suite: 649 passed, one existing failure in
  `openwalla_runtime_paths_test.dart`. It flags the unchanged AdBlock default
  `/tmp/openwalla-dnsmasq.log`; the same line is present in HEAD before this work.
  The unrelated DNS backend/path is not changed by this feature.
- Targeted Flutter analysis, shell syntax checks for all five changed/new shell
  scripts, Dart formatting, and git whitespace checks passed.
- Shell integration tests use temporary fake UCI/sysfs/services, not a live
  router. No physical router, actual power-loss, upstream DHCP/IPv6, or Android
  hardware testing was performed. Initial switching remains an experimental,
  narrowly supported feature requiring local recovery access.
