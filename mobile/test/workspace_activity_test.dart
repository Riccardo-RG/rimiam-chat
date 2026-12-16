import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/workspace_activity.dart';
import '../lib/workspace_governance.dart';
import '../lib/topic_conversation.dart';
import '../lib/api.dart';
import 'chat_send_helper.dart';
import 'chat_keyboard_helper.dart';
import 'assistant_settings_test.dart' show config;
import 'workspace_governance_test.dart' show Api, Vault;

class ActivityApi extends Api {
  final settings = config('space');
  final documents = <GroupRecord>[];
  bool loseRequest = false;
  final receipts = <String, GroupRecord>{};
  @override
  Future<GroupRecord> get(String path) async {
    if (path == '/api/v1/assistant-settings?workspaceId=space') return settings;
    if (path.contains('/receipts/')) {
      return receipts[path.split('/').last] ??
          (throw const ApiError(404, 'RECEIPT_NOT_FOUND'));
    }
    if (path.endsWith('/workspace')) {
      final snap = await super.get(path);
      return {
        ...snap,
        'workspace': {...snap['workspace'] as GroupRecord, 'name': 'Progetto'},
        'messages': [
          {
            'id': 'source',
            'sequence': 10,
            'author_name': 'Ada',
            'content': 'Controlliamo le date',
            'created_at': '2026-11-26',
          },
        ],
        'questions': [
          {
            'id': 'question',
            'version': 2,
            'status': 'answered',
            'source_id': 'source',
            'content': 'Quale giorno?',
            'answer_information_id': 'ref',
            'answer_information_version': 1,
          },
        ],
      };
    }
    if (path.contains('/attention?'))
      return {
        'workstreams': [
          {
            'id': 't',
            'title': 'Materiali',
            'state': 'active',
            'description': '',
            'version': version,
            'history': [],
            'sources': [],
          },
          {
            'id': 'old',
            'title': 'Edizione estiva',
            'state': 'archived',
            'description': '',
            'version': 3,
            'history': [],
            'sources': [],
          },
        ],
      };
    if (path.contains('/activity?')) return {'events': [], 'next': null};
    if (path.contains('/history?')) {
      final q = Uri.parse(path).queryParameters;
      expect(q['workstreamId'], isIn(['t', 'old']));
      expect(q['through'], '10');
      return {
        'through': 10,
        'nextBefore': 10,
        'hasMore': false,
        'messages': [
          {
            'id': 'source',
            'sequence': 10,
            'authorName': 'Ada',
            'content': 'Controlliamo le date',
          },
        ],
      };
    }
    return super.get(path);
  }

  @override
  Future<GroupRecord> post(String path, GroupRecord payload) async {
    if (path == '/api/v1/workspaces/space/consultation') {
      documents.add(payload);
      return {
        'id': payload['id'],
        'kind': 'document',
        'answer': '# Piano',
        'documentWorkspaceId': 'archive',
        'documentSourceId': 'saved-file',
      };
    }
    posts.add(payload);
    if (loseRequest) {
      loseRequest = false;
      throw const SocketException('Offline');
    }
    final response = receipts[payload['commandId']] = <String, dynamic>{
      'commandId': payload['commandId'],
      'status': 'committed',
      'result': <String, dynamic>{},
    };
    if (loseResponse) {
      loseResponse = false;
      throw const SocketException('Risposta persa');
    }
    return response;
  }
}

