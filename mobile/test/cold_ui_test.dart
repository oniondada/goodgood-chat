import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:goodgood_chat/main.dart';
import 'package:goodgood_chat/model.dart';

import 'recovery_test.dart' show Memory, Server, Client;

void main() {
  testWidgets('local unlock through login screen, timed relock, no server', (
    tester,
  ) async {
    final store = Memory(), server = Server();
    final original = ChatModel(
      () => Client(server),
      storage: store,
      allowCold: true,
    );
    await original.login('a', 'synthetic');
    original.open(original.contacts.single);
    await tester.pump();
    await original.saved;
    await original.grant();
    final token = original.grantCode;
    original.dispose();
    final m = ChatModel(
      () => throw StateError('unexpected login'),
      storage: store,
      allowCold: true,
    );
    await tester.pumpWidget(GoodGood(m));
    await tester.enterText(find.byKey(const Key('name')), 'a');
    await tester.enterText(find.byKey(const Key('localCode')), token);
    await tester.ensureVisible(find.text('離線唯讀解鎖'));
    await tester.tap(find.text('離線唯讀解鎖'));
    await tester.pumpAndSettle();
    expect(find.textContaining('history'), findsOneWidget);
    expect(find.byTooltip('傳送'), findsNothing);
    await tester.pump(const Duration(seconds: 91));
    await tester.pumpAndSettle();
    expect(find.textContaining('history'), findsNothing);
    expect(find.text('登入'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
