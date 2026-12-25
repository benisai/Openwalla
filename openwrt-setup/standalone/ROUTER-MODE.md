# Router Mode

Openwalla exposes **More > Manage Router > Router Mode** for switching a supported
Router configuration to Access Point mode and restoring the saved Router profile.
Install the current **Basic Router Setup** first. This installs the helper, rpcd
permission, `flock` dependency, and enabled boot-recovery service. Updating only
the phone app or copying only its ACL does not install the recovery helper.

## Supported Layout

This first version requires a static IPv4 LAN, an explicit LAN bridge device,
and a single physical, untagged Ethernet WAN using DHCP, static IP, or PPPoE.
Networking and DNS startup priorities must follow the recovery service's priority
18. The helper checks compatibility before changing configuration.

Vendor-managed GL.iNet firmware, legacy inline bridges, switch/bridge VLANs,
additional networks/VPN interfaces, and active repeater/mesh links are not
supported by this adapter. Disable gateway policy features before switching;
the helper rejects known active quarantine, forced-DNS, policy-routing,
Multi-WAN, Geo Blocking, Smart Queue, and Openwalla device firewall rules.
An existing manually configured AP without a saved Router profile is not
automatically reconstructed.

## Switch to Access Point

1. Reserve an unused management IPv4 address on the upstream router, outside
   its dynamic allocation pool. Enter that address, subnet mask, and upstream
   gateway in Openwalla. Syntax/subnet checks do not prove an address is unused.
2. Connect the Openwalla router's WAN port to the upstream router's LAN.
3. Apply the change. LAN DHCP, DHCPv6, and RA are disabled before WAN is bridged
   into LAN. Wi-Fi names/passwords are not edited. The LAN bridge MAC is pinned
   to preserve the router identity check.
4. Reconnect Wi-Fi or renew the client's address if necessary. Confirm with
   **Keep Settings** within 180 seconds. Confirmation requires the same router
   identity and the expected applied network state, not just a successful ping.

The global firewall is not disabled and its rules are not deleted. Gateway
enforcement features are not supported on bridged transit traffic; corresponding
dashboard shortcuts are hidden after a confirmed AP change. This does not remove
their saved preferences or alter the external Netify collector.

## Switch Back to Router

Choose **Switch Back to Router** and confirm after reconnecting to its original
LAN address. The saved network/DHCP configuration and captured DNS-service
runtime states are restored, rather than synthesizing factory defaults. WAN is
removed from the LAN bridge before LAN DHCP is restarted. A conflicting saved
Router LAN/upstream subnet blocks the change. Other edits made to network/DHCP
while in AP mode are replaced by that saved Router profile; Wi-Fi is untouched.

## Recovery

Rollback is owned by the router, not the phone. A procd watchdog must be running
before any network edits start. An unconfirmed transaction is restored after
the monotonic 180-second deadline; closing the app does not cancel the watchdog.
If rebooted while pending, the boot hook restores the previous configuration
before the verified normal network/DNS startup order. The app only saves the
new address/mode after verified confirmation or verified rollback.

Snapshots are small root-only files under `/etc/openwalla/router-mode/`; this
does not depend on SQLite backups or State Sync. Do not manually change
network/DHCP settings while confirmation is pending. Install/update/uninstall
entry points refuse to run while a mode transaction is pending.

For diagnostics over SSH:

```sh
/usr/bin/openwalla-router-mode status
# Revert an active transaction immediately:
ID="$(cat /etc/openwalla/router-mode/pending/id)"
/usr/bin/openwalla-router-mode revert "$ID"
```

The status response is an internal pipe-delimited protocol. Do not delete the
pending directory or disable the recovery service during a transition.
Rollback cannot guarantee recovery from hardware faults, storage failures, or
unverified firmware behavior. Keep local console/reset access available for
initial testing. Automated tests cover simulated transitions and failures;
physical-router mode switching and power-loss testing remain required.
