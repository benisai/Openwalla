import 'dart:async';

import 'package:flutter/material.dart';
import 'package:openwalla/services/repeater_reconnect_service.dart';

enum _ConnectionPhase { preparing, waiting, connected, uncertain, failed }

class RepeaterConnectionDialog extends StatefulWidget {
  const RepeaterConnectionDialog({
    super.key,
    required this.ssid,
    required this.connect,
    this.waitDuration = const Duration(seconds: 30),
  });

  final String ssid;
  final Future<void> Function(VoidCallback onWaiting) connect;
  final Duration waitDuration;

  @override
  State<RepeaterConnectionDialog> createState() =>
      _RepeaterConnectionDialogState();
}

class _RepeaterConnectionDialogState extends State<RepeaterConnectionDialog> {
  _ConnectionPhase _phase = _ConnectionPhase.preparing;
  Timer? _deadline;
  Timer? _countdown;
  late int _remaining = widget.waitDuration.inSeconds;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  void _startWaiting() {
    if (!mounted || _phase != _ConnectionPhase.preparing) return;
    setState(() => _phase = _ConnectionPhase.waiting);
    _deadline = Timer(widget.waitDuration, () {
      if (!mounted || _phase != _ConnectionPhase.waiting) return;
      _countdown?.cancel();
      setState(() => _phase = _ConnectionPhase.uncertain);
    });
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(
        () => _remaining = (widget.waitDuration.inSeconds - timer.tick).clamp(
          0,
          widget.waitDuration.inSeconds,
        ),
      );
    });
  }

  Future<void> _connect() async {
    try {
      await widget.connect(_startWaiting);
      if (!mounted || _phase == _ConnectionPhase.uncertain) return;
      _stopTimers();
      setState(() => _phase = _ConnectionPhase.connected);
    } catch (error) {
      if (!mounted || _phase == _ConnectionPhase.uncertain) return;
      if (error is RepeaterReconnectException ||
          isRepeaterTransportDisconnect(error)) {
        // A lost connection during radio reload is not proof setup failed.
        _startWaiting();
        return;
      }
      _stopTimers();
      setState(() {
        _phase = _ConnectionPhase.failed;
        _error = error.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  void _stopTimers() {
    _deadline?.cancel();
    _countdown?.cancel();
  }

  @override
  void dispose() {
    _stopTimers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final waiting =
        _phase == _ConnectionPhase.preparing ||
        _phase == _ConnectionPhase.waiting;
    final connected = _phase == _ConnectionPhase.connected;
    final failed = _phase == _ConnectionPhase.failed;
    final title = waiting
        ? 'Connecting repeater'
        : connected
        ? 'Repeater connected'
        : failed
        ? 'Could not configure repeater'
        : 'Connection not confirmed';
    final message = _phase == _ConnectionPhase.preparing
        ? 'Sending Wi-Fi settings for "${widget.ssid}".'
        : waiting
        ? 'Waiting for "${widget.ssid}". Your connection to the router may briefly drop.'
        : connected
        ? 'The router connected to "${widget.ssid}" and received an IP address.'
        : failed
        ? (_error ?? 'Check the Wi-Fi settings and try again.')
        : 'The router may have connected to "${widget.ssid}", but the app could not confirm it. Reconnect your phone or tablet to the router Wi-Fi, then check the dashboard. You do not need to submit the settings again yet.';
    return PopScope(
      canPop: !waiting,
      child: AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (waiting)
                const SizedBox(
                  width: 40,
                  height: 40,
                  child: CircularProgressIndicator(),
                )
              else
                Icon(
                  connected
                      ? Icons.check_circle_outline_rounded
                      : Icons.warning_amber_rounded,
                  size: 44,
                  color: connected ? colors.primary : colors.error,
                ),
              const SizedBox(height: 16),
              if (_phase == _ConnectionPhase.waiting) ...[
                Text(
                  '$_remaining ${_remaining == 1 ? 'second' : 'seconds'} remaining',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
              ],
              Text(message),
            ],
          ),
        ),
        actions: waiting
            ? null
            : [
                TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(!failed),
                  icon: Icon(
                    failed
                        ? Icons.arrow_back_rounded
                        : Icons.dashboard_outlined,
                  ),
                  label: Text(
                    failed ? 'Back to Wi-Fi settings' : 'Back to dashboard',
                  ),
                ),
              ],
      ),
    );
  }
}
