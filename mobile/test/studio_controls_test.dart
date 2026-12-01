import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/attachments.dart';
import '../lib/chat_actions.dart';
import '../lib/studio_theme.dart';

void main() {
  testWidgets(
    'la testata è neutra e il comando primario resta leggibile con ogni accento',
    (t) async {
      for (final brightness in Brightness.values) {
        for (final accent in StudioAccent.values) {
          final theme = studioTheme(brightness, accent: accent);
          for (final highContrast in [false, true]) {
            await t.pumpWidget(
              MaterialApp(
                theme: theme,
                themeAnimationDuration: Duration.zero,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(highContrast: highContrast),
                  child: child!,
                ),
                home: Scaffold(
                  body: Column(
                    children: [
                      StudioSheetHeader(title: 'Allegati', onClose: () {}),
                      FilledButton(
                        style: studioPrimaryAction,
                        onPressed: () {},
                        child: const Text('Salva'),
                      ),
                    ],
                  ),
                ),
              ),
            );
            final header = find.byType(StudioPanelHeaderSurface);
            final surface = t.widget<DecoratedBox>(
              find
                  .descendant(of: header, matching: find.byType(DecoratedBox))
                  .first,
            );
            final decoration = surface.decoration as BoxDecoration;
            final close = find.byIcon(Icons.close_rounded);
            expect(t.widget<Icon>(close).size, 21);
            expect(t.getSize(find.byTooltip('Chiudi')), const Size.square(48));
            expect(decoration.color, theme.colorScheme.surface);
            expect(decoration.gradient, isNull);
            final buttonGradients = t
                .widgetList<DecoratedBox>(
                  find.descendant(
                    of: find.byType(FilledButton),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .map((box) => box.decoration)
                .whereType<BoxDecoration>()
                .map((item) => item.gradient)
                .whereType<LinearGradient>();
            if (highContrast) {
              expect(buttonGradients, isEmpty);
            } else {
              final colors = buttonGradients.single.colors;
              expect(colors.first, theme.colorScheme.primary);
              for (final color in colors) {
                final values = [
                  theme.colorScheme.onPrimary.computeLuminance(),
                  color.computeLuminance(),
                ]..sort();
                expect(
                  (values.last + .05) / (values.first + .05),
                  greaterThanOrEqualTo(4.5),
                );
              }
            }
          }
        }
      }
    },
  );

  testWidgets(
    'il comando di chiusura resta visibile scorrendo gli allegati con testo grande',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 480);
      t.view.padding = const FakeViewPadding(bottom: 24);
      addTearDown(t.view.reset);
      for (final brightness in Brightness.values) {
        final theme = studioTheme(brightness, accent: StudioAccent.plum);
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAttachmentPicker(
                    context,
                    staging: AttachmentStaging(scope: 'controlli'),
                    files: const [],
                    onChanged: (_) async {},
                    workspaceActions: true,
                  ),
                  child: const Text('Apri'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Apri'));
        await t.pumpAndSettle();
        final close = find.byTooltip('Chiudi');
        final bounds = t.getRect(close);
        expect(bounds.size.width, greaterThanOrEqualTo(48));
        expect(bounds.size.height, greaterThanOrEqualTo(48));
        await t.drag(find.byType(ListView), const Offset(0, -320));
        await t.pumpAndSettle();
        expect(t.getRect(close), bounds);
        expect(t.takeException(), isNull);
        await t.tapAt(Offset(bounds.right - 2, bounds.center.dy));
        await t.pumpAndSettle();
        expect(close, findsNothing);
      }
    },
  );

  testWidgets('la chiusura dei comandi è raggiungibile con tastiera aperta', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showComposerActions(
                context,
                actions: const [],
                assistant: 'Emme',
              ),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Apri'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    final close = find.byTooltip('Chiudi');
    expect(t.getRect(close).bottom, lessThanOrEqualTo(268));
    expect(t.getRect(close).top, greaterThanOrEqualTo(0));
    await t.tap(close);
    await t.pumpAndSettle();
    expect(find.text('Cerca un comando'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
