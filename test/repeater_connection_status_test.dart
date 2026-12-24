import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/repeater_connection_status.dart';

void main() {
  Map<String, dynamic> runtime({
    String ssid = 'Home',
    String bssid = '02:11:22:33:44:55',
  }) => {
    'iwinfo': {'ssid': ssid, 'bssid': bssid},
  };

  test('enabled or running radio alone never implies association', () {
    expect(repeaterIsAssociated(enabled: true, ssid: 'Home'), false);
    expect(
      repeaterIsAssociated(
        enabled: true,
        ssid: 'Home',
        radio: {'up': true},
        runtime: {
          'config': {'ssid': 'Home'},
        },
      ),
      false,
    );
  });
  test('matches live SSID and optional pinned BSSID', () {
    expect(
      repeaterIsAssociated(enabled: true, ssid: 'Home', runtime: runtime()),
      true,
    );
    expect(
      repeaterIsAssociated(
        enabled: true,
        ssid: 'Home',
        runtime: runtime(ssid: 'Hotel'),
      ),
      false,
    );
    expect(
      repeaterIsAssociated(
        enabled: true,
        ssid: 'Home',
        bssid: '02:11:22:33:44:66',
        runtime: runtime(),
      ),
      false,
    );
    expect(
      repeaterIsAssociated(
        enabled: true,
        ssid: 'Home',
        bssid: '02:11:22:33:44:55',
        runtime: runtime(),
      ),
      true,
    );
  });
  test('disabled, down or explicitly unassociated stations are inactive', () {
    expect(
      repeaterIsAssociated(enabled: false, ssid: 'Home', runtime: runtime()),
      false,
    );
    for (final radio in [
      {'up': false},
      {'pending': true},
      {'disabled': true},
    ]) {
      expect(
        repeaterIsAssociated(
          enabled: true,
          ssid: 'Home',
          runtime: runtime(),
          radio: radio,
        ),
        false,
      );
    }
    expect(
      repeaterIsAssociated(
        enabled: true,
        ssid: 'Home',
        runtime: {...runtime(), 'associated': false},
      ),
      false,
    );
  });
  test('empty, zero and broadcast BSSIDs are not a connection', () {
    for (final bssid in [
      '',
      '00:00:00:00:00:00',
      'ff:ff:ff:ff:ff:ff',
      'unknown',
    ]) {
      expect(
        repeaterIsAssociated(
          enabled: true,
          ssid: 'Home',
          runtime: runtime(bssid: bssid),
        ),
        false,
      );
    }
  });
}
