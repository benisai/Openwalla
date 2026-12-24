import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/screens/interfaces_screen.dart';
import 'package:openwalla/screens/manage_device_screen.dart';
import 'package:openwalla/state/app_state.dart';

class _LanState extends ChangeNotifier implements AppState {
  final requestedInterfaces = <String>[];
  final savedConfigs = <OpenwrtNetworkInterfaceConfig>[];

  @override
  Future<bool> saveNetworkInterfaceConfig(
    OpenwrtNetworkInterfaceConfig config, {
    String? previousIpAddress,
    BuildContext? context,
  }) async {
    savedConfigs.add(config);
    return false;
  }

  @override
  Future<OpenwrtNetworkInterfaceConfig?> fetchNetworkInterfaceConfig(
    String interfaceName, {
    BuildContext? context,
  }) async {
    requestedInterfaces.add(interfaceName);
    return const OpenwrtNetworkInterfaceConfig(
      section: 'lan',
      interfaceName: 'lan',
      protocol: 'static',
      ipAddress: '192.168.1.1',
      netmask: '255.255.255.0',
      dnsServers: ['1.1.1.1'],
      dhcpSection: 'lan',
      dhcpEnabled: true,
      dhcpStart: 100,
      dhcpLimit: 100,
      leaseTime: '12h',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final manageRouter in [true, false]) {
    testWidgets(
      '${manageRouter ? 'Manage router' : 'Network'} uses filtered LAN editor',
      (tester) async {
        final state = _LanState();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [appStateProvider.overrideWith((ref) => state)],
            child: MaterialApp(
              home: manageRouter
                  ? const ManageDeviceScreen()
                  : Builder(
                      builder: (context) => Scaffold(
                        body: TextButton(
                          onPressed: () async {
                            await showNetworkInterfaceEditor(
                              context,
                              interfaceName: 'lan',
                            );
                          },
                          child: const Text('LAN settings'),
                        ),
                      ),
                    ),
            ),
          ),
        );
        final entry = find.text(
          manageRouter ? 'LAN IP Address' : 'LAN settings',
        );
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(state.requestedInterfaces, ['lan']);

        Finder field(String label) => find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );
        for (final label in [
          'IP Address',
          'Subnet Mask',
          'Start IP Address',
          'End IP Address',
        ]) {
          final input = field(label);
          await tester.ensureVisible(input);
          await tester.enterText(input, 'abc192.x168.2.123! -');
          expect(
            tester.widget<TextField>(input).controller!.text,
            '192.168.2.123',
          );
          expect(
            tester.widget<TextField>(input).keyboardType,
            const TextInputType.numberWithOptions(decimal: true),
          );
          await tester.enterText(input, '');
          expect(tester.widget<TextField>(input).controller!.text, '');
          await tester.enterText(input, '10.');
          expect(tester.widget<TextField>(input).controller!.text, '10.');
        }
        for (final entry in {
          'Upstream DNS Servers': '2001:4860:4860::8888',
          'Lease Time': '24h',
        }.entries) {
          await tester.ensureVisible(field(entry.key));
          await tester.enterText(field(entry.key), entry.value);
          expect(
            tester.widget<TextField>(field(entry.key)).controller!.text,
            entry.value,
          );
        }
        // The existing DHCP switch panel emits this framework styling warning.
        final warning = tester.takeException();
        if (warning != null) {
          expect(
            warning.toString(),
            startsWith(
              'ListTile background color or ink splashes may be invisible.',
            ),
          );
        }
        expect(tester.takeException(), isNull);

        Future<void> edit(String label, String value) async {
          await tester.ensureVisible(field(label));
          await tester.enterText(field(label), value);
        }

        Future<void> save() async {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          final button = find.widgetWithText(FilledButton, 'Save');
          await Scrollable.ensureVisible(
            tester.element(button),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          expect(button.hitTestable(), findsOneWidget);
          await tester.tap(button);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }

        for (final label in [
          'IP Address',
          'Subnet Mask',
          'Start IP Address',
          'End IP Address',
        ]) {
          for (final invalid in [
            '999.999.999.999',
            '192.168.1',
            '192.168.1.',
            '',
            '100',
          ]) {
            await edit('IP Address', '192.168.1.1');
            await edit('Subnet Mask', '255.255.255.0');
            await edit('Start IP Address', '192.168.1.100');
            await edit('End IP Address', '192.168.1.199');
            await edit(label, invalid);
            await save();
            expect(state.savedConfigs, isEmpty, reason: '$label: $invalid');
            expect(
              find.text(switch (label) {
                'IP Address' => 'Enter a valid LAN IPv4 address.',
                'Subnet Mask' => 'Enter a valid contiguous subnet mask.',
                _ => 'Enter a valid DHCP start and end IP range.',
              }),
              findsOneWidget,
            );
            expect(find.text('Save'), findsOneWidget);
            await tester.pump(const Duration(seconds: 6));
            await tester.pumpAndSettle();
          }
        }
        await edit('IP Address', '192.168.1.1');
        await edit('Subnet Mask', '255.255.255.0');
        await edit('Start IP Address', '192.168.1.100');
        await edit('End IP Address', '192.168.1.199');
        await save();
        expect(state.savedConfigs, hasLength(1));
        expect(state.savedConfigs.single.ipAddress, '192.168.1.1');
        expect(state.savedConfigs.single.dhcpStart, 100);
        expect(state.savedConfigs.single.dhcpLimit, 100);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
