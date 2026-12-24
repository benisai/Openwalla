# Dashboard LAN/VLAN Count

## Scope
- Restrict the dashboard Network card's Networks metric to LAN/VLAN interfaces rather than every logical interface.
- Identify local networks using LAN/VLAN names, bridge devices, dotted VLAN devices, and reported bridge/8021q/8021ad device types. Include configured down networks and deduplicate by interface name.
- Exclude WAN/WWAN, VPN/tunnel interfaces, loopback, DHCPv6 companion interfaces, and custom uplinks with default routes. Named LAN interfaces remain included in DHCP-client/AP setups.
- Update the tooltip to LAN and VLAN networks.
- Preserve Wi-Fi counting, Ethernet port inventory/overflow, and navigation. Use existing dashboard data with no additional RPC calls.
- Version: 1.0.602+504.

## Verification
- All 16 dashboard network panel tests passed, including custom bridge/VLAN names, uplink/tunnel exclusions, down interfaces, duplicate interfaces, unknown/zero data, Wi-Fi counts, port overflow, and responsive layouts.
- flutter analyze --no-pub: no issues.
- git diff --check: clean.
- No APK generated. No live router configuration changed.
