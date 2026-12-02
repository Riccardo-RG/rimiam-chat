// Entry point for the generated host's integration_test runner.
// The loopback native fixture supplies both test accounts and the shared space.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/direct_conversation.dart';
import '../lib/direct_view.dart';
import '../lib/journey.dart';

void main() {
  testWidgets(
    'group and direct deletion from the phone also redacts the reply seen by the peer',
    (t) async {
      final server = Uri.http(
        Platform.isAndroid ? '10.0.2.2:3102' : '127.0.0.1:3102',
      );
      final author = RimiamApi(server), peer = RimiamApi(server);
      addTearDown(() async {
        for (final api in [author, peer]) {
          try {
            if (api.actorId.isNotEmpty) await api.logout();
          } finally {
            api.close();
          }
        }
      });
      await author.login('native-ios@example.test', 'Native-test-only-2026!');
      await peer.login('native-android@example.test', 'Native-test-only-2026!');

      Future<void> tap(Finder target) async {
        final until = DateTime.now().add(const Duration(seconds: 15));
        while (target.evaluate().isEmpty && DateTime.now().isBefore(until)) {
          await t.pump(const Duration(milliseconds: 100));
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        expect(
          target,
          findsOneWidget,
          reason:
              'Visible text: ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).whereType<String>().take(25).join(' · ')}',
        );
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
      }

      Future<void> remove(
        String id,
        String destination,
        String original,
      ) async {
        await tap(find.byKey(ValueKey('message-actions-$id')));
        await tap(find.text('Elimina per tutti'));
        expect(find.textContaining(destination), findsOneWidget);
        await tap(find.widgetWithText(FilledButton, 'Elimina per tutti'));
        final until = DateTime.now().add(const Duration(seconds: 15));
        while (find.textContaining(original).evaluate().isNotEmpty &&
            DateTime.now().isBefore(until)) {
          await t.pump(const Duration(milliseconds: 100));
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        expect(find.textContaining(original), findsNothing);
        expect(find.text('Messaggio eliminato'), findsWidgets);
      }

      const name = 'Native shared verification';
      final space =
          ((await author.get('/api/v1/workspaces'))['workspaces'] as List)
                  .singleWhere((s) => s['name'] == name)['id']
              as String;
      final path = '/api/v1/workspaces/$space';
      Future<String> group(
        RimiamApi who,
        String content, {
        String? quote,
      }) async {
        final receipt = await who.post('$path/commands', {
          'expectedActorId': who.actorId,
          'commandId': who.newId(),
          'command': {
            'type': 'message.send',
            'content': content,
            if (quote != null) 'quoteMessageId': quote,
          },
        });
        return receipt['result']['messageId'] as String;
      }

      final tag = author.newId().substring(0, 8);
      final groupText = 'Eliminazione di prova gruppo $tag';
      final groupId = await group(author, groupText);
      final groupReply = await group(
        peer,
        'Risposta gruppo $tag',
        quote: groupId,
      );
      await t.pumpWidget(
        MaterialApp(
          home: WorkspaceJourney(
            api: author,
            workspaceId: space,
            workspaceName: name,
            initialMessageId: groupId,
          ),
        ),
      );
      await remove(groupId, 'nello spazio «$name»', groupText);
      final sharedRows =
          (await peer.get('$path/workspace'))['messages'] as List;
      final sharedOriginal = sharedRows.singleWhere((m) => m['id'] == groupId);
      expect(sharedOriginal['deleted'], true);
      expect(sharedOriginal['content'], '');
      expect(
        sharedRows.singleWhere((m) => m['id'] == groupReply)['quoteMessageId'],
        groupId,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();

      final chat =
          (await author.post('/api/v1/direct-chats', {
                'expectedActorId': author.actorId,
                'contactId': peer.actorId,
              }))['id']
              as String;
      final directId = author.newId(),
          replyId = peer.newId(),
          directText = 'Eliminazione di prova privata $tag';
      await author.post(directPath(chat), {
        'type': 'send',
        'expectedActorId': author.actorId,
        'id': directId,
        'text': directText,
      });
      await peer.post(directPath(chat), {
        'type': 'send',
        'expectedActorId': peer.actorId,
        'id': replyId,
        'text': 'Risposta privata $tag',
        'quoteId': directId,
      });
      final initial = await readDirect(author, chat, author.actorId);
      final peerName = initial['peer']['name'] as String;
      // Reopen at this test's own message, even when the fixture already has
      // an unread peer reply or a saved anchor from a preceding device run.
      await author.post(directPath(chat), {
        'type': 'read',
        'expectedActorId': author.actorId,
        'seen': <String>[],
        'anchor': {
          'id': directId,
          'offset': 0,
          'atBottom': false,
          'expectedVersion': initial['reading']['cursorVersion'],
        },
      });
      await t.pumpWidget(
        MaterialApp(
          home: DirectConversation(api: author, id: chat, name: peerName),
        ),
      );
      await remove(directId, 'nella chat con $peerName', directText);
      final privateRows =
          (await readDirect(peer, chat, peer.actorId))['messages'] as List;
      final privateOriginal = privateRows.singleWhere(
        (m) => m['id'] == directId,
      );
      final privateReply = privateRows.singleWhere((m) => m['id'] == replyId);
      expect(privateOriginal['deleted'], true);
      expect(privateOriginal['text'], '');
      expect(privateReply['quoteDeleted'], true);
      expect(privateReply['text'], 'Risposta privata $tag');
      await t.pumpWidget(const SizedBox());
    },
  );
}
