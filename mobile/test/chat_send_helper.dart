import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final sendButton = find.byKey(const Key('workspace-send'));
final sendChoices = find.byKey(const Key('workspace-send-menu'));
final involveAssistant = find.byKey(const Key('workspace-target-assistant'));
final sendWithoutAssistant = find.byKey(const Key('workspace-target-group'));

Future<void> openSendChoices(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.tap(sendChoices);
  await t.pumpAndSettle();
  expect(involveAssistant, findsOneWidget);
  expect(sendWithoutAssistant, findsOneWidget);
}

Future<void> chooseSendMode(WidgetTester t, {required bool involve}) async {
  await openSendChoices(t);
  await t.tap(involve ? involveAssistant : sendWithoutAssistant);
  await t.pumpAndSettle();
  expect(involveAssistant, findsNothing);
}
