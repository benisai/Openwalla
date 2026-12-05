# Default Shortcut Order

- Set the default order to Network, Wi-Fi, DNS, Routing, Smart Queue, AdBlock,
  VPN, Quarantine, Parental, Geo Blocking, then Services, Scheduler, DDNS, Tor,
  Tailscale, and Multi-WAN.
- Migrate both previous saved default layouts (with and without Network/Wi-Fi)
  to this order. Preserve custom ordering and existing visibility preferences.
- Keep 3/6/9 paging and Network panel behavior unchanged.
- Increase app version to `1.0.589+491`.
- Verification: 29 focused shortcut/Network panel tests, targeted Flutter analysis,
  and whitespace checks passed. No APK built or router changes made.
- Scope: dashboard preference model, its tests, app version, and this report.