Future<void> open(
  WidgetTester t,
  ActivityApi api, {
  required bool questions,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: WorkspaceActivityScreen(
        api: api,
        workspaceId: 'space',
        workspaceName: 'Progetto',
        questions: questions,
        vault: Vault(),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  Future<void> topic(WidgetTester t, ActivityApi api, Vault vault) async {
    await t.pumpWidget(
      MaterialApp(
        home: TopicConversationPage(
          api: api,
          workspaceId: 'space',
          topicId: 't',
          vault: vault,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final (width, height, keyboard, scale) in writingViewports) {
    testWidgets('short viewport topic $width × $height with keyboard', (
      t,
    ) async {
      final api = ActivityApi();
      addTearDown(api.close);
      await openWritingChat(
        t,
        Size(width, height),
        scale,
        TopicConversationPage(
          api: api,
          workspaceId: 'space',
          topicId: 't',
          vault: Vault(),
        ),
      );
      final editor = find.byType(TextField);
      await t.enterText(editor, 'Prima riga\nSeconda riga');
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      for (final target in [sendButton, sendChoices, editor]) {
        checkWritingTarget(t, target, height - keyboard);
      }
      await t.tap(sendButton);
      await t.pumpAndSettle();
      expect(
        api.posts.single['command']['content'],
        'Prima riga\nSeconda riga',
      );
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'topic assistant only selects, persists, and sends once on confirmation',
    (t) async {
      final api = ActivityApi();
      addTearDown(api.close);
      final vault = Vault();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(t.view.reset);
      await topic(t, api, vault);
      await t.enterText(find.byType(TextField), 'Quali date?');
      await chooseSendMode(t, involve: true);
      expect(api.posts, isEmpty);
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await topic(t, api, vault);
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      await t.tap(sendButton);
      await t.pumpAndSettle();
      expect(api.posts.single['command'], {
        'type': 'message.send',
        'content': '@Emme Quali date?',
        'workstreamFocus': {'workstreamId': 't', 'version': 2},
      });
      expect(find.text('Invia'), findsOneWidget);
      expect(vault.entries, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a changed topic needs fresh confirmation, the custom address is not duplicated',
    (t) async {
      final api = ActivityApi()..settings['displayName'] = 'Luna';
      addTearDown(api.close);
      final vault = Vault();
      await topic(t, api, vault);
      await chooseSendMode(t, involve: true);
      const text = 'Ciao @Luna, nuova data?';
      await t.enterText(find.byType(TextField), text);
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      api.version = 3;
      await topic(t, api, vault);
      expect(t.widget<TextButton>(sendButton).onPressed, isNull);
      expect(api.posts, isEmpty);
      await t.tap(find.text('Usa la versione 3 dell’argomento'));
      await t.pumpAndSettle();
      await t.tap(sendButton);
      await t.pumpAndSettle();
      expect(api.posts.single['command'], {
        'type': 'message.send',
        'content': text,
        'workstreamFocus': {'workstreamId': 't', 'version': 3},
      });
    },
  );

  testWidgets(
    'unconfigured AI does not send a topic message without an explicit group choice',
    (t) async {
      final api = ActivityApi()..settings['needsReconfirmation'] = true;
      addTearDown(api.close);
      await topic(t, api, Vault());
      await t.enterText(find.byType(TextField), 'Ciao Emme');
      await t.pumpAndSettle();
      await t.tap(sendButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Scrivi al gruppo'));
      await t.pumpAndSettle();
      expect(api.posts, isEmpty);
      await t.tap(sendButton);
      await t.pumpAndSettle();
      expect(api.posts.single['command']['type'], 'message.sendGroup');
    },
  );

  for (final lostReceipt in [true, false]) {
    testWidgets(
      'topic group recipient survives device restart and retry (receipt lost $lostReceipt)',
      (t) async {
        final api = ActivityApi()..settings['displayName'] = 'Luna';
        addTearDown(api.close);
        final vault = Vault();
        await topic(t, api, vault);
        const text = 'Ciao @Luna, mi aiuti?';
        await t.enterText(find.byType(TextField), text);
        await t.pumpAndSettle();
        expect(find.text('Coinvolgi Luna'), findsOneWidget);
        await chooseSendMode(t, involve: false);
        expect(api.posts, isEmpty);
        await t.pumpWidget(const SizedBox());
        await topic(t, api, vault);
        expect(
          find.text('Il messaggio va al gruppo senza chiamare Luna.'),
          findsOneWidget,
        );
        api.loseResponse = lostReceipt;
        api.loseRequest = !lostReceipt;
        await t.tap(sendButton);
        await t.pumpAndSettle();
        expect(api.posts.single['command'], {
          'type': 'message.sendGroup',
          'content': text,
          'workstreamFocus': {'workstreamId': 't', 'version': 2},
        });
        await t.pumpWidget(const SizedBox());
        await topic(t, api, vault);
        expect(find.text('Invia'), findsNothing);
        expect(find.text('Invio da verificare.'), findsOneWidget);
        expect(api.posts, hasLength(1));
        await t.tap(find.text('Verifica e riprova'));
        await t.pumpAndSettle();
        expect(api.posts, hasLength(lostReceipt ? 1 : 2));
        expect(api.posts.first, api.posts.last);
        expect(vault.entries, isEmpty);
      },
    );
  }

  testWidgets(
    'document in a topic also goes to private preview and never silently falls back to chat',
    (t) async {
      final api = ActivityApi()..settings['displayName'] = 'Luna';
      addTearDown(api.close);
      final vault = Vault();
      await topic(t, api, vault);
      await t.enterText(
        find.byType(TextField),
        'Hi Luna, create a markdown file',
      );
      await t.pumpAndSettle();
      expect(find.textContaining('anteprima privata.'), findsOneWidget);
      await t.tap(find.byTooltip('Prepara anteprima'));
      await t.pumpAndSettle();
      expect(api.posts, isEmpty);
      expect(api.documents.single['question'], 'create a markdown file');
      expect(
        find.text('Salvato in Documenti personali · Solo tu'),
        findsOneWidget,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'questions retain the exact source and only publish on confirmation',
    (t) async {
      final api = ActivityApi();
      await open(t, api, questions: true);
      await t.tap(find.text('Nuova domanda'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ada · Controlliamo le date'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Quale data fissiamo?');
      await t.pump();
      expect(api.posts, isEmpty);
      await t.tap(find.text('Registra domanda'));
      await t.pumpAndSettle();
      expect(api.posts.single['command'], {
        'type': 'question.open',
        'sourceId': 'source',
        'content': 'Quale data fissiamo?',
      });
      await t.tap(find.text('Con risposta'));
      await t.pumpAndSettle();
      await t.tap(find.text('Quale giorno?'));
      await t.pumpAndSettle();
      expect(find.text('Risposta collegata · v1'), findsOneWidget);
    },
  );

  testWidgets('reader can inspect archived topics and cannot modify them', (
    t,
  ) async {
    final api = ActivityApi()..contributor = false;
    await open(t, api, questions: false);
    expect(find.text('Nuovo argomento'), findsNothing);
    expect(find.text('Edizione estiva'), findsNothing);
    await t.tap(find.text('Includi conclusi e archiviati'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edizione estiva'));
    await t.pumpAndSettle();
    expect(find.text('Ripristina'), findsNothing);
    expect(find.text('Fonti e cronologia'), findsOneWidget);
    expect(api.posts, isEmpty);
  });

  testWidgets('topic archive confirms and preserves the inspected version', (
    t,
  ) async {
    final api = ActivityApi();
    await open(t, api, questions: false);
    await t.tap(find.text('Materiali'));
    await t.pumpAndSettle();
    await t.tap(find.text('Archivia'));
    await t.pumpAndSettle();
    expect(api.posts, isEmpty);
    await t.tap(find.widgetWithText(FilledButton, 'Archivia'));
    await t.pumpAndSettle();
    expect(api.posts.single['command'], {
      'type': 'workstream.transition',
      'workstreamId': 't',
      'expectedVersion': 2,
      'action': 'archive',
    });
  });

  testWidgets(
    'topic history opens by scope and sending retains its inspected version',
    (t) async {
      final api = ActivityApi();
      await open(t, api, questions: false);
      await t.tap(find.text('Materiali'));
      await t.pumpAndSettle();
      await t.tap(find.text('Conversazione sull’argomento'));
      await t.pumpAndSettle();
      expect(find.text('Controlliamo le date'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'La data va bene.');
      await t.pumpAndSettle();
      await t.tap(find.text('Invia'));
      await t.pumpAndSettle();
      final sent = api.posts.single['command'];
      expect(sent['workstreamFocus'], {'workstreamId': 't', 'version': 2});
      expect(sent['content'], 'La data va bene.');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );
}
