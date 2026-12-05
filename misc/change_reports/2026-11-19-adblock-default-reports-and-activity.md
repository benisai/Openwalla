# Default AdBlock Reports and DNS Activity

## Changes

- Enable Openwalla SQLite reports by default in fresh configuration and AdBlock installs.
- Preserve an existing explicit Openwalla Reports preference, including disabled.
- Add a theme-aware DNS Activity panel below Block Ads while reporting is enabled.
- Show recorded query totals, allowed/blocked counts, and blocked percentage.
- Show hourly allowed/blocked stacked bars for the last 24 hours, with tap tooltips.
- Provide View reports navigation to the existing searchable report page.
- Refresh statistics on page load, pull-to-refresh, settings saves, and return from details.
- Load statistics independently so a report failure does not disable AdBlock controls.
- Hide the panel when AdBlock or reporting is disabled.

## Data and Scope

The existing SQLite query now returns aggregate counts and hourly buckets.
Aggregates cover retained records independently of the requested row page size.
Legacy blocked-only helper output remains readable by the updated app.
There are no new tables, collection processes, dependencies, or retention increases.
Totals cover retained history; hourly bars cover retained events in the last 24 hours.
Default retention remains 24 hours / 10,000 rows, so high traffic can shorten history.

Native LuCI/tcpdump reporting remains separate and is not enabled by this change.
The existing behavior of disabling native reporting when saving app AdBlock settings
is unchanged. No firewall, DNS policy, or unrelated feature changes are included.

## Verification

- 48 focused collector, report-model/API, and AdBlock UI tests passed.
- Includes aggregate pagination independence, empty/error handling, report navigation,
  and narrow-screen light/dark layout checks with enlarged text and expanded feeds.
- Targeted Flutter analysis passed; shell syntax and whitespace checks passed.
- No APK built and no live-router installation performed.

## Deployment

Use the updated app and rerun the AdBlock installer to deploy the extended query helper.
Existing users who explicitly disabled Reports must turn it on themselves.

## Rollback

Restore the default flag, installer default, query summary/hour output, and stats UI/model
changes from this task only. Preserve the earlier allowed/blocked collector work.
No database rollback is needed because this task adds no storage schema changes.
