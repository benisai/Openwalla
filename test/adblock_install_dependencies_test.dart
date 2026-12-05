import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final common = File(
    'openwrt-setup/standalone/lib/openwalla-standalone-common.sh',
  ).absolute.path;
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('adblock-deps-'),
  );
  tearDown(() => root.delete(recursive: true));

  Future<ProcessResult> check({
    bool adblock = true,
    bool tcpdump = false,
    bool any = false,
    bool fail = false,
    bool dedicated = false,
  }) => Process.run(
    '/bin/sh',
    [
      '-c',
      r'''
id() { printf '0\n'; }
. "$COMMON"
have_cmd() {
  case "$1" in
    adblock.sh) [ "$HAS_ADBLOCK" = 1 ];;
    tcpdump) [ "$HAS_TCPDUMP" = 1 ];;
    *) command -v "$1" >/dev/null 2>&1;;
  esac
}
uci() { printf '%s\n' "$REPORT_INTERFACE"; }
install_pkg_if_available() {
  printf 'PACKAGE:%s\n' "$1"
  [ "$FAIL_INSTALL" = 0 ]
}
"$TARGET"
''',
    ],
    environment: {
      'COMMON': common,
      'OPENWALLA_RUNTIME_DIR': root.path,
      'HAS_ADBLOCK': adblock ? '1' : '0',
      'HAS_TCPDUMP': tcpdump ? '1' : '0',
      'REPORT_INTERFACE': any ? 'any' : 'br-lan',
      'FAIL_INSTALL': fail ? '1' : '0',
      'TARGET': dedicated
          ? 'install_adblock_capture_package'
          : 'install_existing_adblock_capture_package',
    },
  );

  test(
    'Basic installs mini when AdBlock is present and capture is missing',
    () async {
      final result = await check();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect('${result.stdout}', contains('PACKAGE:tcpdump-mini'));
    },
  );
  test(
    'Basic does not add capture or AdBlock when AdBlock is absent',
    () async {
      final result = await check(adblock: false);
      expect(result.exitCode, 0);
      expect('${result.stdout}', isNot(contains('PACKAGE:')));
    },
  );
  test('existing tcpdump is preserved without requesting mini', () async {
    for (final dedicated in [false, true]) {
      final result = await check(tcpdump: true, dedicated: dedicated);
      expect(result.exitCode, 0);
      expect('${result.stdout}', isNot(contains('PACKAGE:')));
    }
  });
  test('any interface requests full tcpdump for both install paths', () async {
    for (final dedicated in [false, true]) {
      final result = await check(any: true, dedicated: dedicated);
      expect(result.exitCode, 0);
      expect('${result.stdout}', contains('PACKAGE:tcpdump\n'));
      expect('${result.stdout}', isNot(contains('PACKAGE:tcpdump-mini')));
    }
  });
  test(
    'dependency installation failures propagate instead of reporting success',
    () async {
      expect((await check(fail: true)).exitCode, isNot(0));
    },
  );
  test('Basic and dedicated installers call the shared check', () {
    final basic = File(
      'openwrt-setup/standalone/install-standard-apps.sh',
    ).readAsStringSync();
    final adblock = File(
      'openwrt-setup/standalone/install-adblock.sh',
    ).readAsStringSync();
    expect(
      basic,
      contains('install_existing_adblock_capture_package || exit 1'),
    );
    expect(adblock, contains('install_adblock_capture_package || exit 1'));
  });
}
