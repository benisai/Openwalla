import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/router.dart';
import 'package:openwalla/services/router_access_guard.dart';
import 'package:openwalla/services/router_mode_service.dart';
import 'support/router_mode_fakes.dart';

void main() {
  tearDown(() => RouterAccessGuard.offline = false);
  test('validates IPv4 octets, masks, gateway subnet and host addresses', () {
    expect(
      RouterModeService.validApAddress(
        '192.168.8.2',
        '255.255.255.0',
        '192.168.8.1',
      ),
      true,
    );
    for (final ip in [
      '999.999.999.999',
      '192.168.8',
      '192.168.8.0',
      '192.168.8.255',
      '192.168.8.1',
      '224.1.1.2',
      '127.0.0.2',
    ]) {
      expect(
        RouterModeService.validApAddress(ip, '255.255.255.0', '192.168.8.1'),
        false,
      );
    }
    expect(
      RouterModeService.validApAddress(
        '192.168.8.2',
        '255.0.255.0',
        '192.168.8.1',
      ),
      false,
    );
    expect(
      RouterModeService.validApAddress(
        '192.168.8.2',
        '255.255.255.0',
        '192.168.9.1',
      ),
      false,
    );
  });
  test(
    'preserves HTTP port and never changes profile merely by probing',
    () async {
      final api = ModeApi();
      final service = modeService(api);
      final transaction = await prepareMode(service);
      expect(service.addressFor(transaction.targetIp), '192.168.8.2:8080');
      final ready = await service.probe(transaction.targetIp);
      expect(ready.ready, true);
      expect(service.router.ipAddress, '192.168.1.1:8080');
      expect(api.commands.where((args) => args.first == 'confirm'), isEmpty);
      expect(await service.confirm(transaction), '192.168.8.2:8080');
      expect(
        api.commands.where((args) => args.first == 'confirm'),
        hasLength(1),
      );
      expect(await service.confirm(transaction), '192.168.8.2:8080');
    },
  );
  test('a different router identity is never confirmed', () async {
    final api = ModeApi();
    final service = modeService(api);
    final transaction = await prepareMode(service);
    api.serial = 'different-router';
    await expectLater(service.confirm(transaction), throwsStateError);
    expect(api.commands.where((args) => args.first == 'confirm'), isEmpty);
  });
  test('wrong nonce and unready runtime state cannot be confirmed', () async {
    final api = ModeApi();
    final service = modeService(api);
    final transaction = await prepareMode(service);
    api.ready = false;
    await expectLater(service.confirm(transaction), throwsStateError);
    api.ready = true;
    api.pending = 'different-transaction';
    await expectLater(service.confirm(transaction), throwsStateError);
    expect(api.commands.where((args) => args.first == 'confirm'), isEmpty);
  });
  test(
    'lost prepare response is not retried; the original transaction can be confirmed',
    () async {
      final api = ModeApi()..losePrepareReply = true;
      final service = modeService(api);
      final transaction = await prepareMode(service);
      expect(
        api.commands.where((args) => args.first == 'prepare'),
        hasLength(1),
      );
      await service.confirm(transaction);
      expect(api.mode, 'ap');
    },
  );
  test(
    'offline viewing and missing helpers never execute a mode change',
    () async {
      final api = ModeApi();
      final service = modeService(api);
      RouterAccessGuard.offline = true;
      await expectLater(service.load(), throwsStateError);
      expect(api.commands, isEmpty);
      RouterAccessGuard.offline = false;
      api.missing = true;
      await expectLater(service.load(), throwsStateError);
      expect(api.commands.where((args) => args.first == 'prepare'), isEmpty);
    },
  );
  test(
    'Router profile mode survives JSON and copy updates without changing identity',
    () {
      final router = modeService(
        ModeApi(),
      ).router.copyWith(operatingMode: 'ap');
      final restored = Router.fromJson(router.toJson());
      expect(restored.operatingMode, 'ap');
      expect(restored.copyWith(ipAddress: '192.168.8.2').operatingMode, 'ap');
      expect(restored.fingerprint, 'serial:mode-test');
    },
  );
}
