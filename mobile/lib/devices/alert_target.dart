import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:new_bot_mobile/pairing/computer_link.dart';
import 'package:new_bot_mobile/storage/phone_store.dart';

const alertChannel = MethodChannel('newbot/alerts');

Future<T?> systemAlert<T>(String method, [Map<String, Object>? data]) async {
  try {
    return await alertChannel.invokeMethod<T>(method, data);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

class AlertTarget {
  const AlertTarget(
    this.kind,
    this.bot,
    this.ref, {
    this.pin,
    this.grant,
    this.at,
  });
  final String kind, bot, ref;
  final String? pin, grant;
  final int? at;
  bool get question => kind == 'question';
  static const _option = 'alert/routes';
  static Map<String, dynamic> _all(PhoneStore store) {
    try {
      final routes = jsonDecode(store.option(_option) ?? '{}');
      if (routes is Map<String, dynamic>) return routes;
    } on FormatException {
      return {};
    }
    return {};
  }

  String save(PhoneStore store) {
    final token = operationId();
    final routes = _all(store);
    if (kind == 'island') {
      routes.removeWhere(
        (_, value) => value is List<Object?> && value.firstOrNull == kind,
      );
    }
    while (routes.length >= 32) {
      routes.remove(routes.keys.first);
    }
    routes[token] = [
      kind,
      bot,
      ref,
      pin,
      grant,
      at,
      DateTime.now().millisecondsSinceEpoch,
    ];
    store.setOption(_option, jsonEncode(routes));
    return token;
  }

  static AlertTarget? take(PhoneStore store, String token) {
    final routes = _all(store);
    final value = routes.remove(token);
    if (value == null) return null;
    store.setOption(_option, jsonEncode(routes));
    if (value
        case [
          String kind,
          String bot,
          String ref,
          String? pin,
          String? grant,
          int? at,
          int time,
        ]
        when DateTime.now().millisecondsSinceEpoch - time <
            const Duration(days: 7).inMilliseconds) {
      return AlertTarget(kind, bot, ref, pin: pin, grant: grant, at: at);
    }
    return null;
  }

  static void clear(PhoneStore store) => store.setOption(_option, '{}');
}
