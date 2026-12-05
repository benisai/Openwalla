# AdBlock Device Exclusions

## Research

Upstream documents persistent unfiltered DNS policy as `adb_nftallow` plus
`adb_nftmacallow`, with resolvers `adb_allowdnsv4` and `adb_allowdnsv6`.
`adb_nftmacremote` instead belongs to a temporary policy (15-minute default).
The implementation DNATs selected clients' TCP/UDP port 53 traffic to the chosen
external resolver. A full AdBlock restart is required to replace existing nft rules.

Sources:
- https://github.com/openwrt/packages/blob/master/net/adblock/README.md
- https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.sh

## Changes

- Remove the separate Reports tile/switch from the AdBlock page.
- Keep detailed report navigation in DNS Activity. Previously disabled collection
  can still be enabled from the stats placeholder.
- Add Exclude Devices with searchable MAC-based device selection and editable
  IPv4/IPv6 resolver addresses, validation, save progress, errors, and retry.
- Preserve saved active MAC exclusions even when devices are offline or discovery fails.
- Preserve configured resolvers; where unset, offer Cloudflare `1.1.1.1` and
  `2606:4700:4700::1111`. These are app choices, not upstream's built-in defaults
  (`86.54.11.100` and `2a13:1001::86:54:11:100` in the reviewed source).
- Write UCI using structured RPC requests; commit and restart AdBlock on Save.
- Keep feeds, report flags, forced DNS, temporary remote policy, filtered policy,
  and existing interface lists untouched. Resolver settings are shared with the
  native interface bypass policy, if one is already active.
- Removing the final MAC disables unfiltered routing unless an existing active
  interface policy still needs it. Refuse changes that would silently activate
  dormant interface exclusions or remove both resolvers from an active policy.
- Detect nftables/native option support and disable saving on unsupported routers.
- Require an online router connection to load or save exclusions.

## Verification

- 61 focused tests passed across exclusions service/UI, AdBlock UI, report model/API,
  and collector. Covers policy preservation, validation, RPC/service failures,
  disabled/unsupported states, offline device preservation, retry, and narrow layout.
- Targeted analyzer and whitespace checks passed.
- No APK built; no live-router changes or enforcement test performed.

## Limitations

This is the native persistent DNS bypass, not a firewall device-access exemption.
It does not unblock quarantined devices, configure routes, or affect encrypted DNS.
Bypassed requests do not reach local dnsmasq and will not be recorded by Openwalla's
dnsmasq-based collector. MAC address changes require updating exclusions. DNS caches
and existing connections can delay the visible effect of policy changes.

## Rollback

Revert only this task's exclusions service/screen, AppState methods, AdBlock tile,
and related tests. Reverting app code does not remove saved router policy. Remove
MACs through the exclusions page before rollback, or adjust the native UCI policy
in LuCI and restart AdBlock. No SQLite schema change is involved.
