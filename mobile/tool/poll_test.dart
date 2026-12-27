// Separate debug diagnostic; keep out of the default test suite.
import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:goodgood_chat/api.dart';
import 'package:goodgood_chat/model.dart';
import 'package:goodgood_chat/main.dart';

class Network extends HttpOverrides {}

const push = bool.fromEnvironment('PUSH');
const dir = String.fromEnvironment('GG_METER');
Future<void> waitFor(bool Function() condition) async {
  for (int i = 0; i < 500; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  throw StateError('condition timed out');
}

int traffic() => int.parse(File('$dir/bytes').readAsStringSync());
int rss() =>
    int.parse(
      RegExp(r'VmRSS:\s+(\d+)')
          .firstMatch(
            File('/proc/${const String.fromEnvironment("GG_PID")}/status')
                .readAsStringSync(),
          )!
          .group(1)!,
    ) *
    1024;
void main() {
  testWidgets('Three foreground models with the selected transport', (
    tester,
  ) async {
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
      final api = ChatApi();
      final a = ChatModel(() => api, useHints: push),
          b = ChatModel(ChatApi.new, useHints: push),
          x = ChatModel(ChatApi.new, useHints: push);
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
        if (push) await waitFor(() => models.every((m) => m.receivingHints));
        await a.action('invite', {'code': b.code});
        if (push) {
          await waitFor(() => b.contacts.isNotEmpty);
        } else {
          await b.refresh();
        }
        await b.action('accept', {'room': b.contacts.single.id});
        if (push) {
          await waitFor(
            () => models.every(
              (m) =>
                  m.contacts.isNotEmpty && m.contacts.single.state == "friends",
            ),
          );
        }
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
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final before = traffic();
        await Future<void>.delayed(const Duration(seconds: 32));
        final idle = traffic() - before,
            serverRSS = rss(),
            clientRSS = ProcessInfo.currentRss;
        int? reconnect, catchup;
        if (push) {
          expect(models.every((m) => m.receivingHints), true);
          final flag = File('$dir/outage')..writeAsStringSync('1');
          await waitFor(() => models.every((m) => !m.receivingHints));
          a.send('fallback');
          await waitFor(() => b.current!.messages.first.body == 'fallback');
          x.foreground(false);
          final room = a.current!.contact.id;
          for (int i = 0; i < 105; i++) {
            final item = {
              'room': room,
              'body': 'gap$i',
              'token': ChatApi.token(),
            };
            final ack = await api.call('send', item);
            if (i == 104) expect(await api.call('send', item), ack);
          }
          final watch = Stopwatch()..start();
          flag.deleteSync();
          x.foreground(true);
          await waitFor(() => x.current!.messages.first.body == 'gap104');
          catchup = watch.elapsedMilliseconds;
          expect(
            x.current!.messages.map((e) => e.body).toList(),
            List.generate(50, (i) => 'gap${104 - i}'),
          );
          await waitFor(() => models.every((m) => m.receivingHints));
          reconnect = watch.elapsedMilliseconds;
          await a.action('block', {'room': room});
          await waitFor(() => b.current == null && x.current == null);
          await expectLater(
            api.call('sync', {'room': room}),
            throwsA(isA<Failure>()),
          );
        }
        return jsonEncode({
          'push': push,
          'idle32': idle,
          'serverRSS': serverRSS,
          'catchup': catchup,
          'reconnect': reconnect,
          'widgetMs': widgetMs,
          'setupMs': setup,
          'samples': samples,
          'debugRSS': clientRSS,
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
