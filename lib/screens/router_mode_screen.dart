import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/router_mode.dart';
import 'package:openwalla/services/router_mode_service.dart';
import 'package:openwalla/widgets/luci_app_bar.dart';

class RouterModeScreen extends ConsumerStatefulWidget {
  const RouterModeScreen({super.key});
  @override
  ConsumerState<RouterModeScreen> createState() => _RouterModeScreenState();
}

class _RouterModeScreenState extends ConsumerState<RouterModeScreen>
    with WidgetsBindingObserver {
  final _ip = TextEditingController();
  final _mask = TextEditingController(text: '255.255.255.0');
  final _gateway = TextEditingController();
  final _scroll = ScrollController();
  RouterModeService? _service;
  RouterModeStatus? _status;
  RouterModeTransaction? _transaction;
  RouterOperatingMode _selected = RouterOperatingMode.accessPoint;
  DateTime? _deadline;
  Timer? _timer;
  String? _error;
  String? _notice;
  bool _loading = true;
  bool _saving = false;
  bool _probeBusy = false;
  bool _ready = false;
  bool _acknowledged = false;
  int _ticks = 0;
  int get _remaining => _deadline == null
      ? 0
      : _deadline!.difference(DateTime.now()).inSeconds.clamp(0, 180);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final service = ref.read(appStateProvider).createRouterModeService();
      final status = await service.load();
      if (!mounted) return;
      setState(() {
        _service = service;
        _status = status;
        _loading = false;
        _error = null;
        _acknowledged = false;
        _selected = status.mode == RouterOperatingMode.accessPoint
            ? RouterOperatingMode.router
            : RouterOperatingMode.accessPoint;
        if (status.transactionId.isNotEmpty && status.target != null) {
          _transaction = RouterModeTransaction(
            id: status.transactionId,
            target: status.target!,
            targetIp: status.targetIp,
            previousIp: status.previousIp,
          );
          _deadline = DateTime.now().add(Duration(seconds: status.remaining));
        }
      });
      if (_transaction != null) _startTimer();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _message(error);
        });
      }
    }
  }

  String _message(Object error) => error
      .toString()
      .replaceFirst('Bad state: ', '')
      .replaceFirst('Invalid argument(s): ', '');

  void _revealError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _transaction == null && _scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _transaction == null) return;
      if (_deadline != null &&
          DateTime.now().isAfter(_deadline!.add(const Duration(seconds: 60)))) {
        _timer?.cancel();
        setState(() {
          _ready = false;
          _error =
              'Automatic recovery could not be verified. Reconnect to the previous network and check the connection again.';
        });
        return;
      }
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.detached ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      setState(() => _ticks++);
      if (_ticks % 5 == 0 && !_saving) unawaited(_probe());
    });
    unawaited(_probe());
  }

  Future<void> _apply() async {
    final status = _status;
    if (status == null || _saving || !_acknowledged) return;
    if (_selected == RouterOperatingMode.accessPoint &&
        !RouterModeService.validApAddress(
          _ip.text.trim(),
          _mask.text.trim(),
          _gateway.text.trim(),
        )) {
      setState(
        () => _error =
            'Enter a valid AP address, subnet mask, and different gateway in the same subnet.',
      );
      _revealError();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final transaction = await _service!.prepare(
        status,
        _selected,
        ip: _ip.text.trim(),
        mask: _mask.text.trim(),
        gateway: _gateway.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _transaction = transaction;
        _deadline = DateTime.now().add(const Duration(seconds: 180));
        _ready = false;
      });
      _startTimer();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _message(error));
        _revealError();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _finish(
    String address,
    RouterOperatingMode mode,
    String notice,
  ) async {
    _timer?.cancel();
    _transaction = null;
    _ready = false;
    setState(() {
      _saving = true;
      _status = null;
      _loading = true;
      _notice = notice;
    });
    try {
      await ref
          .read(appStateProvider)
          .finishRouterModeChange(_service!, address, mode);
      if (mounted) await _load();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$notice Reconnect at $address. ${_message(error)}';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _probe({bool reviewCertificate = false}) async {
    final transaction = _transaction;
    if (transaction == null || _probeBusy || _saving) return;
    _probeBusy = true;
    try {
      final addresses = _remaining > 0
          ? [transaction.targetIp, transaction.previousIp]
          : [transaction.previousIp, transaction.targetIp];
      for (final ip in addresses.toSet()) {
        try {
          final status = await _service!.probe(
            ip,
            context: reviewCertificate ? context : null,
          );
          if (!mounted || _transaction != transaction) return;
          if (status.lastId == transaction.id &&
              status.lastResult == 'rolled_back') {
            await _finish(
              _service!.addressFor(ip),
              status.mode,
              'Previous mode restored.',
            );
            return;
          }
          if (status.lastId == transaction.id &&
              status.lastResult == 'confirmed' &&
              status.mode == transaction.target) {
            await _finish(
              _service!.addressFor(ip),
              status.mode,
              '${status.mode.label} mode confirmed.',
            );
            return;
          }
          if (status.transactionId == transaction.id) {
            setState(() {
              final reportedDeadline = DateTime.now().add(
                Duration(seconds: status.remaining),
              );
              // Repeated expired replies must not extend the recovery window.
              if (_deadline == null || reportedDeadline.isBefore(_deadline!)) {
                _deadline = reportedDeadline;
              }
              _ready =
                  ip == transaction.targetIp &&
                  status.ready &&
                  status.remaining > 0;
            });
            return;
          }
        } catch (_) {
          // A radio/subnet transition is expected to interrupt individual probes.
        }
      }
      if (mounted && _transaction == transaction) {
        setState(() => _ready = false);
      }
    } finally {
      _probeBusy = false;
    }
  }

  Future<void> _confirm() async {
    final transaction = _transaction;
    if (transaction == null || !_ready || _saving || _remaining == 0) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final address = await _service!.confirm(transaction);
      if (mounted) {
        await _finish(
          address,
          transaction.target,
          '${transaction.target.label} mode confirmed.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _revert() async {
    if (_transaction == null || _saving) return;
    setState(() {
      _saving = true;
      _ready = false;
      _error = null;
    });
    try {
      await _service!.revert(_transaction!);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not reach the router. Automatic rollback remains armed; reconnect to its previous Wi-Fi/subnet.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _ip.dispose();
    _mask.dispose();
    _gateway.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _addressField(String label, TextEditingController controller) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
          controller: controller,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final transaction = _transaction;
    final colors = Theme.of(context).colorScheme;
    final recoveryCheckEnded =
        _deadline != null &&
        DateTime.now().isAfter(_deadline!.add(const Duration(seconds: 60)));
    final canApply =
        status != null &&
        _acknowledged &&
        !_saving &&
        (_selected == RouterOperatingMode.router
            ? status.canRestoreRouter
            : status.apSupported);
    return PopScope(
      canPop: !_saving && (transaction == null || recoveryCheckEnded),
      child: Scaffold(
        appBar: const LuciAppBar(title: 'Router Mode', showBack: true),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  if (_notice != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(_notice!),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  if (status == null)
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  if (transaction != null) ...[
                    const Icon(Icons.swap_horiz_rounded, size: 48),
                    Text(
                      '${transaction.target.label} mode',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _remaining > 0
                          ? '$_remaining seconds to confirm'
                          : 'Waiting for automatic rollback',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Management address: ${transaction.targetIp}\nPrevious address: ${transaction.previousIp}',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _ready
                          ? 'The same router is reachable and the new network configuration is active. Check your connection before keeping these settings.'
                          : 'Reconnect to the router Wi-Fi or renew your device address. The router will restore the previous mode unless you confirm.',
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _ready && !_saving && _remaining > 0
                          ? _confirm
                          : null,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Keep Settings'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _revert,
                      icon: const Icon(Icons.undo_rounded),
                      label: const Text('Revert Now'),
                    ),
                    const SizedBox(height: 12),
                    IconButton(
                      onPressed: _probeBusy || _saving
                          ? null
                          : () => _probe(reviewCertificate: true),
                      tooltip: 'Check connection',
                      icon: const Icon(Icons.refresh),
                    ),
                  ] else if (status != null) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        status.mode == RouterOperatingMode.router
                            ? Icons.router_outlined
                            : Icons.wifi_rounded,
                      ),
                      title: Text('Current: ${status.mode.label}'),
                      subtitle: Text(status.currentIp),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<RouterOperatingMode>(
                      showSelectedIcon: false,
                      segments: [
                        for (final mode in RouterOperatingMode.values)
                          ButtonSegment(value: mode, label: Text(mode.label)),
                      ],
                      selected: {_selected},
                      onSelectionChanged: _saving
                          ? null
                          : (value) => setState(() {
                              _selected = value.single;
                              _acknowledged = false;
                              _error = null;
                            }),
                    ),
                    const SizedBox(height: 24),
                    if (_selected == RouterOperatingMode.accessPoint) ...[
                      if (!status.apSupported)
                        Text(
                          status.reason,
                          style: TextStyle(color: colors.error),
                        ),
                      if (status.apSupported) ...[
                        _addressField('AP Management IP', _ip),
                        _addressField('Subnet Mask', _mask),
                        _addressField('Upstream Gateway', _gateway),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _acknowledged,
                          onChanged: _saving
                              ? null
                              : (value) => setState(
                                  () => _acknowledged = value ?? false,
                                ),
                          title: const Text(
                            'WAN connects to my main router LAN, and this management IP is reserved upstream.',
                          ),
                        ),
                        const Text(
                          'Wi-Fi names and passwords stay unchanged. This router stops serving DHCP and routing client traffic. Unsupported routed features must be disabled first.',
                        ),
                      ],
                    ] else ...[
                      Text(
                        status.canRestoreRouter
                            ? 'Restore the saved Router network and DHCP configuration at ${status.routerIp}. Wi-Fi settings stay unchanged.'
                            : 'There is no saved Router configuration to restore.',
                      ),
                      if (status.canRestoreRouter)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _acknowledged,
                          onChanged: _saving
                              ? null
                              : (value) => setState(
                                  () => _acknowledged = value ?? false,
                                ),
                          title: const Text(
                            'Restore my previous Router settings.',
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                    const Text(
                      'Confirm within 180 seconds after reconnecting. Otherwise the router restores the previous mode automatically, even if this app closes.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: canApply ? _apply : null,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.swap_horiz_rounded),
                      label: Text(
                        _selected == RouterOperatingMode.router
                            ? 'Switch Back to Router'
                            : 'Switch to Access Point',
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
