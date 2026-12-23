import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goodgood_chat/recovery.dart';
import 'package:goodgood_chat/model.dart';

import '../test/recovery_test.dart' show Client, Server, settle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Linux service through Flutter codec and native header', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Recovery.channel, (call) async {
          final p = await Process.start(
            Platform.environment['GG_TEST_HELPER']!,
            [call.method, call.arguments['slot']],
          );
          if (call.method == 'write') p.stdin.add(call.arguments['data']);
          await p.stdin.close();
          final bytes = await p.stdout.expand((b) => b).toList();
          if (await p.exitCode != 0) throw StateError('unavailable');
          return bytes.isEmpty ? null : Uint8List.fromList(bytes);
        });
    final server = Server();
    ChatModel start() => ChatModel(() => Client(server), storage: Recovery());
    var m = start();
    await m.login('a', 'synthetic');
    m.open(m.contacts.single);
    await settle(m);
    server.lose = true;
    m.send('pending');
    m.draft(m.current!, 'draft');
    await settle(m);
    expect(m.storageWarning, isEmpty);
    expect(server.attempts, 1);
    m.dispose();
    server.lose = false;
    m = start();
    await m.login('b', 'synthetic');
    expect(m.rooms, isEmpty);
    expect(server.attempts, 1);
    m.dispose();
    m = start();
    await m.login('a', 'synthetic');
    expect(m.rooms[1]!.draft, 'draft');
    expect(m.rooms[1]!.messages.single.body, 'history');
    expect(server.attempts, 2);
    expect(server.tokens.length, 1);
    await m.saved;
    await m.logout();
    await m.saved;
    m.dispose();
    m = start();
    await m.login('a', 'synthetic');
    expect(m.rooms, isEmpty);
    m.dispose();
  });
}
