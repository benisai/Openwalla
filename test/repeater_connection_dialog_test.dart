import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/services/repeater_reconnect_service.dart';
import 'package:openwalla/widgets/repeater_connection_dialog.dart';

Future<void> openDialog(
  WidgetTester tester,
  Future<void> Function(VoidCallback) connect, {
  ValueChanged<bool?>? onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => RepeaterConnectionDialog(
                  ssid: 'Hotel Wi-Fi',
                  connect: connect,
                ),
              );
              onResult?.call(result);
            },
            child: const Text('Join'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Join'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('waits 30 seconds after settings, then offers dashboard', (
    tester,
  ) async {
    final pending = Completer<void>();
    late VoidCallback startWaiting;
    bool? result;
    var calls = 0;
    await openDialog(tester, (waiting) {
      calls++;
      startWaiting = waiting;
      return pending.future;
    }, onResult: (value) => result = value);
    await tester.pump(const Duration(seconds: 40));
    expect(find.text('Connection not confirmed'), findsNothing);
    startWaiting();
    await tester.pump();
    expect(find.text('30 seconds remaining'), findsOneWidget);
    await tester.pump(const Duration(seconds: 29));
      expect(find.text('1 second remaining'), findsOneWidget);
    expect(find.text('Back to dashboard'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connection not confirmed'), findsOneWidget);
    expect(calls, 1);
    pending.complete();
    await tester.pump();
    expect(find.text('Repeater connected'), findsNothing);
    await tester.tap(find.text('Back to dashboard'));
    await tester.pumpAndSettle();
    expect(result, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('temporary disconnect waits instead of claiming failure', (
    tester,
  ) async {
    await openDialog(tester, (_) async {
      throw const RepeaterReconnectException('Router unreachable');
    });
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('Connection not confirmed'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connection not confirmed'), findsOneWidget);
    await tester.tap(find.text('Back to dashboard'));
    await tester.pumpAndSettle();
  });

  testWidgets('verified success can finish early', (tester) async {
    final pending = Completer<void>();
    await openDialog(tester, (waiting) {
      waiting();
      return pending.future;
    });
    pending.complete();
    await tester.pump();
    expect(find.text('Repeater connected'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('Connection not confirmed'), findsNothing);
    await tester.tap(find.text('Back to dashboard'));
    await tester.pumpAndSettle();
  });

  testWidgets('definite configuration failure returns to settings', (
    tester,
  ) async {
    bool? result;
    await openDialog(tester, (_) async {
      throw StateError('Permission denied');
    }, onResult: (value) => result = value);
    expect(find.text('Permission denied'), findsOneWidget);
    expect(find.text('Connection not confirmed'), findsNothing);
    await tester.tap(find.text('Back to Wi-Fi settings'));
    await tester.pumpAndSettle();
    expect(result, false);
  });

  testWidgets('late failure after disposal is harmless', (tester) async {
    final pending = Completer<void>();
    await openDialog(tester, (waiting) {
      waiting();
      return pending.future;
    });
    await tester.pump(const Duration(seconds: 30));
    await tester.tap(find.text('Back to dashboard'));
    await tester.pumpAndSettle();
    pending.completeError(StateError('Late response'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 800.0]) {
    testWidgets('dialog fits width $width with larger text', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDialog(tester, (_) async {
        throw const RepeaterReconnectException('Disconnected');
      });
      await tester.pump(const Duration(seconds: 30));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Back to dashboard'));
      await tester.pumpAndSettle();
    });
  }
}
