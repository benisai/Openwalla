# Match Device Tiles To Dashboard Summary Tiles

Version: 1.0.593+495

- Device status tiles now use the dashboard summary tiles' content-driven height,
  padding, icon dimensions, typography and 10-pixel column gaps. The three tiles
  still share the full page width; no fixed height or width cap is applied.
- Extracted their common content into `SummaryTileContent`, used by both screens,
  so future changes cannot leave separate sizing formulas out of sync.
- Retained device filters, counts, colors, selected dots and existing surfaces.
- Loading tiles follow the same content dimensions to avoid a height jump.

## Verification

- 40 tests passed across device page layout/loading/filtering, dashboard network
  panel and dashboard shortcut visibility tests.
- Device tile dimensions compared against the dashboard content at widths 320,
  390, 800 and 1280, with text scales 1 and 1.5. Loading height also verified.
- Focused Flutter analysis: no issues. `git diff --check`: passed.
- No APK built or physical-tablet validation performed.
