# Tablet Device Tiles And Usage Labels

Version: 1.0.591+493

## Device Tiles

- Online, Blocked and Offline status tiles use a square aspect ratio.
- Centered the tile row with a 480 logical-pixel maximum width, avoiding oversized
  stretched tiles on tablets while retaining a three-column layout on phones.
- Loading placeholders use the same dimensions. Content scales down only when
  necessary to fit small screens or larger accessibility text.
- Counts, selected indicators and filtering actions are unchanged.

## Statistics Labels

- Numeric usage labels are rounded to at most three decimal places, with trailing
  zeroes removed. For example, 0.00869 becomes 0.009; 0.00001 becomes 0.
- This is display formatting only. Stored byte counts, chart heights and existing
  byte-formatted tap details are unchanged.

## Verification

- 26 tests passed across device page loading/layout, usage formatting/settings
  and the statistics chart/header/offline behavior.
- Device layout tested at widths 320, 390, 800 and 1280, with text scales 1 and
  1.5. Tests verify square dimensions, maximum tile size, filter taps and no errors.
- Focused Flutter analysis: no issues.
- `git diff --check`: passed.
- No APK built or physical-tablet testing performed.
