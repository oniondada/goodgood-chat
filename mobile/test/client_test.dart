import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:goodgood_chat/api.dart';
import 'package:goodgood_chat/model.dart';
import 'package:goodgood_chat/main.dart';

class Loopback extends HttpOverrides {}

void main() {
  testWidgets('unauthenticated phone view', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GoodGood(ChatModel(ChatApi.new)));
    expect(find.text('登入'), findsOneWidget);
    expect(find.text('登出'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'real Go TLS: login, friends, unread, latest 50, send, isolation',
    (tester) async {
      final original = HttpOverrides.current;
      HttpOverrides.global = Loopback();
      addTearDown(() {
        HttpOverrides.global = original;
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = ChatModel(ChatApi.new);
      final b = ChatApi();
      addTearDown(b.close);
      final password = ChatApi.token();
      final user = {'name': 'alice', 'password': password};
      final peer = {'name': 'bobby', 'password': ChatApi.token()};
      late String code;
      await tester.runAsync(() async {
        await b.call('register', user);
        await b.call('register', peer);
        await b.call('login', peer);
        code = (await b.call('me'))[2];
      });
      await tester.pumpWidget(GoodGood(m));
      await tester.enterText(find.byKey(const Key('name')), 'alice');
      await tester.enterText(find.byKey(const Key('pass')), password);
      await tester.runAsync(() async {
        await tester.tap(find.text('登入'));
        for (int i = 0; i < 100 && m.busy; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      expect(m.me, 'alice', reason: m.notice);
      late int room;
      await tester.runAsync(() async {
        await m.action('invite', {'code': code});
        room = (await b.call('contacts'))[0][0];
        await b.call('accept', {'room': room});
        for (int i = 0; i < 55; i++) {
          await b.call('send', {
            'room': room,
            'body': '測試$i',
            'token': ChatApi.token(),
          });
        }
        await m.refresh();
      });
      await tester.pump();
      expect(find.text('55'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('bobby'));
        for (int i = 0; i < 100 && m.current?.messages.length != 50; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      });
      await tester.pumpAndSettle();
      expect(m.current!.messages.last.body, '測試5');
      expect(find.text('測試54'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('body')), '午安');
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('傳送'));
        for (
          int i = 0;
          i < 100 && m.current?.messages.first.body != '午安';
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        expect((await b.call('sync', {'room': room}))[0][2], '午安');
      });
      await tester.pumpAndSettle();
      expect(find.text('午安'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('登出'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(find.text('登入'), findsOneWidget);
      expect(find.text('午安'), findsNothing);
      expect(m.rooms, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
    skip: ChatApi.ca.isEmpty,
  );
}
