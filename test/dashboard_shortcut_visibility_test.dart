import 'package:flutter_test/flutter_test.dart';
import 'package:openwalla/models/dashboard_preferences.dart';

void main() {
  test(
    'Network and Wi-Fi are restored in default and saved shortcut orders',
    () {
      expect(DashboardPreferences.defaultShortcutOrder, contains('network'));
      final restored = DashboardPreferences.fromJson({
        'shortcutOrder': ['network', 'wifi', 'routes', 'dns'],
      });
      expect(DashboardPreferences.defaultShortcutOrder.take(3), [
        'network',
        'wifi',
        'dns',
      ]);
      expect(restored.shortcutOrder.take(4), [
        'network',
        'wifi',
        'routes',
        'dns',
      ]);
    },
  );
  test(
    'default order prioritizes requested shortcuts before remaining items',
    () {
      expect(DashboardPreferences().shortcutOrder, [
        'network',
        'wifi',
        'dns',
        'routes',
        'smart_queue',
        'adblock',
        'vpn',
        'quarantine',
        'parental',
        'geo_blocking',
        'services',
        'scheduler',
        'ddns',
        'tor',
        'tailscale',
        'multi_wan',
      ]);
      expect(
        DashboardPreferences.fromJson({}).shortcutOrder,
        DashboardPreferences.defaultShortcutOrder,
      );
    },
  );
  const oldDefault = [
    'network',
    'dns',
    'wifi',
    'routes',
    'smart_queue',
    'adblock',
    'services',
    'vpn',
    'parental',
    'scheduler',
    'ddns',
    'tor',
    'tailscale',
    'multi_wan',
    'quarantine',
    'geo_blocking',
  ];
  for (final previous in [
    oldDefault,
    oldDefault.where((id) => id != 'network' && id != 'wifi').toList(),
  ]) {
    test(
      'saved default with ${previous.length} shortcuts migrates to the new order',
      () {
        final restored = DashboardPreferences.fromJson({
          'shortcutOrder': previous,
        });
        expect(
          restored.shortcutOrder,
          DashboardPreferences.defaultShortcutOrder,
        );
      },
    );
  }
  test('custom ordering is preserved and missing shortcuts are added once', () {
    final restored = DashboardPreferences.fromJson({
      'shortcutOrder': ['vpn', 'dns', 'vpn', 'unknown'],
    });
    expect(restored.shortcutOrder.take(2), ['vpn', 'dns']);
    expect(restored.shortcutOrder.where((id) => id == 'network').length, 1);
    expect(restored.shortcutOrder.where((id) => id == 'wifi').length, 1);
    expect(restored.shortcutOrder, isNot(contains('unknown')));
  });
  test('Network panel visibility persists independently of Wi-Fi', () {
    expect(DashboardPreferences.fromJson({}).showNetworkPanel, isTrue);
    final hidden = DashboardPreferences().copyWith(
      showNetworkPanel: false,
      showWifiShortcut: false,
    );
    final restored = DashboardPreferences.fromJson(hidden.toJson());
    expect(restored.showNetworkPanel, isFalse);
    expect(restored.showWifiShortcut, isFalse);
    expect(restored.copyWith(showNetworkPanel: true).showWifiShortcut, isFalse);
    expect(restored.copyWith(showWifiShortcut: true).showNetworkPanel, isFalse);
    expect(
      DashboardPreferences.fromJson({
        'showWifiShortcut': false,
      }).showWifiShortcut,
      isFalse,
    );
  });
  for (final count in [3, 6, 9]) {
    test('$count shortcut icons persist through copy and JSON', () {
      final updated = DashboardPreferences().copyWith(
        shortcutPanelVisibleCount: count,
      );
      expect(
        DashboardPreferences.fromJson(
          updated.toJson(),
        ).shortcutPanelVisibleCount,
        count,
      );
      expect(
        DashboardPreferences.fromJson({
          'shortcutPanelVisibleCount': '$count',
        }).shortcutPanelVisibleCount,
        count,
      );
      expect(
        updated.copyWith(showWifiShortcut: false).shortcutPanelVisibleCount,
        count,
      );
    });
  }

  test('missing or unsupported shortcut counts keep six-icon default', () {
    for (final value in [null, 0, 4, 12, 'invalid']) {
      expect(
        DashboardPreferences.fromJson({
          'shortcutPanelVisibleCount': value,
        }).shortcutPanelVisibleCount,
        6,
      );
    }
    expect(DashboardPreferences.fromJson({}).shortcutPanelVisibleCount, 6);
  });

  test('Tunnel is hidden by default and in older saved preferences', () {
    expect(DashboardPreferences().showTunnelPage, isFalse);
    expect(DashboardPreferences.fromJson({}).showTunnelPage, isFalse);
    expect(
      DashboardPreferences.fromJson({'showFlowsCard': true}).showTunnelPage,
      isFalse,
    );
  });

  test('Tunnel visibility persists without changing flow visibility', () {
    final original = DashboardPreferences(showFlowsCard: true);
    final shown = original.copyWith(showTunnelPage: true);
    final restored = DashboardPreferences.fromJson(shown.toJson());
    expect(restored.showTunnelPage, isTrue);
    expect(restored.showFlowsCard, isTrue);
    expect(restored.copyWith(showStatisticsTab: true).showTunnelPage, isTrue);
    expect(restored.copyWith(showTunnelPage: false).showTunnelPage, isFalse);
    expect(original.showTunnelPage, isFalse);
  });

  test('shortcut visibility helper hides install-dependent shortcuts', () {
    var preferences = DashboardPreferences();
    const shortcutIds = [
      'smart_queue',
      'adblock',
      'vpn',
      'parental',
      'scheduler',
      'ddns',
      'tor',
      'tailscale',
      'multi_wan',
      'quarantine',
      'geo_blocking',
    ];

    for (final shortcutId in shortcutIds) {
      preferences = preferences.copyWithShortcutVisibility(
        shortcutId,
        visible: false,
      );
    }

    expect(preferences.showSmartQueueShortcut, isFalse);
    expect(preferences.showAdblockShortcut, isFalse);
    expect(preferences.showVpnShortcut, isFalse);
    expect(preferences.showParentalShortcut, isFalse);
    expect(preferences.showSchedulerShortcut, isFalse);
    expect(preferences.showDdnsShortcut, isFalse);
    expect(preferences.showTorShortcut, isFalse);
    expect(preferences.showTailscaleShortcut, isFalse);
    expect(preferences.showMultiWanShortcut, isFalse);
    expect(preferences.showQuarantineShortcut, isFalse);
    expect(preferences.showGeoBlockingShortcut, isFalse);
  });

  test('statistics section expansion preferences persist', () {
    final defaults = DashboardPreferences.fromJson({});
    expect(defaults.statisticsTopDevicesExpanded, isTrue);
    expect(defaults.statisticsActivityAnalysisExpanded, isTrue);

    final collapsed = defaults.copyWith(
      statisticsTopDevicesExpanded: false,
      statisticsActivityAnalysisExpanded: false,
    );
    final restored = DashboardPreferences.fromJson(collapsed.toJson());

    expect(restored.statisticsTopDevicesExpanded, isFalse);
    expect(restored.statisticsActivityAnalysisExpanded, isFalse);
  });
}
