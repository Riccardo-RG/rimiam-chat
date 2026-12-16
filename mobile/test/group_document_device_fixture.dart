// Integration runner only. tests/run-native-server.ts seeds these two users;
// mobile/tool/local_document_provider.ts provides a deterministic private reply.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/assistant_settings_model.dart';
import '../lib/chat_journal.dart';
import '../lib/journey.dart';
import '../lib/library_collection.dart';
import '../lib/topic_conversation.dart';

void main() {
  testWidgets(
    'a private document, chat search and an explicit topic recipient',
    (t) async {
      final origin = Uri.parse(
        Platform.isAndroid ? 'http://10.0.2.2:3197' : 'http://127.0.0.1:3197',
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
      final id = owner.newId(), name = 'Anteprima ${id.substring(0, 8)}';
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
      final path = '/api/v1/workspaces/$id';
      Future<Map<String, dynamic>> send(Map<String, dynamic> command) =>
          owner.post('$path/commands', {
            'commandId': owner.newId(),
            'expectedActorId': owner.actorId,
            'command': command,
          });
      const note = 'Attività per due tester';
      final seed = await send({'type': 'message.sendGroup', 'content': note});
      final message = seed['result']['messageId'] as String;
      final topic = await send({
        'type': 'workstream.save',
        'title': 'Date',
        'description': '',
      });
      final topicId = topic['result']['id'] as String;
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

      Future<void> write(Finder finder, String text) async {
        await tap(finder);
        final input = t.state<EditableTextState>(
          find.descendant(of: finder, matching: find.byType(EditableText)),
        );
        input.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
        await t.pumpAndSettle();
      }

      await t.pumpWidget(
        MaterialApp(
          home: WorkspaceJourney(
            api: owner,
            workspaceId: id,
            workspaceName: name,
          ),
        ),
      );
      await visible(find.byKey(const Key('workspace-send-menu')));
      await tap(find.byTooltip('Cerca nella chat'));
      await write(find.widgetWithText(TextField, 'Testo o autore'), 'attivita');
      await tap(find.widgetWithText(ListTile, note));
      expect(find.text('Testo o autore'), findsNothing);
      await tap(find.byKey(ValueKey('message-actions-$message')));
      await tap(find.text('Salva nel Diario'));
      await visible(find.text('La nota è visibile solo a te.'));
      final journalNote = 'Appunto personale $id';
      await write(
        find.widgetWithText(TextField, 'Testo della nota'),
        journalNote,
      );
      await tap(find.text('Salva nota'));
      await visible(find.text('Nota salvata nel diario personale.'));
      final own = LibraryCollection(owner, const DeviceDraftVault());
      await own.load();
      final diary = await owner.get('${own.path}/diary');
      final entry = (diary['entries'] as List).singleWhere(
        (row) => row['body'] == journalNote,
      );
      expect(entry['sourceMessage']['messageId'], message);
      expect(
        ((await peer.get('$path/diary'))['entries'] as List).where(
          (row) => row['body'] == journalNote,
        ),
        isEmpty,
      );
      final editor = find.byKey(const Key('workspace-composer'));
      const prompt = 'Ciao @Emme, crea un documento di prova';
      await write(editor, prompt);
      await visible(find.textContaining('anteprima privata.'));
      final before = (await peer.get('$path/workspace'))['messages'] as List;
      await tap(find.byTooltip('Prepara anteprima'));
      await visible(find.text('Salvato in Documenti personali · Solo tu'));
      final preview = await peer.get('$path/workspace');
      expect(preview['messages'], hasLength(before.length));
      await own.load();
      // Keep the check scoped to the document generated by this specific member.
      final file = own.index!.files.singleWhere(
        (f) =>
            f['origin_workspace_id'] == id &&
            f['filename'].toString().endsWith('.md'),
      );
      await expectLater(
        peer.getBytes(own.filePath(file)),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
      );
      await tap(find.text('Condividi in $name'));
      await visible(find.text('Condiviso in $name'));
      final others = LibraryCollection(
        peer,
        const DeviceDraftVault(),
        workspace: id,
      );
      await others.load();
      final shared = others.index!.files.single;
      expect(
        await peer.getBytes(others.filePath(shared)),
        await owner.getBytes(own.filePath(file)),
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(editor).controller!.text, isEmpty);
      await t.pumpWidget(
        MaterialApp(
          home: TopicConversationPage(
            api: owner,
            workspaceId: id,
            topicId: topicId,
            vault: const DeviceDraftVault(),
          ),
        ),
      );
      await visible(find.byKey(const Key('workspace-send-menu')));
      const literal = 'Emme è disponibile oggi?';
      await write(find.byType(TextField), literal);
      await tap(find.byKey(const Key('workspace-send-menu')));
      await tap(find.byKey(const Key('workspace-target-assistant')));
      final inactive = await peer.get('$path/workspace');
      expect(
        (inactive['messages'] as List).where((m) => m['content'] == literal),
        isEmpty,
      );
      await tap(find.byKey(const Key('workspace-send-menu')));
      await tap(find.byKey(const Key('workspace-target-group')));
      await tap(find.text('Invia'));
      await visible(find.widgetWithText(ListTile, literal));
      final after = await peer.get('$path/workspace');
      final delivered = (after['messages'] as List).singleWhere(
        (m) => m['content'] == literal,
      );
      expect(
        (after['interpretations'] as List).where(
          (m) => m['source_id'] == delivered['id'],
        ),
        isEmpty,
      );
      expect(
        (after['messages'] as List).where((m) => m['content'] == prompt),
        isEmpty,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    },
  );
}
