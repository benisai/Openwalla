import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:openwalla/main.dart';
import 'package:openwalla/models/adblock_report.dart';
import 'package:openwalla/widgets/adblock_activity.dart';
import 'package:openwalla/screens/adblock_reports_screen.dart';
import 'package:openwalla/screens/adblock_exclusions_screen.dart';
import 'package:openwalla/state/app_state.dart';
import 'package:openwalla/widgets/luci_app_bar.dart';
import 'package:openwalla/widgets/luci_toast.dart';
import 'package:openwalla/widgets/openwrt_feature_gate.dart';

const List<_AdblockFeedOption> _adblockFeedOptions = [
  _AdblockFeedOption('adguard', 'AdGuard', 'L, general'),
  _AdblockFeedOption('adguard_tracking', 'AdGuard Tracking', 'L, tracking'),
  _AdblockFeedOption('certpl', 'CERT Polska', 'L, phishing'),
  _AdblockFeedOption('1hosts', '1Hosts', 'VAR, compilation'),
  _AdblockFeedOption('android_tracking', 'Android Tracking', 'S, tracking'),
  _AdblockFeedOption('andryou', 'Andryou', 'L, compilation'),
  _AdblockFeedOption('anti_ad', 'Anti-AD', 'L, compilation'),
  _AdblockFeedOption('anudeep', 'Anudeep', 'M, compilation'),
  _AdblockFeedOption('bitcoin', 'Bitcoin', 'S, mining'),
  _AdblockFeedOption('cpbl', 'CPBL', 'XL, compilation'),
  _AdblockFeedOption('disconnect', 'Disconnect', 'S, general'),
  _AdblockFeedOption('doh_blocklist', 'DoH Blocklist', 'S, doh server'),
  _AdblockFeedOption('firetv_tracking', 'Fire TV Tracking', 'S, tracking'),
  _AdblockFeedOption('hagezi', 'Hagezi', 'VAR, compilation'),
  _AdblockFeedOption('hblock', 'HBlock', 'XL, compilation'),
  _AdblockFeedOption('oisd_small', 'OISD Small', 'L, general'),
  _AdblockFeedOption('phishing_army', 'Phishing Army', 'S, phishing'),
  _AdblockFeedOption('smarttv_tracking', 'Smart TV Tracking', 'S, tracking'),
  _AdblockFeedOption('stevenblack', 'StevenBlack', 'VAR, compilation'),
  _AdblockFeedOption('winspy', 'WinSpy', 'S, telemetry'),
  _AdblockFeedOption('yoyo', 'Yoyo', 'S, general'),
];

class _AdblockFeedOption {
  final String id;
  final String label;
  final String detail;

  const _AdblockFeedOption(this.id, this.label, this.detail);
}

class AdblockScreen extends ConsumerStatefulWidget {
  const AdblockScreen({super.key});

  @override
  ConsumerState<AdblockScreen> createState() => _AdblockScreenState();
}

class _AdblockScreenState extends ConsumerState<AdblockScreen> {
  OpenwrtAdblockSettings? _settings;
  OpenwrtAdblockSettings? _savedSettings;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasStartedLoad = false;
  String? _error;
  String? _feedSaveStatus;
  Timer? _feedSaveTimer;
  AdblockReport? _activity;
  bool _activityLoading = false;
  bool _activityError = false;
  int _activityGeneration = 0;

