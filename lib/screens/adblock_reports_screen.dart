import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/adblock_report.dart';
import 'package:openwalla/widgets/luci_app_bar.dart';
import 'package:openwalla/utils/visible_screen_polling.dart';

class AdblockReportsScreen extends ConsumerStatefulWidget {
  const AdblockReportsScreen({super.key});

  @override
  ConsumerState<AdblockReportsScreen> createState() =>
      _AdblockReportsScreenState();
}

class _AdblockReportsScreenState extends ConsumerState<AdblockReportsScreen>
    with VisibleScreenPolling<AdblockReportsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _rows = <AdblockDnsRequest>[];
  AdblockReport? _report;
  String? _error;
  bool _loading = true;
  bool _switchingBackend = false;
  int _generation = 0;
  Timer? _refreshTimer;
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300 &&
          !_loading &&
          _error == null &&
          _report?.hasMore == true) {
        unawaited(_load(more: true));
      }
    });
  }

  @override
  void onPollingVisibilityChanged(bool visible) {
    _refreshTimer?.cancel();
    if (!visible) {
      _generation++;
      _searchTimer?.cancel();
      _loading = false;
      return;
    }
    if (_report == null ||
        (_rows.length <= 200 &&
            (!_scroll.hasClients || _scroll.offset < 100))) {
      unawaited(_load());
    }
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted &&
          !_loading &&
          _rows.length <= 200 &&
          (!_scroll.hasClients || _scroll.offset < 100) &&
          ModalRoute.of(context)?.isCurrent == true &&
          isPollingVisible) {
        unawaited(_load());
      }
    });
  }

  void _searchChanged() {
    _searchTimer?.cancel();
    _generation++;
    setState(() {
      _rows.clear();
      _report = null;
      _loading = true;
      _error = null;
    });
    _searchTimer = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _load({bool more = false}) async {
    if (!mounted || !isPollingVisible || _switchingBackend) return;
    final generation = ++_generation;
    final before = more ? _report?.nextId : null;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await ref
          .read(appStateProvider)
          .fetchAdblockReport(search: _search.text.trim(), beforeId: before);
      if (mounted && generation == _generation) {
        setState(() {
          if (!more) _rows.clear();
          _rows.addAll(report?.requests ?? []);
          _report = report;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _error =
              'Could not read reports. Check the connection or update AdBlock in Router Setup.',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _switchBackend(AdblockReportBackend backend) async {
    if (_switchingBackend || backend == _report?.backend) return;
    if (backend == AdblockReportBackend.dnsmasq) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use dnsmasq reporting?'),
          content: const Text(
            'This experimental backend records queries handled by dnsmasq. Native LuCI DNS capture will pause. Existing SQLite history is kept, and switching back to tcpdump restores native capture.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Switch'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    _generation++;
    setState(() {
      _switchingBackend = true;
      _loading = false;
      _error = null;
    });
    try {
      await ref.read(appStateProvider).setAdblockReportBackend(backend.name);
      if (!mounted) return;
      setState(() => _switchingBackend = false);
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _switchingBackend = false;
        _error =
            'Could not switch reporting backend. Check the router connection and update AdBlock in Router Setup.';
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    _refreshTimer?.cancel();
    _searchTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final report = _report;
    return Scaffold(
      appBar: LuciAppBar(
        title: 'AdBlock Reports',
        showBack: true,
        actions: [
          PopupMenuButton<AdblockReportBackend>(
            tooltip: 'Reporting backend',
            enabled:
                !_loading &&
                !_switchingBackend &&
                _report?.supportsBackendSelection == true,
            icon: const Icon(Icons.tune_rounded),
            onSelected: _switchBackend,
            itemBuilder: (_) => [
              for (final backend in AdblockReportBackend.values)
                CheckedPopupMenuItem(
                  value: backend,
                  checked: _report?.backend == backend,
                  child: Text(
                    backend == AdblockReportBackend.tcpdump
                        ? 'tcpdump (native)'
                        : 'dnsmasq (experimental)',
                  ),
                ),
            ],
          ),
          IconButton(
            tooltip: 'Refresh reports',
            onPressed: _loading || _switchingBackend ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _search,
                maxLength: 256,
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Search domains or devices',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _search.clear();
                            _searchChanged();
                          },
                        ),
                ),
                onChanged: (_) => _searchChanged(),
              ),
            ),
            SizedBox(
              height: 2,
              child: _loading || _switchingBackend
                  ? const LinearProgressIndicator(minHeight: 2)
                  : null,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            if (report != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${report.total} DNS queries',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      '${_rows.length} of ${report.matching} matches',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (report.supportsBackendSelection)
                      Text(
                        'Backend: ${report.backend.name}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (report.heartbeat == null ||
                        DateTime.now().difference(report.heartbeat!) >
                            report.collectionInterval * 2 +
                                const Duration(minutes: 1))
                      Text(
                        'Collection is not active',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loading ? () async {} : _load,
                child: _rows.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _loading
                                  ? 'Loading reports...'
                                  : _error != null && report == null
                                  ? 'Report unavailable'
                                  : _search.text.trim().isNotEmpty
                                  ? 'No matching queries'
                                  : 'No DNS queries recorded yet.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount:
                            _rows.length + (report?.hasMore == true ? 1 : 0),
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 16, endIndent: 16),
                        itemBuilder: (_, index) {
                          if (index == _rows.length) {
                            return TextButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () => _load(more: true),
                              icon: const Icon(Icons.expand_more_rounded),
                              label: Text(
                                _loading ? 'Loading...' : 'Load more',
                              ),
                            );
                          }
                          final row = _rows[index];
                          return ListTile(
                            leading: Icon(
                              row.isBlocked
                                  ? Icons.block_rounded
                                  : Icons.check_circle_outline_rounded,
                              color: row.isBlocked
                                  ? colors.error
                                  : Colors.green,
                            ),
                            title: Text(
                              row.domain,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                row.deviceLabel,
                                if (row.deviceName.isNotEmpty) row.client,
                                if (row.mac.isNotEmpty) row.mac,
                                '${row.timestamp.toLocal().toString().split('.').first} - ${row.type}',
                                row.isBlocked
                                    ? row.matchedRule.isEmpty
                                          ? 'Blocked - DNS response: NXDOMAIN'
                                          : 'Blocked - AdBlock rule: ${row.matchedRule}'
                                    : 'Allowed',
                              ].join('\n'),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
