import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/account_guide.dart';
import '../lib/api.dart';
import '../lib/assistant_settings.dart';
import '../lib/conversations_home.dart';
import '../lib/file_library.dart';
import '../lib/personal_chat.dart';
import 'assistant_settings_test.dart' show config;

class GuideApi extends RimiamApi {
  GuideApi() : super(Uri.parse('http://127.0.0.1:3000')) {
    actorId = 'local';
  }
  bool dismissed = false, fail = false;
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path.startsWith('/api/v1/assistant-settings')) {
      return config(null);
    }
    if (path == '/api/v1/workspaces' || path == '/api/v1/invitations') {
      return {'workspaces': [], 'invitations': []};
    }
    if (path.contains('/workspaces/')) throw StateError(path);
    return {'actorId': actorId, 'dismissed': dismissed};
  }

  @override
  Future<List<dynamic>> getList(String path) async => [];
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (path == '/api/v1/personal-chats' || path == '/api/v1/personal-space')
      return {'id': 'mine'};
    expect(path, '/api/v1/account-guide');
    expect(body, {'expectedActorId': actorId});
    if (fail) throw Exception('offline');
    dismissed = true;
    return get(path);
  }
}

void main() {
  testWidgets('a failed skip is retryable; a confirmed skip survives remount', (
    t,
  ) async {
    final api = GuideApi()..fail = true;
    addTearDown(api.close);
    Widget app() => MaterialApp(
      home: Scaffold(
        body: GuideInvitation(
          api: api,
          start: () => fail('Skip must not launch the tour'),
        ),
      ),
    );
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    await t.tap(find.text('Salta'));
    await t.pumpAndSettle();
    expect(
      find.text('Non riesco a salvare la scelta. Riprova.'),
      findsOneWidget,
    );
    api.fail = false;
    await t.tap(find.text('Salta'));
    await t.pumpAndSettle();
    expect(find.text('Fammi vedere'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    expect(find.text('Fammi vedere'), findsNothing);
  });
  testWidgets(
    'profilo dopo il salto: percorso personale sulle pagine effettive, con ritorno e Fine',
    (t) async {
      final api = GuideApi()..dismissed = true;
      addTearDown(api.close);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: ConversationsHome(
            api: api,
            open: (_, _) async {},
            contacts: () async {},
            personal: () async {},
            logout: () async {},
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Fammi vedere'), findsNothing);
      await t.tap(find.byTooltip('Il mio profilo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Guida a RIMIAM'));
      await t.pumpAndSettle();
      expect(find.text('Parti dai tuoi spazi'), findsOneWidget);
      Future<void> tapStep(String text) async {
        final b = find.descendant(
          of: find.byType(GuideControls),
          matching: find.text(text),
        );
        await t.ensureVisible(b);
        await t.tap(b);
        await t.pumpAndSettle();
      }

      await tapStep('Avanti');
      expect(find.byType(PersonalChatPage), findsOneWidget);
      await tapStep('Avanti');
      expect(find.byType(FileLibrary), findsOneWidget);
      await tapStep('Indietro');
      expect(find.byType(PersonalChatPage), findsOneWidget);
      await tapStep('Avanti');
      await tapStep('Avanti');
      expect(
        t
            .widget<AssistantSettingsScreen>(
              find.byType(AssistantSettingsScreen),
            )
            .workspaceId,
        isNull,
      );
      await tapStep('Fine');
      expect(find.byType(GuideControls), findsNothing);
      expect(find.byType(AssistantSettingsScreen), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}
