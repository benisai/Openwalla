import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/widgets/dashboard_network_panel.dart';

Map<String, dynamic> sample() => {
  'ethernetPorts': [
    {'name': 'lan1', 'label': 'LAN 1', 'up': true},
    {'name': 'lan2', 'label': 'LAN 2', 'up': false},
    {'name': 'wan', 'label': 'WAN'},
  ],
  'interfaceDump': {
    'interface': [
      {'interface': 'loopback', 'up': true},
      {'interface': 'lan', 'up': true},
      {'interface': 'wan', 'up': true},
      {'interface': 'wwan', 'up': false},
      {'interface': 'vpn'},
      {'interface': 'lan', 'up': true},
    ],
  },
  'wireless': {
    'radio0': {
      'up': true,
      'interfaces': [
        {
          'section': 'ap0',
          'config': {'mode': 'ap', 'ssid': 'Openwalla'},
        },
        {
          'section': 'ap0',
          'config': {'mode': 'ap', 'ssid': 'Openwalla'},
        },
        {
          'section': 'uplink',
          'config': {'mode': 'sta'},
        },
        {
          'section': 'disabled',
          'config': {'mode': 'ap', 'disabled': '1'},
        },
      ],
    },
    'radio1': {
      'up': true,
      'interfaces': [
        {
          'section': 'ap1',
          'iwinfo': {'mode': 'Master', 'ssid': 'Openwalla'},
        },
      ],
    },
    'radio2': {
      'up': false,
      'interfaces': [
        {
          'section': 'ap2',
          'config': {'mode': 'ap'},
        },
      ],
    },
  },
};

