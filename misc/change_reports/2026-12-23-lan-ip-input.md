# LAN IPv4 Input

## Scope
- Confirmed Manage Device > LAN IP Address and Network interface settings already open the same showNetworkInterfaceEditor panel.
- Restrict IP Address, Subnet Mask, Start IP Address, and End IP Address to ASCII digits and dots for typed and pasted input; request a decimal numeric keyboard.
- Preserve partial addresses during editing and existing save-time IPv4/subnet/DHCP validation.
- Leave DNS input unrestricted for IPv6 and lease-time input unrestricted for units such as 12h.
- Version: 1.0.600+502.

## Verification
- Seven LAN-input and Wi-Fi layout tests passed.
- New tests open the editor through Manage Device and the shared Network entry point, check filtered text, deletion, partial addresses, keyboard type, and unchanged DNS/lease-time editing.
- Existing DHCP switch panel emits a ListTile background/ink styling diagnostic with the default test theme; tests tolerate only that specific diagnostic. Layout unchanged.
- flutter analyze --no-pub: no issues.
- git diff --check: clean. No APK generated or live router configuration changed.
