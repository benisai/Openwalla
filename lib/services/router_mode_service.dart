import 'package:flutter/material.dart' show BuildContext;
import 'package:openwalla/models/router.dart';
import 'package:openwalla/models/router_mode.dart';
import 'package:openwalla/services/interfaces/api_service_interface.dart';
import 'package:openwalla/services/repeater_reconnect_service.dart';
import 'package:openwalla/services/router_access_guard.dart';
import 'package:openwalla/utils/router_identity.dart';

class RouterModeService {
  RouterModeService({
    required this.api,
    required this.router,
    required this.token,
  });
  final IApiService api;
  final Router router;
  final String token;
  String? _identity;
  String? _verifiedAddress;
  String? _verifiedToken;

  static int? ipv4(String value) {
    final parts = value.split('.');
    if (parts.length != 4 ||
        parts.any((part) => !RegExp(r'^[0-9]{1,3}$').hasMatch(part))) {
      return null;
    }
    var result = 0;
    for (final part in parts) {
      final octet = int.parse(part);
      if (octet > 255) return null;
      result = result * 256 + octet;
    }
    return result;
  }

  static bool validApAddress(String ip, String netmask, String gateway) {
    final address = ipv4(ip), mask = ipv4(netmask), route = ipv4(gateway);
    if (address == null || mask == null || route == null) return false;
    final inverted = (~mask) & 0xffffffff;
    if (mask == 0 || inverted < 3 || (inverted & (inverted + 1)) != 0) {
      return false;
    }
    final network = address & mask, broadcast = network | inverted;
    bool unicast(int value) =>
        (value >> 24) > 0 && (value >> 24) < 224 && (value >> 24) != 127;
    return unicast(address) &&
        unicast(route) &&
        address > network &&
        address < broadcast &&
        route > network &&
        route < broadcast &&
        address != route;
  }

  String addressFor(String ip) {
    if (ipv4(ip) == null) {
      throw const FormatException('Invalid management address');
    }
    final uri = Uri.parse(
      '${router.useHttps ? 'https' : 'http'}://${router.ipAddress}',
    );
    return uri.replace(host: ip).authority;
  }

  Future<dynamic> _call(
    String address,
    String auth,
    String object,
    String method,
    Map<String, dynamic> params,
  ) {
    RouterAccessGuard.requireLiveConnection();
    return api.call(
      address,
      auth,
      router.useHttps,
      object: object,
      method: method,
      params: params,
      receiveTimeout: const Duration(seconds: 5),
      sendTimeout: const Duration(seconds: 5),
    );
  }

  Future<String> _exec(String address, String auth, List<String> args) async {
    final data = rpcDataMap(
      await _call(address, auth, 'file', 'exec', {
        'command': '/usr/bin/openwalla-router-mode',
        'params': args,
      }),
    );
    if (data == null || data['code'] != 0) {
      final message = data?['stderr']?.toString().trim();
      throw StateError(
        message?.isNotEmpty == true
            ? message!
            : 'Update Basic Router Setup to install Router Mode recovery.',
      );
    }
    return data['stdout']?.toString() ?? '';
  }

  Future<String> _fingerprint(String address, String auth) async {
    final board = await _call(address, auth, 'system', 'board', {});
    final serial = routerSerialFingerprint(board);
    if (serial != null) return serial;
    final lan = await _call(
      address,
      auth,
      'network.interface.lan',
      'status',
      {},
    );
    final device = routerInterfaceDeviceName(lan);
    if (device == null) {
      throw StateError('Router identity could not be verified.');
    }
    final fingerprint = routerMacFingerprint(
      await _call(address, auth, 'network.device', 'status', {'name': device}),
    );
    if (fingerprint == null) {
      throw StateError('Router identity could not be verified.');
    }
    return fingerprint;
  }

  Future<RouterModeStatus> load() async =>
      RouterModeStatus.parse(await _exec(router.ipAddress, token, ['status']));

  Future<RouterModeTransaction> prepare(
    RouterModeStatus status,
    RouterOperatingMode target, {
    String ip = '',
    String mask = '',
    String gateway = '',
  }) async {
    RouterAccessGuard.requireLiveConnection();
    if (target == RouterOperatingMode.accessPoint &&
        (!status.apSupported || !validApAddress(ip, mask, gateway))) {
      throw ArgumentError(
        'Check the AP address, subnet mask, gateway, and router compatibility.',
      );
    }
    if (target == RouterOperatingMode.router && !status.canRestoreRouter) {
      throw StateError('No saved Router configuration is available.');
    }
    _identity = await _fingerprint(router.ipAddress, token);
    if (router.fingerprint != null && router.fingerprint != _identity) {
      throw StateError(
        'Router identity changed. Reconnect before switching modes.',
      );
    }
    final transaction = RouterModeTransaction(
      id: generateRouterProfileId(),
      target: target,
      targetIp: target == RouterOperatingMode.accessPoint
          ? ip
          : status.routerIp,
      previousIp: status.currentIp,
    );
    try {
      final result = (await _exec(router.ipAddress, token, [
        'prepare',
        transaction.id,
        target.value,
        if (target == RouterOperatingMode.accessPoint) ...[ip, mask, gateway],
      ])).trim().split('|');
      if (result.length != 5 ||
          result[0] != 'T' ||
          result[1] != transaction.id ||
          result[2] != transaction.targetIp) {
        throw const FormatException(
          'The router did not acknowledge the mode transaction.',
        );
      }
    } catch (error) {
      if (!isRepeaterTransportDisconnect(error)) rethrow;
      // A dropped response must not re-submit a possibly applied transaction.
    }
    return transaction;
  }

  Future<RouterModeStatus> probe(String ip, {BuildContext? context}) async {
    RouterAccessGuard.requireLiveConnection();
    final address = addressFor(ip);
    final auth = await api
        .login(
          address,
          router.username,
          router.password,
          router.useHttps,
          context: context,
        )
        .timeout(Duration(seconds: context == null ? 6 : 30));
    final identity = await _fingerprint(address, auth);
    final expected = _identity ?? router.fingerprint;
    if (expected == null || identity != expected) {
      throw StateError('A different router answered at this address.');
    }
    final status = RouterModeStatus.parse(
      await _exec(address, auth, ['status']),
    );
    _verifiedAddress = address;
    _verifiedToken = auth;
    return status;
  }

  Future<String> confirm(RouterModeTransaction transaction) async {
    final status = await probe(transaction.targetIp);
    if (status.lastId == transaction.id &&
        status.lastResult == 'confirmed' &&
        status.mode == transaction.target) {
      return _verifiedAddress!;
    }
    if (status.transactionId != transaction.id ||
        !status.ready ||
        status.target != transaction.target) {
      throw StateError('The new mode is not ready to confirm.');
    }
    await _exec(_verifiedAddress!, _verifiedToken!, [
      'confirm',
      transaction.id,
    ]);
    return _verifiedAddress!;
  }

  Future<void> revert(RouterModeTransaction transaction) async {
    try {
      await probe(transaction.targetIp);
      await _exec(_verifiedAddress!, _verifiedToken!, [
        'revert',
        transaction.id,
      ]);
    } catch (error) {
      if (!isRepeaterTransportDisconnect(error)) rethrow;
    }
  }
}