  Future<void> _viewReports() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AdblockReportsScreen()),
    );
    if (mounted) unawaited(_loadActivity());
  }

  Future<void> _loadActivity() async {
    final generation = ++_activityGeneration;
    if (_settings?.enabled != true || _settings?.reportEnabled != true) return;
    setState(() {
      _activityLoading = true;
      _activityError = false;
    });
    try {
      final report = await ref
          .read(appStateProvider)
          .fetchAdblockReport(limit: 1);
      if (!mounted || generation != _activityGeneration) return;
      setState(() {
        _activity = report;
        _activityError = report == null;
      });
    } catch (_) {
      if (mounted && generation == _activityGeneration) {
        setState(() => _activityError = true);
      }
    } finally {
      if (mounted && generation == _activityGeneration) {
        setState(() => _activityLoading = false);
      }
    }
  }

  Future<void> _load() async {
    if (_isSaving || _feedSaveTimer?.isActive == true) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final settings = await ref
          .read(appStateProvider)
          .fetchAdblockSettings(context: context);
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _savedSettings = settings;
        _feedSaveStatus = null;
        _isLoading = false;
      });
      unawaited(_loadActivity());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load AdBlock settings.';
        _isLoading = false;
      });
    }
  }

  void _updateFeeds(OpenwrtAdblockSettings settings) {
    _feedSaveTimer?.cancel();
    setState(() {
      _settings = settings;
      _feedSaveStatus = 'Saving...';
    });
    _feedSaveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_save(settings));
    });
  }

  Future<void> _save(
    OpenwrtAdblockSettings settings, {
    bool reports = false,
  }) async {
    if (_isSaving) return;
    _feedSaveTimer?.cancel();
    final savingFeeds = _feedSaveStatus == 'Saving...';
    setState(() {
      _settings = settings;
      _isSaving = true;
    });
    try {
      final state = ref.read(appStateProvider);
      if (reports) {
        await state.setAdblockReportsEnabled(settings);
      } else {
        await state.saveAdblockSettings(settings);
      }
      if (!mounted) return;
      setState(() {
        _savedSettings = settings;
        _isSaving = false;
        if (savingFeeds) _feedSaveStatus = 'Saved';
      });
      if (!savingFeeds) context.showToastSuccess('AdBlock settings saved');
      if (!savingFeeds) unawaited(_loadActivity());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _settings = _savedSettings;
        _isSaving = false;
        if (savingFeeds) _feedSaveStatus = 'Save failed';
      });
      context.showToastError('Could not save AdBlock settings', subtitle: '$e');
    }
  }

  @override
  void dispose() {
    _activityGeneration++;
    _feedSaveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const LuciAppBar(title: 'AdBlock', showBack: true),
    body: SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            OpenwrtFeatureGate(
              feature: OpenwrtFeature.adblock,
              title: 'AdBlock is not installed',
              message: 'Install the OpenWrt adblock package to manage AdBlock.',
              installLabel: 'Install AdBlock',
              builder: (_) => _buildInstalledContent(),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildInstalledContent() {
    if (!_hasStartedLoad) {
      _hasStartedLoad = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Column(
        children: [
          Text(_error!),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      );
    }
    final settings = _settings;
    if (settings == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 2,
          child: _isSaving ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        _controlSurface(
          SwitchListTile.adaptive(
            key: const ValueKey('adblock-enabled'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            secondary: _statusIcon(Icons.shield_outlined),
            title: const Text('Block Ads'),
            subtitle: _statusText(settings.enabled),
            value: settings.enabled,
            onChanged: _isSaving
                ? null
                : (value) => _save(settings.copyWith(enabled: value)),
          ),
        ),
        if (settings.enabled) ...[
          if (settings.reportEnabled) ...[
            const SizedBox(height: 12),
            _controlSurface(
              _activity != null
                  ? AdblockActivity(
                      report: _activity!,
                      onViewReports: _isSaving ? null : _viewReports,
                    )
                  : Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _activityError
                                  ? 'DNS statistics unavailable'
                                  : 'Loading DNS activity...',
                            ),
                          ),
                          if (_activityLoading)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            IconButton(
                              tooltip: 'Retry statistics',
                              onPressed: _loadActivity,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                        ],
                      ),
                    ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            _controlSurface(
              ListTile(
                title: const Text('DNS Activity'),
                subtitle: const Text('Collection disabled'),
                trailing: IconButton(
                  tooltip: 'Enable statistics',
                  icon: const Icon(Icons.play_arrow_rounded),
                  onPressed: _isSaving
                      ? null
                      : () => _save(
                          settings.copyWith(reportEnabled: true),
                          reports: true,
                        ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _controlSurface(
            ExpansionTile(
              key: const PageStorageKey('adblock-feeds'),
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: _statusIcon(Icons.playlist_add_check_rounded),
              title: const Text('Feeds'),
              subtitle: Text(
                [
                  '${settings.selectedFeeds.length} selected',
                  if (_feedSaveStatus != null) _feedSaveStatus!,
                ].join(' - '),
              ),
              childrenPadding: const EdgeInsets.only(bottom: 12),
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                for (final feed in _adblockFeedOptions)
                  CheckboxListTile(
                    key: ValueKey('feed-${feed.id}'),
                    selected: settings.selectedFeeds.contains(feed.id),
                    selectedTileColor: colors.primary.withValues(alpha: 0.08),
                    title: Text(
                      feed.label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(feed.detail),
                    value: settings.selectedFeeds.contains(feed.id),
                    onChanged: _isSaving
                        ? null
                        : (selected) {
                            final next = [...settings.selectedFeeds];
                            if (selected == true) {
                              next.add(feed.id);
                            } else {
                              next.remove(feed.id);
                            }
                            _updateFeeds(
                              settings.copyWith(selectedFeeds: next),
                            );
                          },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _controlSurface(
            SwitchListTile.adaptive(
              key: const ValueKey('adblock-safesearch'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              secondary: _statusIcon(Icons.search_rounded),
              title: const Text('Safe Search'),
              subtitle: _statusText(settings.safeSearch),
              value: settings.safeSearch,
              onChanged: _isSaving
                  ? null
                  : (value) => _save(settings.copyWith(safeSearch: value)),
            ),
          ),
          const SizedBox(height: 12),
          _controlSurface(
            ListTile(
              key: const ValueKey('adblock-exclusions'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: _statusIcon(Icons.devices_outlined),
              title: const Text('Exclude Devices'),
              subtitle: const Text('Unfiltered DNS'),
              onTap: _isSaving
                  ? null
                  : () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AdblockExclusionsScreen(),
                        ),
                      );
                    },
              trailing: const Icon(Icons.chevron_right_rounded),
            ),
          ),
        ],
      ],
    );
  }

  Widget _controlSurface(Widget child) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.42)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTileTheme(
        data: ListTileTheme.of(context).copyWith(
          titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w900,
          ),
          subtitleTextStyle: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        child: child,
      ),
    );
  }

  Widget _statusIcon(IconData icon) =>
      Icon(icon, color: Theme.of(context).colorScheme.primary, size: 22);

  Widget _statusText(bool enabled) => Text(
    enabled ? 'Enabled' : 'Disabled',
    style: TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
    ),
  );
}
