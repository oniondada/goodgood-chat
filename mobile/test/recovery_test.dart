import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:goodgood_chat/api.dart';
import 'package:goodgood_chat/model.dart';
import 'package:goodgood_chat/recovery.dart';

class Memory extends Recovery {
  final db = <String, String>{};
  Completer<void>? gate;
  bool broken = false, locked = false;
  @override
  Future<String?> read(String slot) async {
    if (locked) throw StateError('locked');
    return db[slot];
  }

  @override
  Future<void> write(String slot, String snapshot) async {
    await gate?.future;
    if (broken) throw StateError('unavailable');
    db[slot] = snapshot;
  }

  @override
  Future<void> clear(String slot) async {
    if (locked) throw StateError('locked');
    db.remove(slot);
  }
}

class Server {
  bool down = false, lose = false, blocked = false, expired = false;
  String binding = 'first';
  final tokens = <String>{};
  int attempts = 0;
}

class Client extends ChatApi {
  final Server s;
  Client(this.s);
  late String name;
  @override
  Future<dynamic> call(
    String path, [
    Map<String, Object> data = const {},
  ]) async {
    if (s.down) throw TimeoutException('offline');
    if (s.expired) throw Failure(401, 'expired');
    switch (path) {
      case 'login':
        name = data['name'] as String;
        return ['', 3600];
      case 'me':
        return [name, '', '', name.padLeft(32, '0')];
      case 'contacts':
        return s.blocked
            ? []
            : [
                [1, name, 'peer', 'friends', 0, s.binding],
              ];
      case 'sync':
        return data['after'] == 0
            ? [
                [1, 'peer', 'history', 100],
              ]
            : [];
      case 'send':
        s.attempts++;
        s.tokens.add(data['token'] as String);
        if (s.lose) throw TimeoutException('ack');
    }
    return true;
  }
}

Future<void> settle(ChatModel m) async {
  await Future<void>.delayed(Duration.zero);
  await m.saved;
}

void main() {
  late Memory store;
  late Server server;
  late ChatModel m;
  Future<void> start([String name = 'a']) async {
    m = ChatModel(() => Client(server), storage: store);
    await m.login(name, 'synthetic-password');
  }

  setUp(() async {
    store = Memory();
    server = Server();
    await start();
    m.open(m.contacts.single);
    await settle(m);
  });
  tearDown(() {
    m.dispose();
  });
  Future<void> pending() async {
    server.down = true;
    m.send('pending');
    m.draft(m.current!, 'draft');
    await settle(m);
    expect(m.offline, true);
    m.dispose();
    server.down = false;
  }

  test(
    'restart, offline login denied, other account, restore and retry',
    () async {
      await pending();
      expect(store.db.values.single, isNot(contains('synthetic-password')));
      server.down = true;
      await start();
      expect(m.signedIn, false);
      m.dispose();
      server.down = false;
      await start('b');
      expect(m.rooms, isEmpty);
      expect(server.attempts, 0);
      m.dispose();
      await start();
      expect(server.attempts, 1);
      expect(m.rooms[1]!.draft, 'draft');
      expect(m.rooms[1]!.messages.single.body, 'history');
      expect(m.rooms[1]!.queue, isEmpty);
      await m.logout();
      await m.saved;
      expect(store.db, isEmpty);
    },
  );
  test('lost acknowledgement replays same token', () async {
    server.lose = true;
    m.send('pending');
    await settle(m);
    m.dispose();
    server.lose = false;
    await start();
    expect(server.attempts, 2);
    expect(server.tokens.length, 1);
  });
  for (final reason in ['block', 'binding']) {
    test('no replay after $reason', () async {
      await pending();
      if (reason == 'block') server.blocked = true;
      if (reason == 'binding') server.binding = 'new';
      await start();
      expect(m.rooms, isEmpty);
      expect(server.attempts, 0);
    });
  }
  test('expired session purges offline queue before retry', () async {
    server.down = true;
    m.send('pending');
    await settle(m);
    server.down = false;
    server.expired = true;
    await m.refresh();
    await m.saved;
    expect(m.signedIn, false);
    expect(store.db, isEmpty);
    expect(server.attempts, 0);
  });
  test('logout serialized behind pending writes', () async {
    store.gate = Completer();
    m.send('pending');
    await m.logout();
    store.gate!.complete();
    await m.saved;
    expect(store.db, isEmpty);
    expect(server.attempts, 0);
  });
  test('offline reconnect and unavailable storage', () async {
    store.broken = true;
    server.down = true;
    m.send('pending');
    await settle(m);
    expect(m.storageWarning, isNotEmpty);
    expect(server.attempts, 0);
    server.down = false;
    await m.refresh();
    expect(server.attempts, 1);
  });

  test('locked store never overwrites or hydrates a previous queue', () async {
    await pending();
    final before = store.db.values.single;
    store.locked = true;
    await start();
    expect(m.storageWarning, isNotEmpty);
    expect(m.rooms, isEmpty);
    m.open(m.contacts.single);
    await settle(m);
    m.draft(m.current!, 'volatile');
    await m.saved;
    expect(store.db.values.single, before);
    expect(server.attempts, 0);
    await m.logout();
    await m.saved;
    expect(m.storageWarning, contains('清除'));
    await m.login('b', 'synthetic-password');
    expect(m.rooms, isEmpty);
    expect(server.attempts, 0);
  });
  test('misplaced or corrupt snapshot never triggers a send', () async {
    await pending();
    final raw = store.db.values.single;
    for (final value in [raw, '[invalid']) {
      store.db['b'.padLeft(32, '0')] = value;
      await start('b');
      expect(m.storageWarning, isNotEmpty);
      expect(m.rooms, isEmpty);
      expect(server.attempts, 0);
      m.dispose();
    }
    await start('c');
  });
}
