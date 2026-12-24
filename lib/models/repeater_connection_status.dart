/// A configured/enabled station is not connected until it is associated with
/// the saved upstream network. This does not imply working internet access.
bool repeaterIsAssociated({
  required bool enabled,
  required String ssid,
  String bssid = '',
  Map? radio,
  Map? runtime,
}) {
  if (!enabled ||
      runtime == null ||
      radio?['up'] == false ||
      radio?['disabled'] == true ||
      radio?['pending'] == true ||
      runtime['up'] == false) {
    return false;
  }
  final info = runtime['iwinfo'];
  if (info is! Map ||
      info['associated'] == false ||
      runtime['associated'] == false) {
    return false;
  }
  final liveSsid = info['ssid']?.toString() ?? '';
  final liveBssid = info['bssid']?.toString().toLowerCase() ?? '';
  if (ssid.isEmpty ||
      liveSsid != ssid ||
      !RegExp(r'^[0-9a-f]{2}(:[0-9a-f]{2}){5}$').hasMatch(liveBssid) ||
      liveBssid == '00:00:00:00:00:00' ||
      liveBssid == 'ff:ff:ff:ff:ff:ff') {
    return false;
  }
  return bssid.isEmpty || liveBssid == bssid.toLowerCase();
}
