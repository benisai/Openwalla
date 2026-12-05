# Full-Width Device Status Tiles

Version: 1.0.592+494

- Removed the status row's 480-pixel width cap. Online, Blocked and Offline now
  share the full available width equally, aligned with the page's side margins.
- Preserved the previous maximum height of 152 logical pixels. On narrow phones,
  height still follows tile width; tablets gain wider tiles without taller tiles.
- Loading placeholders use the same layout. Usage label formatting is unchanged.

## Verification

- Device page widget tests verify full-width edge alignment, equal widths,
  preserved height and filter interactions at widths 320, 390, 800 and 1280,
  using text scales 1 and 1.5.
- Focused Flutter analysis and device page tests passed.
- `git diff --check` passed. No APK built or physical-tablet test performed.
