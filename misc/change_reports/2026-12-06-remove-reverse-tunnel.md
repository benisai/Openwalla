# Remove Reverse SSH Tunnel Support

Version: 1.0.594+496

## History Reviewed

- `93dd8dc`: optional reverse SSH tunnel, router service installer and gateway.
- `c14de94`: standalone gateway deployment and proxy examples.
- `3301b0e`: More menu and app-side tunnel monitor.
- `8a2aa21`: shared server credentials between Tunnel and external flows.
- `81b83c9`: dashboard setting controlling Tunnel visibility.

Used targeted edits rather than reverting these mixed-purpose commits.

## Removed

- More > Tunnel screen, monitor service, visibility setting and saved-preference
  field. Old preference JSON is accepted without restoring the retired feature.
- Reverse SSH gateway container, deployment variables, router tunnel installer,
  proxy examples and tunnel downloads from the server bootstrap installer.
- Server tunnel page, dashboard metric, monitoring API and socket reachability
  probes. The server retains Dashboard, Netify and Settings pages.

## Preserved

- Normal router login, direct API/SSH access, WireGuard configuration and profiles.
- Local flow collection and the separate optional external Netify collector,
  SQLite data, persistent Docker volume, authentication and API credentials.
- Legacy shared-credential migration is retained solely to avoid losing existing
  external collector connections. It makes no tunnel status requests.
- Existing server settings ignore only the three retired tunnel fields on load;
  unknown unrelated settings remain invalid. Retired fields disappear on save.

## Existing Deployments

No live router or server was changed. Updating code does not stop an already
installed `/etc/init.d/openwalla-tunnel` service or gateway container. The server
README documents verifying WireGuard/LAN access first, then stopping/disabling
only that router service and stopping/removing only `openwalla-tunnel` on Docker.
Shared SSH packages, keys and all collector data are intentionally preserved.

## Verification

- Full Flutter suite: 591 tests passed.
- Full Flutter analysis: no issues.
- Server suite: 29 tests passed, including legacy settings/credential retention,
  authentication, flow APIs and 404 responses for retired tunnel routes.
- Browser smoke check: Dashboard, Netify and Settings render and navigate with
  no Tunnel entry; normal collector data and settings still load. Used a local
  loopback-only preview with disposable data, not a real router; stopped afterward.
- Node syntax check, shell installer syntax and Compose parsing passed. Compose
  retains only the collector service and its persistent data volume.
- `git diff --check`: passed. No APK built or live WireGuard connection tested.
