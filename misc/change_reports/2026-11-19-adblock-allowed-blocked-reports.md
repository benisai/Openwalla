# AdBlock Allowed and Blocked DNS Reports

## Scope

Extend the existing dnsmasq-to-SQLite collector and report page. No changes to
firewall policy, DNS blocking, native tcpdump reporting, cron jobs, or installers.

## Behavior

- Save successful upstream, cached, configured, and hosts-file answers as allowed.
- Save confirmed local AdBlock rule matches as blocked.
- Omit failures, unconfirmed negatives, unanswered queries, and unmatched responses.
- Wait for a terminal answer after CNAME responses and preserve the requested domain.
- Keep one event per correlated query, including when multiple answers arrive.
- Retain existing identity lookup, batched writes, search, and cursor pagination.
- Share the existing 24-hour / 10,000-row default limits across both outcomes.
  Allowed traffic may therefore shorten the retained history on busy networks.

## Compatibility and UI

Add an outcome column on collector startup, preserving existing rows as blocked.
The new app reads both legacy blocked-only rows and new outcome-bearing rows.
The updated helper can query an older database before migration. Report rows show
Allowed or Blocked, and the heading counts DNS queries rather than blocked queries.

## Files

- `openwrt-setup/files/openwalla-adblock-reports.awk`
- `openwrt-setup/files/openwalla-adblock-reports.sh`
- `lib/models/adblock_report.dart`
- `lib/screens/adblock_reports_screen.dart`
- `test/adblock_report_runner_test.dart`
- `test/adblock_reports_test.dart`
- `test/adblock_screen_test.dart`

## Verification

- 44 focused tests passed across the collector, model, report API, and AdBlock UI.
- Targeted Flutter analysis passed with no issues.
- Shell syntax and git whitespace checks passed.
- No APK built and no live-router test performed.

## Deployment and Limitations

Use the updated app and rerun the AdBlock installer in Router Setup to deploy the
helper/parser, then enable Reports. The installer already deploys both files.
This remains the Openwalla SQLite pipeline, not an import of native LuCI captures.
It only observes the selected dnsmasq instance; encrypted DNS bypassing that
resolver is not captured. Native reporting settings retain their previous behavior.

## Rollback

Restore only the scoped source/test files above and redeploy the previous helper
and parser. The added database column has a blocked default, so the older collector
can continue inserting blocked-only events. Existing allowed rows remain unless
explicitly removed; do not delete the database just to roll back code.
