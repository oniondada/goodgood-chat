// Same HTTPS transport as the Flutter app, without the rendering engine.
import 'dart:io';
import 'dart:convert';

import '../../mobile/lib/api.dart';

Future<void> main(List<String> args) async {
  final cert = base64Encode(File('cert.pem').readAsBytesSync());
  ChatApi client() => ChatApi(testPort: 18465, certificate: cert);
  final a = client(), b = client(), x = client();
  final alice = {'name': 'alice', 'password': ChatApi.token()};
  final bob = {'name': 'bob', 'password': ChatApi.token()};
  await a.call('register', alice);
  await b.call('register', bob);
  await a.call('login', alice);
  await b.call('login', bob);
  await x.call('login', bob);
  await a.call('invite', {'code': (await b.call('me'))[2]});
  final room = (await b.call('contacts'))[0][0] as int;
  await b.call('accept', {'room': room});
  Future<bool> allowed() async {
    final rows = await a.call('contacts') as List;
    return rows.any((r) => r[0] == room && r[3] == 'friends' && r[2] == 'bob');
  }

  if (!await allowed()) throw StateError('room');
  stdout.writeln('READY');
  if (args.single == 'control') {
    await for (final op
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      if (op == 'block') await a.call('block', {'room': room});
      if (op != 'check' && op != 'block')
        throw StateError('invalid control input');
      stdout.writeln(await allowed() ? 'ALLOW' : 'DENY');
    }
  } else {
    final payload =
        jsonDecode(await stdin.transform(utf8.decoder).join()) as List;
    final samples = <double>[];
    final cursors = <ChatApi, int>{};
    for (var i = 0; i < payload.length; i++) {
      final from = i.isEven ? a : b;
      final to = i.isEven ? [b, x] : [a, x];
      final clock = Stopwatch()..start();
      if (!await allowed()) throw StateError('permission');
      await from.call('send', {
        'room': room,
        'token': ChatApi.token(),
        'body': payload[i] as String,
      });
      await Future.wait(
        to.map((peer) async {
          final rows = await peer.call('sync', {
            'room': room,
            'after': cursors[peer] ?? 0,
          }) as List;
          if (!rows.any((r) => r[2] == payload[i]))
            throw StateError('delivery');
          cursors[peer] = rows
              .map((r) => r[0] as int)
              .reduce((a, b) => a > b ? a : b);
        }),
      );
      samples.add(clock.elapsedMicroseconds / 1000);
    }
    stdout.writeln(
      jsonEncode({'samples': samples, 'clientRSS': ProcessInfo.currentRss}),
    );
  }
  for (final c in [a, b, x]) {
    c.close();
  }
}
