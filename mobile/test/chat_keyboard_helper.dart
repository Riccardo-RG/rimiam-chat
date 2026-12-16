import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/studio_theme.dart';

const writingViewports = [
  (667.0, 375.0, 216.0, 1.0),
  (844.0, 390.0, 223.0, 1.0),
  (2340 / 2.75, 1080 / 2.75, 683 / 2.75, 1.0),
  (640.0, 320.0, 215.0, 2.0),
  (320.0, 568.0, 280.0, 2.0),
  (390.0, 844.0, 346.0, 2.0),
];

Future<void> openWritingChat(
  WidgetTester t,
  Size size,
  double scale,
  Widget home,
) async {
  addTearDown(t.view.reset);
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  await t.pumpWidget(
    MaterialApp(
      theme: studioTheme(size.width < 400 ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    ),
  );
  await t.pumpAndSettle();
}

void checkWritingTarget(WidgetTester t, Finder target, double keyboardTop) {
  final rect = t.getRect(target);
  expect(rect.top, greaterThanOrEqualTo(-.01));
  expect(rect.width, greaterThanOrEqualTo(48));
  expect(rect.height, greaterThanOrEqualTo(48));
  expect(rect.bottom, lessThanOrEqualTo(keyboardTop + .01));
  expect(target.hitTestable(), findsOneWidget);
  final writing = t.widget(target) is TextField;
  final node = t.getSemantics(
    writing
        ? find.descendant(of: target, matching: find.byType(EditableText))
        : target,
  );
  expect(
    node.getSemanticsData().hasAction(
      writing ? SemanticsAction.setText : SemanticsAction.tap,
    ),
    isTrue,
    reason: node.toStringDeep(),
  );
}
