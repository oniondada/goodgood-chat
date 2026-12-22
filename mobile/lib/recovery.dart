import 'dart:convert';

import 'package:flutter/services.dart';

class Recovery {
  static const channel = MethodChannel('goodgood/recovery');
  static Future<void> _tail = Future.value();

  // A new login must wait for any previous write and logout erase.
  Future<T> serial<T>(Future<T> Function() task) {
    final next = _tail.then((_) => task());
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<String?> read(String slot) async {
    final data = await channel.invokeMethod<Uint8List>('read', {'slot': slot});
    return data == null ? null : utf8.decode(data);
  }

  Future<void> write(String slot, String snapshot) async {
    final bytes = utf8.encode(snapshot);
    if (bytes.length > 65536) throw StateError('capacity');
    await channel.invokeMethod<void>('write', {'slot': slot, 'data': bytes});
  }

  Future<void> clear(String slot) =>
      channel.invokeMethod<void>('clear', {'slot': slot});
}
