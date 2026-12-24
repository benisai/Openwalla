# Optional dnsmasq Reporting Backend

## Scope
- Keep tcpdump as the default and add `openwalla.adblock_reports.backend=dnsmasq` as an experimental option.
- Add a Reporting backend menu in AdBlock Reports, confirmation before pausing native LuCI capture, and a selected-backend label. Existing SQLite history, search, pagination, and statistics remain intact.
- Apply changes using `openwalla-adblock-reports set-backend dnsmasq|tcpdump`, not raw UCI alone. Preserve/restore original dnsmasq logging and native capture settings, validate the DNS instance, and attempt restoration on setup failure.
- Import completed A/AAAA queries incrementally from a private RAM log. Correlate extended query IDs/client IPs, including across collection boundaries. Ignore unknown/failed results; require active AdBlock rule matches for local/cache denials, including suffixes and allow exceptions.
- Commit byte cursors and pending queries with event inserts; retain query identities and existing SQLite pruning. Limit pending queries, candidate suffixes, and snapshot budgets. Native tcpdump semantics are unchanged.
- Rotate using inode-preserving copy/truncate for OpenWrt's file-bound dnsmasq jail. Preserve the unread copied tail and offset; do not restart DNS for routine rotation. There is a small copy/truncate arrival-loss window, documented as diagnostic rather than audit-grade logging.
- Deploy both helper files through the AdBlock installer and component updater; remove them during uninstall after restoring logging. New query backend metadata is opt-in; newer apps fall back for old helpers, and legacy query clients keep their original output format.
- Document CLI switching, retained-history source inspection, limitations, and CPU/RAM comparison in `openwrt-setup/standalone/ADBLOCK-REPORT-BACKENDS.md`.
- Version: 1.0.603+505.

## Verification
- 66 targeted collector/API/UI/install/component tests passed, followed by the Reports suite with two additional responsive confirmation/cancel tests (68 unique tests total).
- Coverage includes allowed/blocked/IPv6 queries, external NXDOMAIN and SERVFAIL exclusion, CNAME rule matches, partial lines, cross-batch replies, rotation, pruning without resurrection, transaction retry, existing history, settings restoration, setup failure, old helper compatibility, and switch-back UI.
- flutter analyze --no-pub: clean. Shell syntax checks, formatting checks, and git diff --check: clean.
- No APK generated or live router changed. CPU/RAM savings are not claimed; live OpenWrt/jail and performance testing remain required.

## References
- https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html
- https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.sh
- https://github.com/openwrt/openwrt/blob/master/package/network/services/dnsmasq/files/dnsmasq.init
