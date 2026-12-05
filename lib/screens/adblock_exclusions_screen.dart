import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openwalla/main.dart';
import 'package:openwalla/models/client.dart';
import 'package:openwalla/services/adblock_exclusions_service.dart';
import 'package:openwalla/widgets/luci_app_bar.dart';
import 'package:openwalla/widgets/luci_toast.dart';

class AdblockExclusionsScreen extends ConsumerStatefulWidget {
  const AdblockExclusionsScreen({super.key});
  @override
  ConsumerState<AdblockExclusionsScreen> createState() =>
      _AdblockExclusionsScreenState();
}

class _AdblockExclusionsScreenState
    extends ConsumerState<AdblockExclusionsScreen> {
  final _form = GlobalKey<FormState>();
  final _ipv4 = TextEditingController();
  final _ipv6 = TextEditingController();
  final _search = TextEditingController();
  final _selected = <String>{};
  final _devices = <String, Client>{};
  bool _loading = true;
  bool _saving = false;
  bool _supported = false;
  bool _devicesFailed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _devicesFailed = false;
    });
    try {
      final state = ref.read(appStateProvider);
      final config = await state.fetchAdblockExclusions();
      List<Client> devices = [];
      var devicesFailed = false;
      if (config.supported) {
        try {
          devices = await state.loadDevicesPage();
        } catch (_) {
          devicesFailed = true;
        }
      }
      if (!mounted) return;
      setState(() {
        _supported = config.supported;
        _devicesFailed = devicesFailed;
        _ipv4.text = config.ipv4;
        _ipv6.text = config.ipv6;
        _selected.clear();
        if (config.enabled) _selected.addAll(config.macs);
        _devices.clear();
        for (final device in devices) {
          final mac = device.macAddress.toLowerCase();
          if (AdblockExclusionsService.validMac(mac)) _devices[mac] = device;
        }
        // Preserve offline/unknown devices already in the router policy.
        for (final mac in _selected) {
          _devices.putIfAbsent(
            mac,
            () => Client(
              ipAddress: '',
              macAddress: mac,
              hostname: mac,
              status: 'offline',
            ),
          );
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load exclusions. $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_selected.isNotEmpty &&
        _ipv4.text.trim().isEmpty &&
        _ipv6.text.trim().isEmpty) {
      context.showToastError('Enter at least one DNS resolver');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(appStateProvider)
          .saveAdblockExclusions(
            macs: _selected.toSet(),
            ipv4: _ipv4.text,
            ipv6: _ipv6.text,
          );
      if (!mounted) return;
      context.showToastSuccess('AdBlock exclusions saved');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        context.showToastError('Could not save exclusions', subtitle: '$e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _ipv4.dispose();
    _ipv6.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final search = _search.text.trim().toLowerCase();
    final devices =
        _devices.entries
            .where(
              (entry) =>
                  '${entry.value.displayName} ${entry.value.ipAddress} ${entry.key}'
                      .toLowerCase()
                      .contains(search),
            )
            .toList()
          ..sort(
            (a, b) => a.value.displayName.toLowerCase().compareTo(
              b.value.displayName.toLowerCase(),
            ),
          );
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: LuciAppBar(
          title: 'Exclude Devices',
          showBack: true,
          actions: [
            IconButton(
              tooltip: 'Save exclusions',
              onPressed: _loading || _saving || !_supported || _error != null
                  ? null
                  : _save,
              icon: const Icon(Icons.check_rounded),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        IconButton(
                          tooltip: 'Retry exclusions',
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                  ),
                )
              : !_supported
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'This AdBlock version does not support nftables device exclusions. Update AdBlock on the router.',
                    ),
                  ),
                )
              : Form(
                  key: _form,
                  child: Column(
                    children: [
                      if (_saving) const LinearProgressIndicator(minHeight: 2),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          itemCount: devices.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Unfiltered DNS',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    key: const ValueKey('exclusions-ipv4'),
                                    controller: _ipv4,
                                    enabled: !_saving,
                                    autocorrect: false,
                                    decoration: const InputDecoration(
                                      labelText: 'IPv4 DNS',
                                      prefixIcon: Icon(Icons.dns_outlined),
                                    ),
                                    validator: (value) =>
                                        AdblockExclusionsService.validDns(
                                          (value ?? '').trim(),
                                          InternetAddressType.IPv4,
                                        )
                                        ? null
                                        : 'Enter a valid IPv4 address',
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    key: const ValueKey('exclusions-ipv6'),
                                    controller: _ipv6,
                                    enabled: !_saving,
                                    autocorrect: false,
                                    decoration: const InputDecoration(
                                      labelText: 'IPv6 DNS',
                                      prefixIcon: Icon(Icons.dns_outlined),
                                    ),
                                    validator: (value) =>
                                        AdblockExclusionsService.validDns(
                                          (value ?? '').trim(),
                                          InternetAddressType.IPv6,
                                        )
                                        ? null
                                        : 'Enter a valid IPv6 address',
                                  ),
                                  const SizedBox(height: 20),
                                  TextField(
                                    controller: _search,
                                    enabled: !_saving,
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      hintText: 'Search devices',
                                      prefixIcon: Icon(Icons.search_rounded),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    '${_selected.length} excluded',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  if (_devicesFailed)
                                    Text(
                                      'Device list unavailable. Existing exclusions are preserved.',
                                      style: TextStyle(color: colors.error),
                                    ),
                                  if (devices.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 24,
                                      ),
                                      child: Text(
                                        search.isEmpty
                                            ? 'No devices available'
                                            : 'No matching devices',
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                ],
                              );
                            }
                            final entry = devices[index - 1];
                            return CheckboxListTile(
                              key: ValueKey('exclude-${entry.key}'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(entry.value.displayName),
                              subtitle: Text(
                                [
                                  if (entry.value.ipAddress.isNotEmpty)
                                    entry.value.ipAddress,
                                  entry.key,
                                ].join(' - '),
                              ),
                              value: _selected.contains(entry.key),
                              onChanged: _saving
                                  ? null
                                  : (value) => setState(() {
                                      if (value == true) {
                                        _selected.add(entry.key);
                                      } else {
                                        _selected.remove(entry.key);
                                      }
                                    }),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
