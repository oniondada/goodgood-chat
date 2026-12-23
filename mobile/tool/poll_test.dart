// Separate debug diagnostic; keep out of the default test suite.
import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:goodgood_chat/api.dart';
import 'package:goodgood_chat/model.dart';
import 'package:goodgood_chat/main.dart';

class Network extends HttpOverrides {}

void main() {
  testWidgets('Three foreground models with normal polling', (tester) async {
    final first = Stopwatch()..start();
    await tester.pumpWidget(GoodGood(ChatModel(ChatApi.new)));
    expect(find.text('登入'), findsOneWidget);
    final widgetMs = first.elapsedMicroseconds / 1000;
    await tester.pumpWidget(const SizedBox());
    final prior = HttpOverrides.current;
    HttpOverrides.global = Network();
    addTearDown(() {
      HttpOverrides.global = prior;
    });
    final result = await tester.runAsync(() async {
      final a = ChatModel(ChatApi.new),
          b = ChatModel(ChatApi.new),
          x = ChatModel(ChatApi.new);
      final models = [a, b, x];
      final register = ChatApi();
      try {
        final start = Stopwatch()..start();
        final p = ChatApi.token(), q = ChatApi.token();
        await register.call('register', {'name': 'alice', 'password': p});
        await register.call('register', {'name': 'bob', 'password': q});
        await a.login('alice', p);
        await b.login('bob', q);
        await x.login('bob', q);
        await a.action('invite', {'code': b.code});
        await b.refresh();
        await b.action('accept', {'room': b.contacts.single.id});
        for (final m in models) {
          await m.refresh();
          m.open(m.contacts.single);
        }
        final setup = start.elapsedMicroseconds / 1000;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final samples = <double>[];
        for (int i = 0; i < 12; i++) {
          final text = ChatApi.token() + ChatApi.token();
          final from = i.isEven ? a : b;
          final watch = Stopwatch()..start();
          from.send(text);
          while (!models
              .where((m) => m != from)
              .every(
                (m) => m.current!.messages.any((msg) => msg.body == text),
              )) {
            if (watch.elapsed.inSeconds > 7) {
              throw StateError('delivery timeout');
            }
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
          samples.add(watch.elapsedMicroseconds / 1000);
        }
        return jsonEncode({
          'widgetMs': widgetMs,
          'setupMs': setup,
          'samples': samples,
          'debugRSS': ProcessInfo.currentRss,
        });
      } finally {
        register.close();
        for (final m in models) {
          m.dispose();
        }
      }
    });
    expect(result, isNotNull);
    // ignore: avoid_print
    print('POLL $result');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
