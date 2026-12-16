// Entry point for the generated host's integration_test runner. Use only the
// loopback native fixture started with RIMIAM_NATIVE_TEST_AGENT=true.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/assistant_settings_model.dart';
import '../lib/journey.dart';

void main() {
  testWidgets(
    'due membri usano la chat senza AI e solo il creatore la collega',
    (t) async {
      final origin = Uri.parse(
        Platform.isAndroid ? 'http://10.0.2.2:3102' : 'http://127.0.0.1:3102',
      );
      final owner = RimiamApi(origin), peer = RimiamApi(origin);
      addTearDown(() async {
        for (final api in [owner, peer]) {
          try {
            if (api.actorId.isNotEmpty) await api.logout();
          } finally {
            api.close();
          }
        }
      });
      await owner.login('native-ios@example.test', 'Native-test-only-2026!');
      await peer.login('native-android@example.test', 'Native-test-only-2026!');
      final personal = await AssistantSettingsRepository(owner).read(null);
      expect(personal.connection('default')!.configured, isFalse);
      expect(personal.connection('test-agent')!.configured, isTrue);
      final id = owner.newId(),
          name = 'Chat senza AI ${owner.newId().substring(0, 8)}';
      await owner.post('/api/v1/workspaces', {
        'commandId': id,
        'expectedActorId': owner.actorId,
        'name': name,
        'assistantConnectionId': 'default',
        'assistantConnectionRevision': personal.connection('default')!.revision,
        'invitations': {
          'recipients': [
            {'contactId': peer.actorId},
          ],
          'fullHistoryDisclosed': true,
        },
      });
      final invites =
          (await peer.get('/api/v1/invitations'))['invitations'] as List;
      final invite = invites.singleWhere(
        (item) => item['workspaceName'] == name,
      );
      await peer.post('/api/v1/invitations/${invite['id']}/accept', {
        'fullHistoryAccepted': true,
      });
      Future<void> visible(Finder finder) async {
        final until = DateTime.now().add(const Duration(seconds: 18));
        while (finder.evaluate().isEmpty && DateTime.now().isBefore(until)) {
          await t.pump(const Duration(milliseconds: 100));
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        expect(finder, findsWidgets);
      }

      Future<void> tap(Finder finder) async {
        await visible(finder);
        await t.ensureVisible(finder.first);
        await t.tap(finder.first);
        await t.pumpAndSettle();
      }

      Future<void> write(String text) async {
        final field = find.byType(TextField);
        await tap(field);
        final input = t.state<EditableTextState>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        );
        input.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
        await t.pumpAndSettle();
      }

      Future<void> open(RimiamApi api) async {
        await t.pumpWidget(
          MaterialApp(
            home: WorkspaceJourney(
              api: api,
              workspaceId: id,
              workspaceName: name,
            ),
          ),
        );
        await visible(find.text('AI da collegare'));
      }

      await open(owner);
      await write('Messaggio umano nel gruppo');
      await tap(find.byTooltip('Invia messaggio al gruppo'));
      await visible(find.text('Messaggio umano nel gruppo'));
      await open(peer);
      await visible(find.text('Messaggio umano nel gruppo'));
      await tap(find.text('AI da collegare'));
      expect(
        find.textContaining('Solo chi ha creato lo spazio'),
        findsOneWidget,
      );
      await tap(find.text('Apri impostazioni dello spazio'));
      await visible(
        find.textContaining('Solo chi ha creato lo spazio può cambiare'),
      );
      expect(find.text('Salva impostazioni'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await open(owner);
      const draft = 'Domanda ancora da inviare';
      await write(draft);
      await tap(find.text('AI da collegare'));
      await tap(find.text('Scegli modello o agente'));
      // Read the configured label from the same API the screen has just opened.
      final before = await AssistantSettingsRepository(owner).read(id);
      await tap(
        find.widgetWithText(ListTile, before.connection('default')!.label),
      );
      await tap(find.text('Agente di prova'));
      await tap(find.text('Salva impostazioni'));
      await tap(find.text('Conferma'));
      await visible(find.textContaining('Impostazioni salvate in'));
      await t.pageBack();
      await t.pumpAndSettle();
      await visible(find.byKey(const Key('workspace-send-menu')));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        draft,
      );
      await tap(find.byKey(const Key('workspace-send-menu')));
      await tap(find.byKey(const Key('workspace-target-assistant')));
      expect(
        find.byTooltip('Invia domanda a Emme nella chat del gruppo'),
        findsOneWidget,
      );
      final messages =
          (await peer.get('/api/v1/workspaces/$id/workspace'))['messages']
              as List;
      expect(
        messages.where((m) => m['content'] == 'Messaggio umano nel gruppo'),
        hasLength(1),
      );
      expect(
        messages.where((m) => (m['content'] as String).contains(draft)),
        isEmpty,
      );
      const literal = 'Ciao @Emme, controlla il documento';
      await write(literal);
      await tap(find.byKey(const Key('workspace-send-menu')));
      await tap(find.byKey(const Key('workspace-target-group')));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        literal,
      );
      await tap(find.byTooltip('Invia messaggio al gruppo'));
      await visible(find.text(literal, findRichText: true));
      final group = await peer.get('/api/v1/workspaces/$id/workspace');
      final delivered = (group['messages'] as List).singleWhere(
        (row) => row['content'] == literal,
      );
      expect(delivered['author_id'], owner.actorId);
      expect(
        (group['interpretations'] as List).where(
          (row) => row['source_id'] == delivered['id'],
        ),
        isEmpty,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    },
  );
}
