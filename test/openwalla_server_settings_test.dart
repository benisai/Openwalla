import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/services/openwalla_server_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('flow server settings persist and remain isolated per router', () async {
    final store = OpenwallaServerSettingsStore();
    final flows = OpenwallaServerSettingsStore();
    await store.save(
      'router-a',
      const OpenwallaServerSettings(
        serverUrl: 'http://server:2020/',
        apiToken: 'first-token',
      ),
    );
    final shared = await flows.load(
      'router-a',
      legacyServerUrl: 'http://old:2020',
    );
    expect(shared.serverUrl, 'http://server:2020');
    expect(shared.apiToken, 'first-token');
    await flows.save(
      'router-a',
      const OpenwallaServerSettings(
        serverUrl: 'https://new-server',
        apiToken: 'second-token',
      ),
    );
    final updated = await store.load('router-a');
    expect(updated.serverUrl, 'https://new-server');
    expect(updated.apiToken, 'second-token');
    expect((await store.load('router-b')).serverUrl, isEmpty);
  });

  test('migrates existing flow URL and secure token together', () async {
    FlutterSecureStorage.setMockInitialValues({
      'netify_server_token:router-a': 'old-token',
    });
    final store = OpenwallaServerSettingsStore();
    final migrated = await store.load(
      'router-a',
      legacyServerUrl: 'http://existing-server:2020/',
    );
    expect(migrated.apiToken, 'old-token');
    expect(migrated.serverUrl, 'http://existing-server:2020');
    expect(
      (await OpenwallaServerSettingsStore().load('router-a')).serverUrl,
      migrated.serverUrl,
    );
  });

  test('migrates saved Tunnel settings ahead of legacy flow settings', () async {
    FlutterSecureStorage.setMockInitialValues({
      'tunnelMonitor:router-a':
          '{"serverUrl":"http://tunnel-server:2020","apiToken":"tunnel-token"}',
      'netify_server_token:router-a': 'old-token',
    });
    final store = OpenwallaServerSettingsStore();
    final migrated = await store.load(
      'router-a',
      legacyServerUrl: 'http://old:2020',
    );
    expect(migrated.serverUrl, 'http://tunnel-server:2020');
    expect(migrated.apiToken, 'tunnel-token');
    await store.save(
      'router-a',
      const OpenwallaServerSettings(serverUrl: 'http://new:2020'),
    );
    final updated = await store.load(
      'router-a',
      legacyServerUrl: 'http://old:2020',
    );
    expect(updated.serverUrl, 'http://new:2020');
    expect(updated.apiToken, isEmpty);
  });

  test('empty first load does not prevent later legacy migration', () async {
    final store = OpenwallaServerSettingsStore();
    expect((await store.load('router-a')).serverUrl, isEmpty);
    final migrated = await store.load(
      'router-a',
      legacyServerUrl: 'http://server:2020',
    );
    expect(migrated.serverUrl, 'http://server:2020');
  });

  test('connection writes do not change collector configuration', () async {
    FlutterSecureStorage.setMockInitialValues({
      'collectorMode:router-a': 'local',
    });
    await OpenwallaServerSettingsStore().save(
      'router-a',
      const OpenwallaServerSettings(
        serverUrl: 'http://server:2020',
        apiToken: 'token',
      ),
    );
    final values = await const FlutterSecureStorage().readAll();
    expect(values['collectorMode:router-a'], 'local');
    expect(values.keys.toSet(), {
      'collectorMode:router-a',
      'openwalla_server:router-a',
    });
  });

  test('flow endpoint retains base path validation', () {
    const settings = OpenwallaServerSettings(
      serverUrl: 'https://server/openwalla/',
    );
    expect(
      settings.endpoint('/api/v1/flows').toString(),
      'https://server/openwalla/api/v1/flows',
    );
    expect(
      settings.endpoint('/api/v1/health').toString(),
      'https://server/openwalla/api/v1/health',
    );
  });

  test(
    'invalid server URLs remain rejected without overwriting credentials',
    () async {
      final store = OpenwallaServerSettingsStore();
      await store.save(
        'router-a',
        const OpenwallaServerSettings(
          serverUrl: 'https://server',
          apiToken: 'keep-token',
        ),
      );
      for (final url in [
        'server:2020',
        'ftp://server',
        'https://user:password@server',
        'https://server?token=secret',
        'https://server/#fragment',
      ]) {
        await expectLater(
          store.save('router-a', OpenwallaServerSettings(serverUrl: url)),
          throwsFormatException,
        );
      }
      final settings = await store.load('router-a');
      expect(settings.serverUrl, 'https://server');
      expect(settings.apiToken, 'keep-token');
    },
  );
}