void main() {
  final captureKey = GlobalKey();
  setUpAll(() async {
    final dir = Platform.environment['NETWORK_PANEL_FONT_DIR'];
    if (dir == null) return;
    for (final entry in {
      'NetworkTest': 'Roboto-Regular.ttf',
      'MaterialIcons': 'MaterialIcons-Regular.otf',
    }.entries) {
      final font = FontLoader(entry.key)
        ..addFont(
          File('$dir/${entry.value}').readAsBytes().then(ByteData.sublistView),
        );
      await font.load();
    }
  });

  Future<void> mount(
    WidgetTester tester,
    Map<String, dynamic> data, {
    double width = 390,
    double scale = 1,
    bool dark = true,
    VoidCallback? onNetwork,
    VoidCallback? onWifi,
    bool showWifi = true,
  }) async {
    tester.view.physicalSize = Size(width, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme = dark ? ThemeData.dark() : ThemeData.light();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme.copyWith(
          textTheme: theme.textTheme.apply(
            fontFamily: Platform.environment['NETWORK_PANEL_FONT_DIR'] == null
                ? null
                : 'NetworkTest',
          ),
        ),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: RepaintBoundary(
              key: captureKey,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      border: Border.all(color: const Color(0xFF313C52)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: DashboardNetworkPanel(
                        data: data,
                        onNetwork: onNetwork ?? () {},
                        onWifi: onWifi ?? () {},
                        showWifi: showWifi,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'counts LAN networks and active APs, not WAN, VPN, loopback or repeaters',
    (tester) async {
      await mount(tester, sample());
      expect(find.text('1 Networks'), findsOneWidget);
      expect(find.text('2 Wi-Fi'), findsOneWidget);
      expect(find.byTooltip('LAN 2: Down'), findsOneWidget);
      expect(find.byTooltip('WAN: Unknown'), findsOneWidget);
      expect(find.byTooltip('LAN 1: Up'), findsOneWidget);
      expect(find.byKey(const ValueKey('network-port-vpn')), findsNothing);
      expect(find.byKey(const ValueKey('network-port-wwan')), findsNothing);
      expect(find.byTooltip('loopback: Up'), findsNothing);
    },
  );

  testWidgets('network and Wi-Fi actions navigate separately', (tester) async {
    var network = 0;
    var wifi = 0;
    await mount(
      tester,
      sample(),
      onNetwork: () => network++,
      onWifi: () => wifi++,
    );
    await tester.tap(find.byKey(const ValueKey('dashboard-network-open')));
    await tester.tap(find.byKey(const ValueKey('dashboard-network-Networks')));
    await tester.tap(find.byKey(const ValueKey('dashboard-network-Wi-Fi')));
    expect(network, 2);
    expect(wifi, 1);
  });

  testWidgets(
    'counts custom LAN bridges and VLAN devices, including down networks',
    (tester) async {
      final data = sample();
      data['networkDevices'] = {
        'guest_bridge': {'bridge': true},
        'tagged_iot': {'type': '8021q'},
        'overlay0': {'tunnel': true},
      };
      data['interfaceDump'] = {
        'interface': [
          {
            'interface': 'lan',
            'proto': 'dhcp',
            'route': [
              {'target': '0.0.0.0', 'mask': 0},
            ],
          },
          {'interface': 'lan', 'device': 'br-lan'},
          {'interface': 'guest', 'device': 'guest_bridge'},
          {'interface': 'iot', 'device': 'br-lan.20', 'up': false},
          {'interface': 'cameras', 'device': 'eth0.30'},
          {'interface': 'lab', 'device': 'tagged_iot'},
          {'interface': 'vlan40', 'up': false},
          {'interface': 'wan', 'device': 'eth0.2'},
          {'interface': 'wwan', 'device': 'br-uplink'},
          {
            'interface': 'internet',
            'device': 'eth0.99',
            'route': [
              {'target': '0.0.0.0', 'mask': 0},
            ],
          },
          {
            'interface': 'internet6',
            'device': 'eth0.99',
            'route': [
              {'target': '::', 'mask': '0'},
            ],
          },
          {'interface': 'remote', 'device': 'br-remote', 'proto': 'wireguard'},
          {'interface': 'overlay', 'device': 'overlay0'},
          {'interface': 'lan6', 'device': 'br-lan', 'proto': 'dhcpv6'},
          {'interface': 'loopback', 'device': 'lo'},
          {'interface': 'unclassified'},
        ],
      };
      await mount(tester, data);
      expect(find.text('6 Networks'), findsOneWidget);
      expect(find.text('2 Wi-Fi'), findsOneWidget);
      expect(find.byTooltip('LAN and VLAN networks'), findsOneWidget);
    },
  );
  testWidgets(
    'hidden Wi-Fi removes its icon and count without hiding Ethernet',
    (tester) async {
      await mount(tester, sample(), width: 320, scale: 1.5, showWifi: false);
      expect(
        find.byKey(const ValueKey('dashboard-network-Wi-Fi')),
        findsNothing,
      );
      expect(find.byTooltip('Active Wi-Fi access points'), findsNothing);
      expect(find.byIcon(Icons.wifi_rounded), findsNothing);
      expect(find.text('1 Networks'), findsOneWidget);
      expect(find.byKey(const ValueKey('network-port-lan1')), findsOneWidget);
      expect(tester.takeException(), isNull);
      final path = Platform.environment['NETWORK_PANEL_HIDDEN_SCREENSHOT'];
      if (path != null) {
        final boundary =
            captureKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(path).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await mount(tester, sample(), showWifi: true);
      expect(find.text('2 Wi-Fi'), findsOneWidget);
    },
  );
  for (final count in [3, 4, 5, 8]) {
    testWidgets(
      '$count physical ports show at most four icons and an accurate overflow',
      (tester) async {
        final data = sample();
        data['ethernetPorts'] = [
          for (var i = 1; i <= count; i++)
            {'name': 'lan$i', 'label': 'LAN $i', 'up': i.isEven},
        ];
        await mount(tester, data, width: 320);
        for (var i = 1; i <= count; i++) {
          expect(
            find.byKey(ValueKey('network-port-lan$i')),
            i <= 4 ? findsOneWidget : findsNothing,
          );
        }
        expect(find.text('1 Networks'), findsOneWidget);
        expect(find.text('2 Wi-Fi'), findsOneWidget);
        if (count > 4) {
          expect(find.text('+${count - 4}'), findsOneWidget);
          expect(
            find.byTooltip('${count - 4} more Ethernet ports'),
            findsOneWidget,
          );
          final lastPort = tester.getRect(
            find.byKey(const ValueKey('network-port-lan4')),
          );
          final overflow = tester.getRect(
            find.byKey(const ValueKey('network-port-overflow')),
          );
          expect(lastPort.right, lessThanOrEqualTo(overflow.left));
          expect(lastPort.center.dy, closeTo(overflow.center.dy, 1));
        } else {
          expect(
            find.byKey(const ValueKey('network-port-overflow')),
            findsNothing,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('unknown data differs from reported zero on wired-only routers', (
    tester,
  ) async {
    await mount(tester, {});
    expect(find.text('-- Networks'), findsOneWidget);
    expect(find.text('-- Wi-Fi'), findsOneWidget);
    await mount(tester, {
      'interfaceDump': {'interface': []},
      'wireless': {},
    });
    expect(find.text('0 Networks'), findsOneWidget);
    expect(find.text('0 Wi-Fi'), findsOneWidget);
  });

  testWidgets(
    'malformed optional data is safe and many interfaces are bounded',
    (tester) async {
      await mount(tester, {
        'interfaceDump': {
          'interface': [
            null,
            'bad',
            {},
            for (var i = 0; i < 20; i++)
              {
                'interface': 'very-long-network-$i',
                'device': 'br-guest$i',
                'up': i.isEven,
              },
          ],
        },
        'wireless': {
          'radio0': null,
          'radio1': {
            'interfaces': [null, 1, {}],
          },
        },
      });
      expect(find.text('20 Networks'), findsOneWidget);
      expect(find.text('+16'), findsNothing);
      expect(find.text('Ports unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 430.0, 1000.0]) {
    for (final dark in [true, false]) {
      testWidgets(
        'panel fits $width in ${dark ? 'dark' : 'light'} theme at large text',
        (tester) async {
          final data = sample();
          data['ethernetPorts'] = [
            for (var i = 1; i <= 8; i++)
              {'name': 'lan$i', 'label': 'LAN $i', 'up': i.isEven},
          ];
          await mount(tester, data, width: width, scale: 1.5, dark: dark);
          expect(find.text('+4'), findsOneWidget);
          expect(tester.takeException(), isNull);
          final panel = tester.getRect(
            find.byKey(const ValueKey('dashboard-network-panel')),
          );
          expect(panel.height, lessThan(110));
          final network = tester.getRect(
            find.byKey(const ValueKey('dashboard-network-open')),
          );
          final counts = tester.getRect(
            find.byKey(const ValueKey('dashboard-network-Networks')),
          );
          final wifi = tester.getRect(
            find.byKey(const ValueKey('dashboard-network-Wi-Fi')),
          );
          expect(network.right, lessThanOrEqualTo(counts.left));
          expect(counts.right, lessThan(wifi.left));
          expect(wifi.right, lessThanOrEqualTo(panel.right));
          final path = Platform.environment['NETWORK_PANEL_SCREENSHOT'];
          if (width == 320 && dark && path != null) {
            final boundary =
                captureKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(path).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
        },
      );
    }
  }
}
