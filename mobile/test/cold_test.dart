import 'package:flutter_test/flutter_test.dart';
import 'package:goodgood_chat/model.dart';

import 'recovery_test.dart' show Client, Memory, Server, settle;

void main() {
  late Server server;
  late Memory store;
  late ChatModel m;
  late DateTime now;
  late String token;
  int calls = 0;
  ChatModel fresh({bool allow = true}) => ChatModel(
    () {
      calls++;
      return Client(server);
    },
    storage: store,
    allowCold: allow,
    clock: () => now,
  );
  setUp(() async {
    calls = 0;
    now = DateTime.utc(2026);
    server = Server();
    store = Memory();
    m = fresh();
    await m.login('a', 'synthetic-password');
    m.open(m.contacts.single);
    await settle(m);
    await m.grant();
    token = m.grantCode;
    expect(token.length, 64);
    server.down = true;
    m.send('private queue');
    m.draft(m.current!, 'private draft');
    await settle(m);
    expect(store.db.values.single, isNot(contains(token)));
    m.dispose();
    m = fresh();
  });
  tearDown(() {
    m.dispose();
  });
  test('cold read never opens transport or restores pending sends', () async {
    await m.unlock('a', token);
    expect(m.preview!.single, contains('history'));
    expect(m.signedIn, false);
    expect(m.rooms, isEmpty);
    await m.login('b', 'synthetic-password');
    m.send('ignored');
    await m.refresh();
    expect(calls, 1);
    m.foreground(false);
    expect(m.preview, isNull);
    server.down = false;
    m.foreground(true);
    await m.login('a', 'synthetic-password');
    expect(server.attempts, 0);
    expect(m.rooms[1]!.paused, true);
    m.open(m.contacts.single);
    await settle(m);
    m.confirmPending(m.current!);
    await settle(m);
    expect(server.attempts, 1);
    await m.logout();
    await m.saved;
    await m.unlock('a', token);
    expect(m.preview, isNull);
  });
  test(
    'wrong account, invalid code, rollback, expiry and locked store',
    () async {
      await m.unlock('b', token);
      expect(m.preview, isNull);
      await m.unlock(
        'a',
        token.substring(0, 63) + (token.endsWith('0') ? '1' : '0'),
      );
      expect(m.preview, isNull);
      store.locked = true;
      await m.unlock('a', token);
      expect(m.preview, isNull);
      store.locked = false;
      now = now.subtract(const Duration(seconds: 1));
      await m.unlock('a', token);
      expect(m.preview, isNull);
      now = now.add(const Duration(minutes: 11));
      await m.unlock('a', token);
      expect(m.preview, isNull);
      expect(calls, 1);
    },
  );
  test(
    'background wins read race and unsupported platform stays locked',
    () async {
      final pending = m.unlock('a', token);
      m.foreground(false);
      await pending;
      m.foreground(true);
      expect(m.preview, isNull);
      m.dispose();
      m = fresh(allow: false);
      await m.unlock('a', token);
      expect(m.preview, isNull);
    },
  );
  test('block observed before restart invalidates saved messages', () async {
    server.down = false;
    server.blocked = true;
    await m.login('a', 'synthetic-password');
    await m.saved;
    m.dispose();
    m = fresh();
    await m.unlock('a', token);
    expect(m.preview, isNull);
    expect(server.attempts, 0);
  });
}
