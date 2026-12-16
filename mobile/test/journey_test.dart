import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/api.dart';
import '../lib/account_guide.dart';
import '../lib/assistant_settings.dart';
import '../lib/workspace_direction.dart';
import '../lib/chat_journal.dart';
import '../lib/chat_mentions.dart';
import '../lib/file_library.dart';
import '../lib/journey.dart';
import '../lib/chat_message_layout.dart';
import '../lib/participant_profile.dart';
import '../lib/ui_language.dart';
import 'chat_send_helper.dart';
import 'chat_keyboard_helper.dart';
import 'assistant_settings_test.dart' show config;

class _Vault implements DraftVault {
  final items = <String, String>{};
  int reads = 0;
  bool failWrites = false;
  @override
  Future<String?> read(String key) async {
    reads++;
    return items[key];
  }

  @override
  Future<void> replace(String key, String? value) async {
    if (failWrites) throw StateError('Archivio bloccato');
    if (value == null) {
      items.remove(key);
    } else {
      items[key] = value;
    }
  }
}

class _TestApi extends RimiamApi {
  _TestApi({
    this.writable = true,
    String actor = 'reader',
    String origin = 'http://localhost',
    _Vault? vault,
  }) : store = vault ?? _Vault(),
       super(Uri.parse(origin)) {
    actorId = actor;
  }
  final _Vault store;
  bool writable;
  bool personal = false;
  bool guideDismissed = true;
  bool denied = false;
  final submissions = <Map<String, dynamic>>[];
  final receipts = <String, Map<String, dynamic>>{};
  final rows = <Map<String, dynamic>>[];
  final sources = <Map<String, dynamic>>[];
  final milestones = <Map<String, dynamic>>[];
  final handoffHistory = <Map<String, dynamic>>[];
  final recentHandoffs = <Map<String, dynamic>>[];
  final references = <String, Map<String, dynamic>>{};
  final otherMembers = <Map<String, dynamic>>[];
  final requested = <String>{};
  bool includeReading = false;
  final readings = <Map<String, dynamic>>[];
  int ids = 0, checks = 0, externalChanges = 0;
  bool loseResponse = false, loseRequest = false;
  int photoReads = 0;
  Map<String, dynamic> settings = config('work');
  bool settingsFailed = false;
  Completer<void>? pause;
  @override
  String newId() => 'command-${++ids}';
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (denied) throw const ApiError(403, 'WORKSPACE_ACCESS_REQUIRED');
    if (path == '/api/v1/account-guide')
      return {'actorId': actorId, 'dismissed': guideDismissed};
    if (path.endsWith('/project')) return <String, dynamic>{};
    if (path.startsWith('/api/v1/assistant-settings')) {
      if (settingsFailed) throw const SocketException('Offline');
      return settings;
    }
    if (path == '/api/v1/workspaces/work/diary') {
      return {
        'entries': [],
        'next': null,
        'canWrite': writable,
        'linked': false,
        'version': 0,
      };
    }
    if (path.startsWith('/api/v1/identity-photos?')) {
      photoReads++;
      return {'actor': actorId, 'members': <String, dynamic>{}};
    }
    if (path.endsWith('/workspace')) {
      return {
        'workspace': {
          'id': path.split('/')[4],
          'name': 'Laboratorio',
          'personal': personal,
          'revision': rows.length + 1 + externalChanges,
          'assistant_settings_revision': settings['revision'],
        },
        'members': [
          {'user_id': actorId, 'active': true, 'contributes': writable},
          ...otherMembers,
        ],
        'messages': rows,
        'handoffs': recentHandoffs,
        'sources': sources,
        'interpretations': readings,
        if (includeReading)
          'reading': {
            'admission': 1,
            'cursorVersion': 0,
            'anchorId': null,
            'anchorOffset': 0,
            'unreadIds': <String>[],
            'mentionIds': <String>[],
            'requestIds': requested.toList(),
          },
      };
    }
    if (path.contains('/changes?'))
      return {'headRevision': rows.length + 1 + externalChanges};
    if (path.contains('/milestones?')) return {'items': milestones};
    if (path.contains('/handoffs?')) {
      final source = Uri.parse(path).queryParameters['sourceId'];
      return {
        'handoffs': handoffHistory
            .where(
              (h) => h['sourceMessageId'] == source || h['sourceId'] == source,
            )
            .toList(),
      };
    }
    if (path.contains('/reference?')) {
      final ref = Uri.parse(path).queryParameters;
      return references["${ref['kind']}/${ref['id']}/${ref['version']}"] ??
          (throw const ApiError(404, 'REFERENCE_NOT_FOUND'));
    }
    if (path.contains('/profiles/')) {
      final id = path.split('/').last;
      return {'id': id, 'email': '$id@example.test'};
    }
    if (path.contains('/receipts/')) {
      checks++;
      return receipts[path.split('/').last] ??
          (throw const ApiError(404, 'RECEIPT_NOT_FOUND'));
    }
    throw StateError('GET inattesa: $path');
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (path == '/api/v1/account-guide') {
      guideDismissed = true;
      return {'actorId': actorId, 'dismissed': true};
    }
    if (path.endsWith('/reading')) return {'cursorVersion': 1};
    // Platform callbacks in the live test binding can run outside the test
    // zone. Keep the path check independent of the test runner's expect().
    if (path != '/api/v1/workspaces/work/commands') {
      throw StateError('POST inattesa: $path');
    }
    submissions.add(body);
    await pause?.future;
    if (loseRequest) {
      loseRequest = false;
      throw const SocketException('Offline');
    }
    final id = body['commandId'] as String;
    final result = receipts.putIfAbsent(id, () {
      final command = body['command'];
      if (command['type'] == 'message.delete') {
        expect(command['confirmed'], true);
        final m = rows.singleWhere((r) => r['id'] == command['messageId']);
        expect(m['author_id'], actorId);
        m['deleted'] = true;
        m['content'] = '';
        return {
          'commandId': id,
          'status': 'committed',
          'result': <String, dynamic>{},
        };
      }
      if (command['type'] == 'conversation.requestAnswer' ||
          command['type'] == 'conversation.answered') {
        if (command['type'] == 'conversation.answered')
          requested.remove(command['messageId']);
        return {
          'commandId': id,
          'status': 'committed',
          'result': <String, dynamic>{},
        };
      }
      if (body['command']['type'] == 'interpretation.retry') {
        readings.singleWhere(
          (r) => r['id'] == body['command']['interpretationId'],
        )['status'] = 'queued';
        return {
          'commandId': id,
          'status': 'committed',
          'result': <String, dynamic>{},
        };
      }
      rows.add({
        'id': 'msg-$id',
        'author_name': 'Ada',
        'actor_kind': 'human',
        'content': body['command']['content'],
        'sequence': rows.length + 1,
        'created_at': '2026-11-26T12:00:00Z',
      });
      return {
        'commandId': id,
        'status': 'committed',
        'result': {'sourceId': 'msg-$id'},
      };
    });
    if (loseResponse) {
      loseResponse = false;
      throw const SocketException('Conferma persa');
    }
    return result;
  }
}

class _DocumentApi extends _TestApi {
  final documents = <Map<String, dynamic>>[];
  final copies = <Map<String, dynamic>>[];
  bool losePreview = false;

  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path.startsWith('/api/v1/workspaces/archive/diary?entry=')) {
      return {'canWrite': true, 'linked': false, 'version': 0, 'entries': []};
    }
    if (path == '/api/v1/workspaces/archive/workspace') {
      return {
        'workspace': {'id': 'archive', 'personal': true},
        'members': [
          {'user_id': actorId, 'active': true, 'contributes': true},
        ],
        'sources': [
          {'id': 'saved-file', 'kind': 'document', 'filename': 'Piano.md'},
        ],
        'libraryDestinations': [
          {'id': 'work', 'name': 'Laboratorio'},
        ],
      };
    }
    return super.get(path);
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (path == '/api/v1/personal-space') return {'id': 'archive'};
    if (path == '/api/v1/workspaces/archive/diary') {
      return {'id': body['id'], 'linked': false, 'version': 1};
    }
    if (path == '/api/v1/workspaces/work/consultation') {
      documents.add({...body});
      if (losePreview) {
        losePreview = false;
        throw const SocketException('Conferma persa');
      }
      return {
        'id': body['id'],
        'kind': 'document',
        'answer': '# Piano',
        'documentWorkspaceId': 'archive',
        'documentSourceId': 'saved-file',
      };
    }
    if (path == '/api/v1/workspaces/archive/commands') {
      copies.add(body);
      return {'commandId': body['commandId'], 'status': 'committed'};
    }
    return super.post(path, body);
  }
}

// Same scoped routes as the server. The archive only becomes visible in the
// next workspace snapshot, after the exact source has been inspected.
class _LinkApi extends _TestApi {
  final topics = <Map<String, dynamic>>[];
  Map<String, dynamic>? older;
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (denied) throw const ApiError(403, 'WORKSPACE_ACCESS_REQUIRED');
    if (path.contains('/attention?')) return {'workstreams': topics};
    if (path.contains('/activity?')) return {'events': [], 'next': null};
    final result = await super.get(path);
    if (path.contains('/reference?') &&
        older != null &&
        result['reference']?['id'] == older?['id']) {
      rows.insert(0, older!);
      older = null;
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (body['command']?['type'] == 'question.open') {
      submissions.add(body);
      return {
        'commandId': body['commandId'],
        'status': 'committed',
        'result': {'questionId': 'saved'},
      };
    }
    return super.post(path, body);
  }
}

Map<String, dynamic> _historyRow(
  int i,
  String author,
  String text, {
  String kind = 'human',
}) => {
  'id': 'old$i',
  'author_id': 'person$i',
  'author_name': author,
  'sequence': i,
  'content': text,
  'actor_kind': kind,
  'created_at': '2026-11-26T12:00:00Z',
};

void main() {
  test('a question about a specific file version and its timezone are frozen for explicit retry', () async {
    final api = _TestApi()..loseRequest = true;
    addTearDown(api.close);
    ChatJournal journal() => ChatJournal(
      vault: api.store,
      origin: api.origin,
      actor: api.actorId,
      workspace: 'work',
    );
    final first = journal();
    await first.open();
    first.askAboutFile((sourceId: 'preventivo-v2', filename: 'Preventivo.pdf'));
    first.edit('Qual è il totale?');
    await first.saveAgain();
    final reopened = journal();
    await reopened.open();
    expect(reopened.fileReference?.filename, 'Preventivo.pdf');
    expect(reopened.askAssistant, isTrue);
    expect(api.submissions, isEmpty);
    await expectLater(
      reopened.submit(api, mayPost: () => true, timeZone: 'Europe/Rome'),
      throwsA(isA<SocketException>()),
    );
    final restarted = journal();
    await restarted.open();
    await restarted.submit(api, mayPost: () => true, timeZone: 'Asia/Tokyo');
    expect(api.submissions.last, api.submissions.first);
    expect(api.submissions.last['command'], {
      'type': 'message.send',
      'content': '@Emme Qual è il totale?',
      'clientTimeZone': 'Europe/Rome',
      'reference': {'kind': 'source', 'id': 'preventivo-v2', 'version': 1},
    });
    expect(restarted.fileReference, isNull);
    expect(api.rows, hasLength(1));
  });
  Future<void> open(
    WidgetTester tester,
    _TestApi api, {
    String workspace = 'work',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspaceJourney(
          api: api,
          vault: api.store,
          workspaceId: workspace,
          workspaceName: 'Laboratorio',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final writable in [false, true]) {
    testWidgets(
      'a swipe can only prepare an authorized quote (write access $writable)',
      (t) async {
        final api = _TestApi(writable: writable)
          ..rows.add(_historyRow(1, 'Matteo', 'Ti va venerdì?'));
        addTearDown(api.close);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        await open(t, api);
        final input = find.byKey(const Key('workspace-composer'));
        if (writable) {
          await t.enterText(input, 'Bozza');
          await t.pumpAndSettle();
        }
        final message = find.text('Ti va venerdì?');
        final quote = find.text('Matteo · Ti va venerdì?');
        await t.drag(message, const Offset(32, 0));
        await t.pumpAndSettle();
        expect(quote, findsNothing);
        await t.drag(message, const Offset(110, 0));
        await t.pumpAndSettle();
        expect(quote, writable ? findsOneWidget : findsNothing);
        if (writable)
          expect(t.widget<TextField>(input).controller!.text, 'Bozza');
        expect(api.submissions, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'a swipe never turns a private document preview into a group send',
    (t) async {
      final api = _DocumentApi()
        ..rows.add(_historyRow(1, 'Matteo', 'Scadenze'));
      addTearDown(api.close);
      await open(t, api);
      const text = 'crea un documento di prova';
      await t.enterText(find.byKey(const Key('workspace-composer')), text);
      await chooseSendMode(t, involve: true);
      final preview = find.byTooltip('Prepara anteprima');
      expect(preview, findsOneWidget);
      await t.drag(find.text('Scadenze'), const Offset(110, 0));
      await t.pumpAndSettle();
      expect(preview, findsOneWidget);
      await t.tap(find.byTooltip('Azioni sul messaggio di Matteo'));
      await t.pumpAndSettle();
      for (final label in ['Rispondi', 'Coinvolgi Emme']) {
        expect(
          t.widget<ListTile>(find.widgetWithText(ListTile, label)).enabled,
          isFalse,
        );
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(find.byTooltip('Rimuovi citazione'), findsNothing);
      expect(api.documents, isEmpty);
      await t.tap(preview);
      await t.pumpAndSettle();
      expect(api.documents.single['question'], text);
      expect(api.submissions, isEmpty);
      expect(api.copies, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final involve in [true, false]) {
    testWidgets(
      'a swipe keeps the explicit recipient and adds only an ordinary quote (Emme $involve)',
      (t) async {
        final api = _TestApi()
          ..rows.addAll([
            _historyRow(1, 'Matteo', 'Scadenze'),
            _historyRow(2, 'Giulia', 'Budget'),
          ]);
        addTearDown(api.close);
        await open(t, api);
        final text = involve ? 'Quali date?' : '@Emme lo scriveva qui';
        await t.enterText(find.byKey(const Key('workspace-composer')), text);
        await chooseSendMode(t, involve: involve);
        await t.drag(find.text('Scadenze'), const Offset(110, 0));
        await t.pumpAndSettle();
        expect(find.text('Matteo · Scadenze'), findsOneWidget);
        await t.drag(find.text('Budget'), const Offset(110, 0));
        await t.pumpAndSettle();
        expect(find.text('Matteo · Scadenze'), findsOneWidget);
        expect(
          find.text('Coinvolgi Emme'),
          involve ? findsOneWidget : findsNothing,
        );
        expect(api.submissions, isEmpty);
        await t.tap(sendButton);
        await t.pumpAndSettle();
        expect(api.submissions.single['command'], {
          'type': involve ? 'message.send' : 'message.sendGroup',
          'content': involve ? '@Emme $text' : text,
          'quoteMessageId': 'old1',
        });
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('following a quote briefly marks only the original', (t) async {
    final api = _TestApi()
      ..rows.addAll([
        _historyRow(1, 'Matteo', 'Ti va venerdì?'),
        {..._historyRow(2, 'Giulia', 'Va bene'), 'quoteMessageId': 'old1'},
      ]);
    addTearDown(api.close);
    await open(t, api);
    Color? highlight(String id) =>
        (t
                    .widget<AnimatedContainer>(
                      find.byKey(ValueKey('message-highlight-$id')),
                    )
                    .foregroundDecoration
                as BoxDecoration)
            .color;
    expect(highlight('old1'), isNull);
    await t.tap(find.text('Matteo · Ti va venerdì?'));
    await t.pumpAndSettle();
    expect(highlight('old1'), isNotNull);
    expect(highlight('old2'), isNull);
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(highlight('old1'), isNull);
    expect(api.submissions, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  test('private document grammar strips only a known address, IT and EN', () {
    final assistant = AssistantAddress('Luna');
    for (final prefix in [
      'Ciao @Luna, ',
      'Miriam; ',
      'Hi @Emme: ',
      'RIMIAM ',
      '',
    ]) {
      expect(
        assistant.documentPrompt('${prefix}preparami un documento di prova'),
        'preparami un documento di prova',
      );
      expect(
        assistant.documentPrompt('${prefix}please draft a text file'),
        'please draft a text file',
      );
    }
    for (final ordinary in [
      'Ciao @Luna, crea un documentoXYZ',
      '@Lunari crea un documento',
      'Invia un documento',
      'Why create a document?',
    ]) {
      expect(assistant.documentPrompt(ordinary), isNull);
    }
  });

  testWidgets('saving a diary note does not cover the next composer action', (
    t,
  ) async {
    final api = _DocumentApi()..rows.add(_historyRow(1, 'Anna', 'Messaggio'));
    addTearDown(api.close);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(375, 750);
    addTearDown(t.view.reset);
    await open(t, api);
    await t.tap(find.byKey(const Key('message-actions-old1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Salva nel Diario'));
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextField, 'Testo della nota'),
      'Promemoria',
    );
    await t.pump();
    await t.tap(find.text('Salva nota'));
    await t.pumpAndSettle();
    final confirmation = find.text('Nota salvata nel diario personale.');
    expect(confirmation, findsOneWidget);
    t.view.viewInsets = const FakeViewPadding(bottom: 320);
    await t.enterText(
      find.byKey(const Key('workspace-composer')),
      'Ciao @Emme, crea un documento di prova',
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('Prepara anteprima').hitTestable(), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(confirmation, findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'a custom assistant prepares a private document until explicit sharing',
    (t) async {
      final api = _DocumentApi()..settings['displayName'] = 'Luna';
      addTearDown(api.close);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      await open(t, api);
      final input = find.byKey(const Key('workspace-composer'));
      await t.enterText(input, 'Ciao @Luna, crea');
      await t.pump();
      expect(find.text('Coinvolgi Luna'), findsOneWidget);
      await t.enterText(input, 'Ciao @Luna, crea un documento di prova');
      await t.pump();
      expect(find.textContaining('anteprima privata.'), findsOneWidget);
      expect(find.textContaining('saranno visibili al gruppo.'), findsNothing);
      expect(api.documents, isEmpty);
      await t.tap(find.byTooltip('Prepara anteprima'));
      await t.pumpAndSettle();
      expect(
        find.text('Salvato in Documenti personali · Solo tu'),
        findsOneWidget,
      );
      expect(api.documents.single, {
        'action': 'document',
        'id': 'command-1',
        'expectedActorId': api.actorId,
        'kind': 'document',
        'question': 'crea un documento di prova',
      });
      expect(api.copies, isEmpty);
      expect(api.submissions, isEmpty);
      final share = find.text('Condividi in Laboratorio');
      await t.ensureVisible(share);
      await t.tap(share);
      await t.pumpAndSettle();
      expect(api.copies.single['command'], {
        'type': 'library.copy',
        'sourceId': 'saved-file',
        'destinationId': 'work',
      });
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      expect(api.submissions, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'retry the same document without publishing or overwriting another pending request',
    (t) async {
      final api = _DocumentApi()..losePreview = true;
      addTearDown(api.close);
      await open(t, api);
      final input = find.byKey(const Key('workspace-composer'));
      await t.enterText(input, 'Create a document');
      await chooseSendMode(t, involve: true);
      await t.tap(find.byTooltip('Prepara anteprima'));
      await t.pumpAndSettle();
      expect(api.documents, hasLength(1));
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, 'Create a document');
      await t.enterText(input, 'Write a markdown file');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Prepara anteprima'));
      await t.pumpAndSettle();
      expect(api.documents, hasLength(1));
      expect(
        find.textContaining('La nuova bozza resta in chat.'),
        findsOneWidget,
      );
      await t.tap(find.text('Verifica e riprova'));
      await t.pumpAndSettle();
      expect(api.documents, hasLength(2));
      expect(api.documents.last, api.documents.first);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(input).controller!.text,
        'Write a markdown file',
      );
      expect(api.submissions, isEmpty);
      expect(api.copies, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a namesake, group selection and a quote keep their intended destinations',
    (t) async {
      final api = _DocumentApi()
        ..settings['displayName'] = 'Luna'
        ..otherMembers.add({
          'user_id': 'person',
          'active': true,
          'name': 'Luna Blu',
        })
        ..rows.add(_historyRow(1, 'Luna Blu', 'Dettagli sul lancio'));
      addTearDown(api.close);
      await open(t, api);
      final input = find.byKey(const Key('workspace-composer'));
      await t.enterText(input, '@Luna, crea un documento');
      await t.pumpAndSettle();
      expect(find.byTooltip('Prepara anteprima'), findsNothing);
      await t.tap(find.byTooltip('Invia messaggio al gruppo'));
      await t.pumpAndSettle();
      expect(
        api.submissions.single['command']['content'],
        '@Luna, crea un documento',
      );
      await chooseSendMode(t, involve: false);
      await t.enterText(input, '@Emme, crea un documento');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Invia messaggio al gruppo'));
      await t.pumpAndSettle();
      expect(api.submissions.last['command']['type'], 'message.sendGroup');
      await t.tap(find.byTooltip('Azioni sul messaggio di Luna Blu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Coinvolgi Luna').last);
      await t.pumpAndSettle();
      await t.enterText(input, 'crea un documento');
      await t.pumpAndSettle();
      expect(find.text('Coinvolgi Luna'), findsOneWidget);
      await t.tap(find.byKey(const Key('workspace-send')));
      await t.pumpAndSettle();
      expect(api.submissions.last['command']['quoteMessageId'], 'old1');
      expect(api.documents, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final writable in [true, false]) {
    testWidgets(
      'tutorial apre sezioni reali e termina in Configura Emme (scrittura $writable)',
      (t) async {
        final api = _TestApi(writable: writable)..guideDismissed = false;
        api.settings = config('work', manager: writable);
        addTearDown(api.close);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        await open(t, api);
        Future<void> tapStep(String text) async {
          final control = find.descendant(
            of: find.byType(GuideControls),
            matching: find.text(text),
          );
          await t.ensureVisible(control);
          await t.tap(control);
          await t.pumpAndSettle();
        }

        await t.tap(find.text('Fammi vedere'));
        await t.pumpAndSettle();
        expect(find.text('La chat del tuo spazio'), findsOneWidget);
        await tapStep('Avanti');
        if (writable) {
          expect(find.text('Cerca un comando'), findsOneWidget);
          expect(find.textContaining('/contesto'), findsWidgets);
          await tapStep('Avanti');
        }
        expect(find.byType(WorkspaceDirectionScreen), findsOneWidget);
        await tapStep('Avanti');
        expect(find.byType(FileLibrary), findsOneWidget);
        await tapStep('Indietro');
        expect(find.byType(WorkspaceDirectionScreen), findsOneWidget);
        await tapStep('Avanti');
        await tapStep('Avanti');
        expect(
          t
              .widget<AssistantSettingsScreen>(
                find.byType(AssistantSettingsScreen),
              )
              .workspaceId,
          'work',
        );
        expect(find.text('Laboratorio'), findsOneWidget);
        if (!writable)
          expect(find.textContaining('Solo chi ha creato'), findsOneWidget);
        await tapStep('Fine');
        expect(find.byType(GuideControls), findsNothing);
        expect(find.byType(AssistantSettingsScreen), findsOneWidget);
        expect(api.submissions, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump();
      },
    );
  }

  for (final scenario in const [
    'creator',
    'member',
    'no-options',
    'reconfirm',
    'failed',
  ]) {
    testWidgets('chat di gruppo e guida AI: $scenario', (t) async {
      final api = _TestApi()..settingsFailed = scenario == 'failed';
      final s = api.settings = config('work', manager: scenario != 'member');
      final options = s['connections'] as List;
      for (final c in options) {
        c['configured'] = scenario == 'creator' && c['id'] == 'Atelier';
      }
      s['needsReconfirmation'] = scenario == 'reconfirm';
      await open(t, api);
      final label = switch (scenario) {
        'failed' => 'Verifica connessione AI',
        'reconfirm' => 'AI da confermare',
        _ => 'AI da collegare',
      };
      await t.enterText(find.byType(TextField), 'Aggiornamento per tutti');
      await t.pump();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      final reason = switch (scenario) {
        'creator' => 'Per usarla, scegli',
        'member' => 'Solo chi ha creato',
        'no-options' => 'deve prima abilitare',
        'reconfirm' => 'deve confermarla',
        _ => 'verificare la connessione AI',
      };
      expect(find.textContaining(reason), findsOneWidget);
      expect(
        find.text(
          scenario == 'creator'
              ? 'Scegli modello o agente'
              : 'Apri impostazioni dello spazio',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Chiudi').last);
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Aggiornamento per tutti',
      );
      expect(api.submissions, isEmpty);
      await t.tap(find.byTooltip('Invia messaggio al gruppo'));
      await t.pumpAndSettle();
      expect(
        api.submissions.single['command']['content'],
        'Aggiornamento per tutti',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump();
    });
  }

  testWidgets(
    'AI da collegare resta distinta da Invia a 320 px, con tastiera e testo al 200%',
    (t) async {
      final api = _TestApi();
      api.settings['connections'][0]['configured'] = false;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: WorkspaceJourney(
            api: api,
            vault: api.store,
            workspaceId: 'work',
            workspaceName: 'Laboratorio',
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Ciao gruppo');
      await t.pumpAndSettle();
      final setup = find.widgetWithText(TextButton, 'AI da collegare'),
          send = find.byTooltip('Invia messaggio al gruppo');
      final setupBox = t.getRect(setup),
          sendBox = t.getRect(send),
          editBox = t.getRect(find.byType(TextField));
      expect(setupBox.right, lessThanOrEqualTo(sendBox.left + 1));
      expect(sendBox.width, greaterThanOrEqualTo(44));
      expect(sendBox.bottom, lessThanOrEqualTo(338));
      expect(editBox.width, greaterThan(270));
      expect(
        find.descendant(of: setup, matching: find.byIcon(Icons.link_outlined)),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(api.submissions.single['command']['content'], 'Ciao gruppo');
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets(
    'se la connessione cambia la bozza per Emme resta privata finché scelgo e invio al gruppo',
    (t) async {
      final api = _TestApi();
      await open(t, api);
      await t.enterText(find.byType(TextField), 'Bozza sul preventivo');
      await chooseSendMode(t, involve: true);
      api.settings['connections'][0]['configured'] = false;
      api.settings['revision'] = 3;
      api.rows.add({
        'id': 'later-message',
        'author_name': 'Ada',
        'actor_kind': 'human',
        'content': 'Preventivo ricevuto',
        'sequence': 1,
        'created_at': '2026-11-26T12:00:00Z',
      });
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text('AI da collegare'), findsOneWidget);
      await t.tap(find.byKey(const Key('workspace-send')));
      await t.pumpAndSettle();
      expect(api.submissions, isEmpty);
      await t.tap(find.text('Scrivi al gruppo'));
      await t.pumpAndSettle();
      expect(api.submissions, isEmpty);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Bozza sul preventivo',
      );
      await t.tap(find.byTooltip('Invia messaggio al gruppo'));
      await t.pumpAndSettle();
      expect(
        api.submissions.single['command']['content'],
        'Bozza sul preventivo',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets('dagli strumenti del gruppo si apre il diario dello spazio', (
    t,
  ) async {
    await open(t, _TestApi());
    await t.tap(find.byTooltip('Strumenti dello spazio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Diario dello spazio'));
    await t.pumpAndSettle();
    expect(find.text('Nessuna nota nel diario.'), findsOneWidget);
    expect(
      find.text('Note visibili ai partecipanti dello spazio.'),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });

  testWidgets(
    'compact chat keeps each action and groups consecutive authors between reading intervals',
    (t) async {
      final api = _TestApi();
      addTearDown(api.close);
      await t.binding.setSurfaceSize(const Size(390, 850));
      addTearDown(() => t.binding.setSurfaceSize(null));
      for (final (i, time, author) in [
        (1, '09:00', 'Lina'),
        (2, '09:04', 'Lina'),
        (3, '11:04', 'Lina'),
        (4, '11:06', 'Emme'),
      ]) {
        api.rows.add({
          ..._historyRow(
            i,
            author,
            'Testo $i',
            kind: author == 'Emme' ? 'miriam' : 'human',
          ),
          'author_id': author == 'Lina' ? 'lina' : null,
          'created_at': '2026-11-24T${time}:00Z',
        });
      }
      await open(t, api);
      expect(find.byType(ChatAuthor), findsNWidgets(3));
      expect(find.byTooltip('Azioni sul messaggio di Lina'), findsNWidgets(3));
      expect(find.byType(IdentityAvatar), findsNothing);
      expect(api.photoReads, 0);
      final clock =
          MaterialLocalizations.of(t.element(find.byType(ChatAuthor).first))
              .formatTimeOfDay(
                TimeOfDay.fromDateTime(
                  DateTime.parse('2026-11-24T11:04:00Z').toLocal(),
                ),
              );
      expect(find.text(clock), findsOneWidget);
      await t.binding.setSurfaceSize(const Size(1024, 850));
      await t.pumpAndSettle();
      expect(api.photoReads, 1);
      expect(find.byType(IdentityAvatar), findsNWidgets(2));
      expect(find.byTooltip('Azioni sul messaggio di Lina'), findsNWidgets(3));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group deletion names the space, requires confirmation, and updates the message, its replies and a quoted draft',
    (t) async {
      final api = _TestApi()
        ..rows.addAll([
          {
            ..._historyRow(1, 'Ada', 'Appunto da eliminare'),
            'author_id': 'reader',
            'purpose': 'conversation',
          },
          {
            ..._historyRow(2, 'Matteo', 'Risposta del gruppo'),
            'purpose': 'conversation',
            'quoteMessageId': 'old1',
          },
        ]);
      addTearDown(api.close);
      await open(t, api);
      final mine = find.byTooltip('Azioni sul messaggio di Ada');
      await t.tap(mine);
      await t.pumpAndSettle();
      await t.tap(find.text('Rispondi'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('workspace-composer')),
        'Bozza da conservare',
      );
      Future<void> startDelete() async {
        await t.tap(mine);
        await t.pumpAndSettle();
        await t.tap(find.text('Elimina per tutti'));
        await t.pumpAndSettle();
        expect(
          find.textContaining('nello spazio «Laboratorio»'),
          findsOneWidget,
        );
      }

      await startDelete();
      await t.tap(find.text('Annulla'));
      await t.pumpAndSettle();
      expect(api.submissions, isEmpty);
      expect(find.text('Appunto da eliminare'), findsOneWidget);
      await startDelete();
      await t.tap(find.text('Elimina per tutti'));
      await t.pumpAndSettle();
      expect(api.submissions.single['command'], {
        'type': 'message.delete',
        'messageId': 'old1',
        'confirmed': true,
      });
      expect(find.textContaining('Appunto da eliminare'), findsNothing);
      expect(find.text('Messaggio eliminato'), findsNWidgets(2));
      expect(find.text('Ada · Messaggio eliminato'), findsOneWidget);
      expect(find.text('Risposta del gruppo'), findsOneWidget);
      expect(find.text('Bozza da conservare'), findsOneWidget);
      expect(mine, findsNothing);
      await t.tap(find.byTooltip('Rimuovi citazione'));
      await t.pumpAndSettle();
      expect(find.text('Bozza da conservare'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a group refresh replaces a peer message and references already loaded in the timeline and composer',
    (t) async {
      final api = _TestApi()
        ..rows.addAll([
          {
            ..._historyRow(1, 'Matteo', 'Nota del gruppo'),
            'purpose': 'conversation',
          },
          {..._historyRow(2, 'Ada', 'Ricevuto'), 'quoteMessageId': 'old1'},
        ]);
      addTearDown(api.close);
      await open(t, api);
      await t.tap(find.byTooltip('Azioni sul messaggio di Matteo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Rispondi'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('workspace-composer')),
        'La mia bozza',
      );
      await t.pump();
      api.rows[0] = {...api.rows[0], 'deleted': true, 'content': ''};
      api.externalChanges++;
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.textContaining('Nota del gruppo'), findsNothing);
      expect(find.text('Messaggio eliminato'), findsNWidgets(2));
      expect(find.text('Matteo · Messaggio eliminato'), findsOneWidget);
      expect(find.text('La mia bozza'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a current read-only member can delete an earlier message of their own',
    (t) async {
      final api = _TestApi(writable: false)
        ..rows.add({
          ..._historyRow(1, 'Ada', 'Mio messaggio'),
          'author_id': 'reader',
          'purpose': 'conversation',
        });
      addTearDown(api.close);
      await open(t, api);
      await t.tap(find.byTooltip('Azioni sul messaggio di Ada'));
      await t.pumpAndSettle();
      await t.tap(find.text('Elimina per tutti'));
      await t.pumpAndSettle();
      await t.tap(find.text('Elimina per tutti'));
      await t.pumpAndSettle();
      expect(find.text('Messaggio eliminato'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group deletion stays unavailable for another author, assistant, notices and personal spaces',
    (t) async {
      final api = _TestApi()
        ..rows.addAll([
          {..._historyRow(1, 'Matteo', 'Altrui'), 'purpose': 'conversation'},
          {
            ..._historyRow(2, 'Emme', 'Risposta'),
            'author_id': 'reader',
            'actor_kind': 'miriam',
            'purpose': 'conversation',
          },
          {
            ..._historyRow(3, 'Ada', 'Obiettivo aggiornato'),
            'author_id': 'reader',
            'purpose': 'goal_event',
          },
        ]);
      addTearDown(api.close);
      await open(t, api);
      Future<void> noDelete(String name) async {
        await t.tap(find.byTooltip('Azioni sul messaggio di $name'));
        await t.pumpAndSettle();
        expect(find.text('Elimina per tutti'), findsNothing);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }

      for (final name in ['Matteo', 'Emme', 'Ada']) {
        await noDelete(name);
      }
      await t.pumpWidget(const SizedBox());
      api.personal = true;
      api.rows.singleWhere((m) => m['author_name'] == 'Ada')['purpose'] =
          'conversation';
      await open(t, api);
      await noDelete('Ada');
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(390, 844), const Size(1024, 800)]) {
    testWidgets(
      'opening a question from a message keeps the exact source, allows changing it and never submits automatically at ${size.width}',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final api = _LinkApi()
          ..rows.addAll([
            _historyRow(1, 'Ada', 'Il primo input'),
            _historyRow(2, 'Matteo', 'Il secondo input'),
          ]);
        addTearDown(api.close);
        await open(t, api);
        await t.tap(find.byTooltip('Azioni sul messaggio di Ada'));
        await t.pumpAndSettle();
        await t.tap(find.text('Apri una domanda'));
        await t.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        Finder inside(Finder matching) =>
            find.descendant(of: dialog, matching: matching);
        expect(inside(find.text('Ada · Il primo input')), findsOneWidget);
        final questionField = inside(
          find.widgetWithText(TextField, 'Cosa resta da chiarire?'),
        );
        await t.enterText(questionField, 'Quando partiamo?');
        await t.pump();
        expect(api.submissions, isEmpty);
        await t.tap(find.text('Cambia fonte'));
        await t.pumpAndSettle();
        await t.tap(find.text('Matteo · Il secondo input'));
        await t.pumpAndSettle();
        expect(inside(find.text('Matteo · Il secondo input')), findsOneWidget);
        expect(inside(find.text('Ada · Il primo input')), findsNothing);
        expect(api.submissions, isEmpty);
        await t.tap(inside(find.text('Registra domanda')));
        await t.pumpAndSettle();
        expect(api.submissions.single['command'], {
          'type': 'question.open',
          'sourceId': 'old2',
          'content': 'Quando partiamo?',
        });
      },
    );
  }
  testWidgets(
    'a generic versioned reference and the topic created by a chat operation open the precise records',
    (t) async {
      final api = _LinkApi();
      addTearDown(api.close);
      api.rows.add({
        ..._historyRow(1, 'Emme', 'Argomento pronto', kind: 'miriam'),
        'operationResult': {
          'outcome': 'created',
          'workstreamId': 'topic',
          'workstreamVersion': 1,
          'title': 'Materiali',
        },
        'reference': {'kind': 'goal', 'id': 'goal', 'version': 2},
      });
      api.topics.addAll([
        {
          'id': 'other',
          'state': 'active',
          'title': 'Altro',
          'description': '',
          'version': 1,
          'sources': [],
          'history': [],
        },
        {
          'id': 'topic',
          'state': 'archived',
          'title': 'Materiali',
          'description': 'La scheda giusta',
          'version': 2,
          'sources': [],
          'history': [],
        },
      ]);
      api.references['goal/goal/2'] = {
        'reference': {'kind': 'goal', 'id': 'goal', 'version': 2},
        'title': 'Obiettivo storico',
        'content': 'Versione richiesta',
        'current': false,
        'sourceIds': [],
      };
      await open(t, api);
      await t.tap(find.text('Vedi riferimento'));
      await t.pumpAndSettle();
      expect(find.text('Versione richiesta'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Apri argomento · Materiali'));
      await t.pumpAndSettle();
      expect(find.text('La scheda giusta'), findsOneWidget);
      expect(find.text('Altro'), findsNothing);
      expect(api.submissions, isEmpty);
    },
  );
  testWidgets(
    'a citation absent from the local index opens its authorized reference and jumps to an offscreen original in a long timeline',
    (t) async {
      final api = _LinkApi()..writable = false;
      addTearDown(api.close);
      api.older = _historyRow(1, 'Ada', 'Il messaggio di partenza');
      for (var i = 2; i <= 80; i++)
        api.rows.add(_historyRow(i, 'Matteo', 'Aggiornamento $i'));
      api.rows.add({
        ..._historyRow(81, 'Emme', 'Trovata la fonte', kind: 'miriam'),
        'citation_source_ids': ['old1'],
      });
      api.references['source/old1/1'] = {
        'reference': {'kind': 'source', 'id': 'old1', 'version': 1},
        'title': 'Messaggio condiviso',
        'content': 'Il messaggio di partenza',
        'provenance': {'sourceKind': 'message'},
        'sourceIds': ['old1'],
      };
      await open(t, api);
      expect(find.text('Il messaggio di partenza'), findsNothing);
      await t.tap(find.text('Fonte citata'));
      await t.pumpAndSettle();
      expect(find.text('Vai al messaggio'), findsOneWidget);
      await t.tap(find.text('Vai al messaggio'));
      await t.pumpAndSettle();
      expect(
        find.text('Il messaggio di partenza').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Trovata la fonte').hitTestable(), findsNothing);
      expect(api.submissions, isEmpty);
    },
  );

  testWidgets(
    'a contributor chooses exactly who should reply; a lost acknowledgment reuses its receipt',
    (t) async {
      final api = _TestApi()
        ..otherMembers.addAll([
          {'user_id': 'matteo', 'name': 'Matteo', 'active': true},
          {'user_id': 'giulia', 'name': 'Giulia', 'active': true},
        ])
        ..rows.add({
          'id': 'm1',
          'author_name': 'Ada',
          'actor_kind': 'human',
          'sequence': 1,
          'content': 'Approvate la data?',
          'created_at': '2026-11-26T12:00:00Z',
        });
      addTearDown(api.close);
      await open(t, api);
      await t.tap(find.byTooltip('Azioni sul messaggio di Ada'));
      await t.pumpAndSettle();
      await t.tap(find.text('Richiedi una risposta'));
      await t.pumpAndSettle();
      expect(api.submissions, isEmpty);
      await t.tap(find.text('Giulia'));
      await t.pump();
      api.loseResponse = true;
      await t.tap(find.text('Richiedi risposta'));
      await t.pumpAndSettle();
      expect(api.submissions.single['command'], {
        'type': 'conversation.requestAnswer',
        'messageId': 'm1',
        'recipients': ['giulia'],
      });
      await t.tap(find.text('Verifica richiesta'));
      await t.pumpAndSettle();
      expect(api.submissions, hasLength(1));
      expect(api.checks, 1);
      expect(find.text('Verifica richiesta'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group citations stay compact and an adopted decision opens its source at the original message',
    (t) async {
      final api = _TestApi(writable: false);
      addTearDown(api.close);
      Map<String, dynamic> row(
        String id,
        String author,
        String kind,
        int seq,
        String content,
      ) => {
        'id': id,
        'author_name': author,
        'actor_kind': kind,
        'sequence': seq,
        'content': content,
        'created_at': '2026-11-26T12:00:00Z',
      };
      api.rows.addAll([
        row('m1', 'Matteo', 'human', 1, 'La scadenza è venerdì'),
        {
          ...row('m2', 'Emme', 'miriam', 2, 'Ho verificato la data'),
          'citation_source_ids': ['m1', 'file1'],
        },
      ]);
      api.sources.add({
        'id': 'file1',
        'kind': 'document',
        'filename': 'Piano.pdf',
        'document_version': 2,
      });
      api.milestones.add({
        'id': 'adoption1',
        'anchor': 'm2',
        'kind': 'decision',
        'objectId': 'decision1',
        'label': 'Confermare il calendario',
      });
      api.references['commitment/decision1/1'] = {
        'reference': {'kind': 'commitment', 'id': 'decision1', 'version': 1},
        'title': 'Decisione del gruppo',
        'content': 'Confermare il calendario',
        'sourceIds': ['m1'],
      };
      api.references['source/m1/1'] = {
        'reference': {'kind': 'source', 'id': 'm1', 'version': 1},
        'title': 'Messaggio condiviso',
        'content': 'La scadenza è venerdì',
        'sourceIds': ['m1'],
        'provenance': {'sourceKind': 'message'},
      };
      await open(t, api);
      expect(find.text('Piano.pdf · v2'), findsNothing);
      await t.tap(find.text('2 fonti'));
      await t.pumpAndSettle();
      expect(find.text('Piano.pdf · v2'), findsOneWidget);
      await t.tap(find.widgetWithText(ListTile, 'Matteo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Decisione adottata · Confermare il calendario'));
      await t.pumpAndSettle();
      expect(find.text('Decisione del gruppo'), findsOneWidget);
      await t.tap(find.text('Fonte 1'));
      await t.pumpAndSettle();
      await t.tap(find.text('Vai al messaggio'));
      await t.pumpAndSettle();
      expect(find.text('Laboratorio'), findsOneWidget);
      expect(find.text('La scadenza è venerdì'), findsOneWidget);
      expect(api.submissions, isEmpty);
    },
  );

  testWidgets('a read-only recipient can dismiss their own pending reply', (
    t,
  ) async {
    final api = _TestApi(writable: false)
      ..includeReading = true
      ..requested.add('m1')
      ..rows.add({
        'id': 'm1',
        'author_name': 'Ada',
        'actor_kind': 'human',
        'sequence': 1,
        'content': 'Ti va bene?',
        'created_at': '2026-11-26T12:00:00Z',
      });
    addTearDown(api.close);
    await open(t, api);
    await t.tap(find.byTooltip('Azioni sul messaggio di Ada'));
    await t.pumpAndSettle();
    expect(find.text('Richiedi una risposta'), findsNothing);
    await t.tap(find.text('Già risposto'));
    await t.pumpAndSettle();
    expect(api.submissions.single['command'], {
      'type': 'conversation.answered',
      'messageId': 'm1',
    });
    expect(find.text('Risposta richiesta'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a shared file has one name and suggestions stay grouped while reading',
    (t) async {
      final api = _TestApi(writable: false);
      addTearDown(api.close);
      api.rows.addAll([
        _historyRow(1, 'Matteo', 'Piano.pdf'),
        _historyRow(2, 'Lina', 'La mia nota'),
      ]);
      for (final (index, filename) in [(1, 'Piano.pdf'), (2, 'Nota.pdf')]) {
        api.sources.add({
          'id': 'file$index',
          'kind': 'document',
          'filename': filename,
          'shared_message_id': 'old$index',
          'media_type': 'application/pdf',
          'attachment_position': 0,
        });
        api.recentHandoffs.add({
          'id': 'step$index',
          'sourceMessageId': 'old1',
          'summary': 'Proposta $index',
          'kind': 'calendar.prepare',
          'status': 'navigation',
        });
      }
      await open(t, api);
      expect(find.text('Piano.pdf'), findsOneWidget);
      expect(find.text('La mia nota'), findsOneWidget);
      expect(find.text('Nota.pdf'), findsOneWidget);
      expect(find.text('Proposta 1'), findsNothing);
      await t.tap(find.text('Passi proposti · 2'));
      await t.pumpAndSettle();
      expect(find.text('Proposta 1'), findsOneWidget);
      expect(find.text('Proposta 2'), findsOneWidget);
      await t.tap(find.text('Passi proposti · 2'));
      await t.pumpAndSettle();
      expect(find.text('Proposta 2'), findsNothing);
      expect(api.submissions, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a reader can retrieve older suggestions for the selected message',
    (t) async {
      final api = _TestApi(writable: false);
      addTearDown(api.close);
      api.rows.add({
        'id': 'm1',
        'author_name': 'Matteo',
        'actor_kind': 'human',
        'sequence': 1,
        'content': 'Prepariamo il lancio',
        'created_at': '2026-11-26T12:00:00Z',
      });
      for (final (id, summary) in [
        ('p1', 'Apri la bozza'),
        ('p2', 'Prepara il calendario'),
      ]) {
        api.handoffHistory.add({
          'id': id,
          'sourceMessageId': 'm1',
          'sourceId': 'm1',
          'kind': 'calendar.prepare',
          'summary': summary,
          'status': 'navigation',
        });
      }
      await open(t, api);
      expect(find.text('Apri la bozza'), findsNothing);
      await t.tap(find.byTooltip('Azioni sul messaggio di Matteo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Passi proposti'));
      await t.pumpAndSettle();
      expect(find.text('Apri la bozza'), findsOneWidget);
      expect(find.text('Prepara il calendario'), findsOneWidget);
      expect(api.submissions, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'only the explicit failed request displays its reason and one manual retry reconciles a lost acknowledgment',
    (tester) async {
      final api = _TestApi();
      addTearDown(api.close);
      for (final (sequence, text) in [
        '@Emme, controlla',
        'Ciao Emme',
        '@Miriam ciao',
      ].indexed) {
        api.rows.add({
          'id': 'm$sequence',
          'author_name': 'Ada',
          'actor_kind': 'human',
          'purpose': 'conversation',
          'content': text,
          'sequence': sequence + 1,
          'created_at': '2026-11-26T12:00:00Z',
        });
        api.readings.add({
          'id': 'r$sequence',
          'source_id': 'm$sequence',
          'status': 'failed',
          'error_code': 'AI_USAGE_LIMIT_REACHED',
          'requestDisplayName': 'Ria',
          'explicitRequest': sequence != 1,
          'otherMemberTarget': sequence == 2,
        });
      }
      await open(tester, api);
      final retry = find.text('Riprova questa richiesta');
      expect(find.textContaining('Ria ha raggiunto il limite'), findsOneWidget);
      expect(retry, findsOneWidget);
      expect(api.submissions, isEmpty);
      api.loseResponse = true;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(api.submissions, hasLength(1));
      expect(api.submissions.single['command'], {
        'type': 'interpretation.retry',
        'interpretationId': 'r0',
      });
      expect(api.checks, 1);
      expect(retry, findsNothing);
      expect(api.rows, hasLength(3));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'menu di invio con tastiera, nome lungo e testo al 200% su 320 px',
    (t) async {
      const name = 'Assistente per la progettazione internazionale';
      final api = _TestApi()..settings['displayName'] = name;
      addTearDown(api.close);
      await t.runAsync(() => UiMessages.delegate.load(const Locale('en')));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [UiMessages.delegate],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
              highContrast: true,
            ),
            child: child!,
          ),
          home: WorkspaceJourney(
            api: api,
            vault: api.store,
            workspaceId: 'work',
            workspaceName: 'Laboratorio',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.widget<TextButton>(sendButton).onPressed, isNull);
      expect(find.byTooltip('Choose how to send'), findsOneWidget);
      await openSendChoices(t);
      expect(find.text('Involve $name'), findsOneWidget);
      for (final item in [sendWithoutAssistant, involveAssistant]) {
        expect(t.getRect(item).bottom, lessThanOrEqualTo(338));
        expect(t.getRect(item).left, greaterThanOrEqualTo(0));
        expect(t.getRect(item).right, lessThanOrEqualTo(320));
      }
      await t.tap(involveAssistant);
      await t.pumpAndSettle();
      expect(find.text('Involve $name'), findsOneWidget);
      expect(t.widget<TextButton>(sendButton).onPressed, isNull);
      final field = find.byKey(const Key('workspace-composer'));
      await t.enterText(field, 'Which dates?');
      await t.pumpAndSettle();
      final send = t.getRect(sendButton);
      final menu = t.getRect(sendChoices);
      expect(menu.left, greaterThanOrEqualTo(send.right));
      for (final rect in [send, menu]) {
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(338));
      }
      await openSendChoices(t);
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      // Dismissing an open menu must not also send the draft below it.
      await t.tap(sendButton);
      await t.pumpAndSettle();
      expect(involveAssistant, findsNothing);
      expect(t.widget<TextField>(field).controller!.text, 'Which dates?');
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(api.submissions, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'switching the composer recipient keeps the draft and keyboard until send',
    (tester) async {
      final api = _TestApi();
      addTearDown(api.close);
      await open(tester, api);
      final input = find.byKey(const Key('workspace-composer'));
      expect(find.byTooltip('Messaggio vocale'), findsOneWidget);
      await tester.enterText(input, 'Come procediamo?');
      await tester.pump();
      expect(find.byTooltip('Invia messaggio al gruppo'), findsOneWidget);
      await chooseSendMode(tester, involve: true);
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      expect(find.textContaining('saranno visibili al gruppo.'), findsNothing);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(
        find.byTooltip('Invia domanda a Emme nella chat del gruppo'),
        findsOneWidget,
      );
      await chooseSendMode(tester, involve: true);
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      await chooseSendMode(tester, involve: false);
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Come procediamo?',
      );
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(api.submissions, isEmpty);
      await chooseSendMode(tester, involve: true);
      await tester.tap(find.byKey(const Key('workspace-send')));
      await tester.pumpAndSettle();
      expect(api.submissions, hasLength(1));
      expect(find.text('Invia'), findsOneWidget);
      expect(find.byTooltip('Messaggio vocale'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Gruppo conserva saluto e indirizzo, anche cambiando spazio e riprovando offline',
    (t) async {
      final api = _TestApi()..settings['displayName'] = 'Luce';
      addTearDown(api.close);
      await open(t, api);
      final input = find.byKey(const Key('workspace-composer'));
      const draft = 'Ciao, @Luce: mi aiuti?';
      await t.enterText(input, draft);
      await t.pump();
      expect(find.text('Coinvolgi Luce'), findsOneWidget);
      await chooseSendMode(t, involve: false);
      expect(find.byTooltip('Invia messaggio al gruppo'), findsOneWidget);
      expect(
        find.text('Il messaggio va al gruppo senza chiamare Luce.'),
        findsOneWidget,
      );
      await open(t, api, workspace: 'other');
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await t.enterText(input, 'Altra bozza');
      await t.pumpWidget(const SizedBox());
      final restored = _TestApi(vault: api.store)
        ..settings['displayName'] = 'Luce'
        ..loseRequest = true;
      addTearDown(restored.close);
      await open(t, restored);
      expect(t.widget<TextField>(input).controller!.text, draft);
      expect(find.byTooltip('Invia messaggio al gruppo'), findsOneWidget);
      await t.tap(find.byKey(const Key('workspace-send')));
      await t.pumpAndSettle();
      expect(restored.submissions.single['command'], {
        'type': 'message.sendGroup',
        'content': draft,
      });
      await t.pumpWidget(const SizedBox());
      final retry = _TestApi(vault: api.store);
      addTearDown(retry.close);
      await open(t, retry);
      await t.tap(find.text('Verifica e riprova'));
      await t.pumpAndSettle();
      expect(retry.submissions.single, restored.submissions.single);
      await t.enterText(input, '@Emme vai');
      await t.pump();
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('scegliere di nuovo Luna mantiene un solo indirizzo', (t) async {
    final api = _TestApi()..settings['displayName'] = 'Luna';
    addTearDown(api.close);
    await open(t, api);
    const text = '@Luna, che ne pensi?';
    final input = find.byKey(const Key('workspace-composer'));
    await t.enterText(input, text);
    await t.pumpAndSettle();
    expect(find.text('Coinvolgi Luna'), findsOneWidget);
    await chooseSendMode(t, involve: true);
    await chooseSendMode(t, involve: false);
    expect(find.text('Invia'), findsOneWidget);
    await chooseSendMode(t, involve: true);
    expect(t.widget<TextField>(input).controller!.text, text);
    await t.tap(find.byKey(const Key('workspace-send')));
    await t.pumpAndSettle();
    expect(api.submissions.single['command'], {
      'type': 'message.send',
      'content': text,
    });
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('gli omonimi del gruppo hanno precedenza sugli alias', (t) async {
    final api = _TestApi()
      ..settings['displayName'] = 'Luce'
      ..otherMembers.add({
        'user_id': 'l',
        'name': 'Luce Viola',
        'active': true,
      });
    addTearDown(api.close);
    await open(t, api);
    final field = find.byKey(const Key('workspace-composer'));
    await t.enterText(field, '@Luce pranziamo?');
    await t.pumpAndSettle();
    expect(find.byTooltip('Invia messaggio al gruppo'), findsOneWidget);
    await t.tap(find.byKey(const Key('workspace-send')));
    await t.pumpAndSettle();
    expect(api.submissions.single['command'], {
      'type': 'message.send',
      'content': '@Luce pranziamo?',
    });
    await t.enterText(field, 'Ciao Miriam, come procediamo?');
    await t.pump();
    expect(find.text('Coinvolgi Luce'), findsOneWidget);
    await chooseSendMode(t, involve: false);
    await t.tap(find.byKey(const Key('workspace-send')));
    await t.pumpAndSettle();
    expect(api.submissions.last['command'], {
      'type': 'message.sendGroup',
      'content': 'Ciao Miriam, come procediamo?',
    });
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('la risposta normale mantiene Gruppo e la citazione', (t) async {
    final api = _TestApi()..rows.add(_historyRow(1, 'Matteo', 'Scadenze'));
    addTearDown(api.close);
    await open(t, api);
    const text = '@Emme lo scriveva qui';
    await t.enterText(find.byKey(const Key('workspace-composer')), text);
    await t.pumpAndSettle();
    await chooseSendMode(t, involve: false);
    await t.tap(find.byTooltip('Azioni sul messaggio di Matteo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rispondi'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('workspace-send')));
    await t.pumpAndSettle();
    expect(api.submissions.single['command'], {
      'type': 'message.sendGroup',
      'content': text,
      'quoteMessageId': 'old1',
    });
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('il riferimento al file resta finché viene rimosso con la ×', (
    t,
  ) async {
    final api = _TestApi()
      ..rows.add(_historyRow(1, 'Matteo', 'Scadenze'))
      ..sources.add({'id': 'doc', 'kind': 'document', 'filename': 'Piano.pdf'});
    addTearDown(api.close);
    final journal = ChatJournal(
      vault: api.store,
      origin: api.origin,
      actor: api.actorId,
      workspace: 'work',
    );
    await journal.open();
    journal.askAboutFile((sourceId: 'doc', filename: 'Piano.pdf'));
    journal.edit('Quali scadenze?');
    await journal.saveAgain();
    await open(t, api);
    await chooseSendMode(t, involve: true);
    await t.drag(find.text('Scadenze'), const Offset(110, 0));
    await t.pumpAndSettle();
    expect(find.byTooltip('Rimuovi citazione'), findsNothing);
    expect(find.text('Piano.pdf'), findsOneWidget);
    await openSendChoices(t);
    expect(t.widget<MenuItemButton>(sendWithoutAssistant).onPressed, isNull);
    await t.tap(involveAssistant);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Rimuovi riferimento al file'));
    await t.pumpAndSettle();
    expect(find.text('Piano.pdf'), findsNothing);
    await chooseSendMode(t, involve: false);
    await t.tap(find.byKey(const Key('workspace-send')));
    await t.pumpAndSettle();
    expect(api.submissions.single['command'], {
      'type': 'message.sendGroup',
      'content': 'Quali scadenze?',
    });
    await t.pumpWidget(const SizedBox());
  });

  for (final commitFirst in [true, false]) {
    testWidgets(
      commitFirst
          ? 'a lost response is reconciled without posting again'
          : 'a lost request retries the exact envelope after navigating away',
      (tester) async {
        final api = _TestApi()
          ..loseResponse = commitFirst
          ..loseRequest = !commitFirst;
        await open(tester, api);
        final input = find.byKey(const Key('workspace-composer'));
        final send = find.byKey(const Key('workspace-send'));
        await tester.enterText(input, 'Verifica campione');
        await tester.pump();
        api.pause = Completer<void>();
        await tester.tap(send);
        await tester.pump();
        await tester.tap(send);
        await tester.pump();
        expect(api.submissions, hasLength(1));
        api.pause!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Verifica e riprova'), findsOneWidget);
        expect(find.text('Invio da verificare.'), findsOneWidget);
        if (!commitFirst) {
          await tester.pumpWidget(const SizedBox());
          await open(tester, api);
        }
        expect(
          tester.widget<TextField>(input).controller!.text,
          'Verifica campione',
        );
        expect(tester.widget<TextField>(input).readOnly, isFalse);
        await tester.tap(find.text('Verifica e riprova'));
        await tester.pumpAndSettle();
        expect(api.rows, hasLength(1));
        expect(api.ids, 1);
        expect(api.checks, 1);
        expect(api.submissions, hasLength(commitFirst ? 1 : 2));
        expect(api.submissions.last, api.submissions.first);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        expect(
          find.descendant(
            of: find.byKey(const Key('workspace-timeline')),
            matching: find.text('Verifica campione'),
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
        api.close();
      },
    );
  }
  testWidgets(
    'slash aliases open one collection and analysis prepares an editable draft without sending',
    (tester) async {
      final api = _TestApi();
      addTearDown(api.close);
      await open(tester, api);
      final input = find.byKey(const Key('workspace-composer'));
      for (final alias in ['/file', '/documenti']) {
        await tester.enterText(input, alias);
        await tester.pumpAndSettle();
        expect(find.text('Apri il raccoglitore'), findsOneWidget);
        await tester.tap(find.text('Apri il raccoglitore'));
        await tester.pumpAndSettle();
        expect(find.byType(FileLibrary), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      }
      await tester.enterText(input, 'Confronta le scadenze');
      await tester.tap(find.byTooltip('Allegati e azioni'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Azioni dello spazio'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'analizza');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prepara un’analisi con Emme'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        '@Emme analizza: Confronta le scadenze',
      );
      expect(api.submissions, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'the selected homonym survives a restart and an interrupted send, and deleting a mention removes the ID',
    (tester) async {
      final members = [
        for (final id in ['luca-uno', 'luca-due'])
          {
            'user_id': id,
            'name': 'Luca Serra',
            'active': true,
            'contributes': true,
          },
        {'user_id': 'uscito', 'name': 'Luca Rossi', 'active': false},
      ];
      final api = _TestApi()..otherMembers.addAll(members);
      addTearDown(api.close);
      final input = find.byKey(const Key('workspace-composer'));
      await open(tester, api);
      await tester.enterText(input, 'Per @Lu');
      await tester.pumpAndSettle();
      expect(find.text('@Luca Rossi'), findsNothing);
      await tester.tap(find.text('@Luca Serra · luca-due@example.test'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Per @Luca Serra ',
      );
      expect(api.submissions, isEmpty);
      await tester.pumpWidget(const SizedBox());
      final restarted = _TestApi(vault: api.store)
        ..otherMembers.addAll(members)
        ..loseRequest = true;
      addTearDown(restarted.close);
      await open(tester, restarted);
      await tester.tap(find.byKey(const Key('workspace-send')));
      await tester.pumpAndSettle();
      expect(restarted.submissions.single['command']['mentionIds'], [
        'luca-due',
      ]);
      await tester.enterText(input, 'Appunto successivo senza destinatari');
      await tester.tap(find.text('Verifica e riprova'));
      await tester.pumpAndSettle();
      expect(restarted.submissions.last, restarted.submissions.first);
      await tester.tap(find.byKey(const Key('workspace-send')));
      await tester.pumpAndSettle();
      expect(restarted.submissions.last['command'], {
        'type': 'message.send',
        'content': 'Appunto successivo senza destinatari',
      });
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'asking about a group message prepares a quoted draft and reuses its reference after a lost response',
    (tester) async {
      final api = _TestApi()
        ..rows.add({
          'id': 'quoted',
          'author_name': 'Matteo',
          'actor_kind': 'human',
          'content': 'Il costo è 470 euro.',
          'sequence': 1,
          'created_at': '2026-11-26T12:00:00Z',
        })
        ..rows.add(_historyRow(2, 'Giulia', 'Altro preventivo'));
      addTearDown(api.close);
      await open(tester, api);
      await tester.tap(find.byTooltip('Azioni sul messaggio di Matteo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coinvolgi Emme').last);
      await tester.pumpAndSettle();
      expect(api.submissions, isEmpty);
      await tester.enterText(
        find.byKey(const Key('workspace-composer')),
        'Cosa comprende?',
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      final restarted = _TestApi(vault: _Vault()..items.addAll(api.store.items))
        ..rows.addAll(api.rows)
        ..loseResponse = true;
      addTearDown(restarted.close);
      await open(tester, restarted);
      await tester.drag(find.text('Altro preventivo'), const Offset(110, 0));
      await tester.pumpAndSettle();
      expect(find.text('Matteo · Il costo è 470 euro.'), findsOneWidget);
      expect(find.text('Coinvolgi Emme'), findsOneWidget);
      await openSendChoices(tester);
      expect(
        tester.widget<MenuItemButton>(sendWithoutAssistant).onPressed,
        isNull,
      );
      await tester.tap(involveAssistant);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('workspace-send')));
      await tester.pumpAndSettle();
      expect(restarted.submissions.single['command'], {
        'type': 'message.send',
        'content': '@Emme Cosa comprende?',
        'quoteMessageId': 'quoted',
        'reference': {'kind': 'source', 'id': 'quoted', 'version': 1},
      });
      await tester.tap(find.text('Verifica e riprova'));
      await tester.pumpAndSettle();
      expect(restarted.submissions, hasLength(1));
      expect(find.byTooltip('Rimuovi citazione'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('reopening the workspace shares an in-flight submission', (
    tester,
  ) async {
    final api = _TestApi();
    await open(tester, api);
    await tester.enterText(
      find.byKey(const Key('workspace-composer')),
      'Messaggio interrotto',
    );
    await tester.pump();
    api.pause = Completer<void>();
    await tester.tap(find.byKey(const Key('workspace-send')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspaceJourney(
          api: api,
          vault: api.store,
          workspaceId: 'work',
          workspaceName: 'Laboratorio',
        ),
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('workspace-composer')))
          .readOnly,
      isFalse,
    );
    api.pause!.complete();
    await tester.pumpAndSettle();
    expect(api.ids, 1);
    expect(api.submissions, hasLength(1));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('workspace-composer')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
  testWidgets(
    'the composer leaves text full width above portrait and landscape keyboards',
    (tester) async {
      final api = _TestApi();
      api.rows.add({
        'id': 'm1',
        'author_name': 'Ada',
        'actor_kind': 'human',
        'content': 'Messaggio precedente',
        'sequence': 1,
        'created_at': '2026-11-26T12:00:00Z',
      });
      final view = tester.view;
      addTearDown(view.reset);
      view.devicePixelRatio = 1;
      for (final size in [
        const Size(320, 568),
        const Size(390, 844),
        const Size(640, 320),
      ]) {
        final inset = size.height > 600
            ? 310.0
            : size.height > 400
            ? 240.0
            : 130.0;
        view.physicalSize = size;
        view.viewInsets = FakeViewPadding(bottom: inset);
        await open(tester, api);
        final editor = find.byKey(const Key('workspace-composer'));
        await tester.enterText(
          editor,
          'prima riga\nseconda riga\nterza riga\nquarta riga',
        );
        await tester.pump();
        final rect = tester.getRect(editor);
        expect(rect.width, greaterThan(size.width * .72));
        expect(rect.bottom, lessThanOrEqualTo(size.height - inset));
        expect(
          tester.getRect(find.byKey(const Key('workspace-timeline'))).bottom,
          lessThanOrEqualTo(rect.top),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      api.close();
    },
  );
  for (final (width, height, keyboard, scale) in writingViewports) {
    testWidgets(
      'short viewport $width × $height with keyboard and scale $scale',
      (t) async {
        final api = _TestApi()
          ..includeReading = true
          ..requested.add('old1')
          ..rows.add(_historyRow(1, 'Ada', 'Messaggio precedente'));
        addTearDown(api.close);
        await openWritingChat(
          t,
          Size(width, height),
          scale,
          WorkspaceJourney(
            api: api,
            vault: api.store,
            workspaceId: 'work',
            workspaceName: 'Laboratorio',
          ),
        );
        final editor = find.byKey(const Key('workspace-composer'));
        if (scale == 1) {
          await t.drag(find.text('Messaggio precedente'), const Offset(110, 0));
          await t.pumpAndSettle();
          expect(find.byTooltip('Rimuovi citazione'), findsOneWidget);
        }
        await t.enterText(editor, 'Prima riga\nSeconda riga');
        t.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final target in [sendButton, sendChoices, editor]) {
          checkWritingTarget(t, target, height - keyboard);
        }
        await openSendChoices(t);
        await t.ensureVisible(involveAssistant);
        await t.pumpAndSettle();
        checkWritingTarget(t, involveAssistant, height - keyboard);
        await t.tap(involveAssistant);
        await t.pumpAndSettle();
        expect(api.submissions, isEmpty);
        expect(t.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
        for (final target in [sendButton, sendChoices, editor]) {
          checkWritingTarget(t, target, height - keyboard);
        }
        await t.tap(sendButton);
        await t.pumpAndSettle();
        expect(
          api.submissions.single['command']['content'],
          '@Emme Prima riga\nSeconda riga',
        );
        t.view.resetViewInsets();
        await t.pumpAndSettle();
        expect(find.text('Laboratorio'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final (width, height, keyboard) in const [
    (320.0, 568.0, 280.0),
    (640.0, 320.0, 215.0),
  ]) {
    testWidgets(
      'a pending group send remains actionable with a keyboard and large text at $width',
      (t) async {
        final api = _TestApi()..loseRequest = true;
        addTearDown(api.close);
        await openWritingChat(
          t,
          Size(width, height),
          2,
          WorkspaceJourney(
            api: api,
            vault: api.store,
            workspaceId: 'work',
            workspaceName: 'Prova',
          ),
        );
        final editor = find.byKey(const Key('workspace-composer'));
        await t.enterText(editor, 'Prima bozza');
        t.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await t.pumpAndSettle();
        await t.tap(sendButton);
        await t.pumpAndSettle();
        expect(find.text('Invio da verificare.'), findsOneWidget);
        await t.pump(const Duration(seconds: 6));
        await t.pumpAndSettle();
        expect(api.submissions, hasLength(1));
        expect(api.checks, 0);
        final retry = find.widgetWithText(TextButton, 'Verifica e riprova');
        checkWritingTarget(t, retry, height - keyboard);
        await t.tap(retry);
        await t.pumpAndSettle();
        expect(api.submissions, hasLength(2));
        expect(api.submissions.last, api.submissions.first);
        expect(api.rows, hasLength(1));
        expect(retry, findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final committedBeforeRestart in [true, false]) {
    testWidgets(
      'cold restart restores an uncertain send and keeps a later draft (committed=$committedBeforeRestart)',
      (tester) async {
        final original = _TestApi()
          ..loseResponse = committedBeforeRestart
          ..loseRequest = !committedBeforeRestart;
        final field = find.byKey(const Key('workspace-composer'));
        await open(tester, original);
        await tester.enterText(field, 'Messaggio originale.');
        await tester.pump();
        original.pause = Completer<void>();
        await tester.tap(find.byTooltip('Invia messaggio al gruppo'));
        await tester.pump();
        final first = original.submissions.single;
        await tester.enterText(field, 'Prossimo messaggio, ancora privato.');
        await tester.pump();
        original.pause!.complete();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        // Both the API session and local storage handle are new. Only persisted
        // bytes and state committed by the simulated server survive the restart.
        final disk = _Vault()..items.addAll(original.store.items);
        final restarted = _TestApi(vault: disk)
          ..receipts.addAll(original.receipts)
          ..rows.addAll(original.rows);
        await open(tester, restarted);
        expect(
          tester.widget<TextField>(field).controller!.text,
          'Prossimo messaggio, ancora privato.',
        );
        expect(restarted.submissions, isEmpty);
        expect(restarted.checks, 0);
        expect(find.text('Verifica e riprova'), findsOneWidget);
        expect(find.text('Invio precedente'), findsOneWidget);
        await tester.tap(find.text('Verifica e riprova'));
        await tester.pumpAndSettle();
        expect(restarted.ids, 0);
        expect(restarted.checks, 1);
        expect(
          restarted.submissions,
          committedBeforeRestart ? isEmpty : equals([first]),
        );
        expect(restarted.rows.single['content'], 'Messaggio originale.');
        expect(
          tester.widget<TextField>(field).controller!.text,
          'Prossimo messaggio, ancora privato.',
        );
        await tester.pumpWidget(const SizedBox());
        final again = _TestApi(vault: _Vault()..items.addAll(disk.items));
        await open(tester, again);
        expect(find.text('Verifica e riprova'), findsNothing);
        expect(
          tester.widget<TextField>(field).controller!.text,
          'Prossimo messaggio, ancora privato.',
        );
        await tester.pumpWidget(const SizedBox());
        original.close();
        restarted.close();
        again.close();
      },
    );
  }

  testWidgets(
    'restoring drafts requires the exact origin, actor, workspace and fresh access',
    (tester) async {
      final field = find.byKey(const Key('workspace-composer'));
      final original = _TestApi();
      await open(tester, original);
      await tester.enterText(field, 'Nota riservata');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      final disk = _Vault()..items.addAll(original.store.items);
      expect(
        disk.items.keys.single,
        matches(RegExp(r'^rimiam\.chat\.v1\.[a-f0-9]{64}$')),
      );
      for (final context in [
        (_TestApi(vault: disk, actor: 'other'), 'work'),
        (_TestApi(vault: disk, origin: 'http://localhost:1234'), 'work'),
        (_TestApi(vault: disk), 'other'),
      ]) {
        await open(tester, context.$1, workspace: context.$2);
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        await tester.pumpWidget(const SizedBox());
        context.$1.close();
      }
      final requests = disk.reads;
      final denied = _TestApi(vault: disk)..denied = true;
      await open(tester, denied);
      expect(field, findsNothing);
      expect(disk.reads, requests);
      await tester.pumpWidget(const SizedBox());
      denied.close();
      final readOnly = _TestApi(vault: disk, writable: false);
      await open(tester, readOnly);
      expect(field, findsNothing);
      expect(disk.reads, requests);
      await tester.pumpWidget(const SizedBox());
      readOnly.close();
      final restored = _TestApi(vault: disk);
      await open(tester, restored);
      expect(
        tester.widget<TextField>(field).controller!.text,
        'Nota riservata',
      );
      restored.denied = true;
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(field, findsNothing);
      expect(find.text('Nota riservata'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      restored.close();
      original.close();
    },
  );

  testWidgets(
    'a failed secure write prevents network submission and retains the draft',
    (tester) async {
      final api = _TestApi();
      await open(tester, api);
      api.store.failWrites = true;
      await tester.enterText(
        find.byKey(const Key('workspace-composer')),
        'Da proteggere',
      );
      await tester.pumpAndSettle();
      expect(find.text('Riprova salvataggio'), findsOneWidget);
      await tester.tap(find.byTooltip('Invia messaggio al gruppo'));
      await tester.pumpAndSettle();
      expect(api.submissions, isEmpty);
      api.store.failWrites = false;
      await tester.tap(find.text('Verifica e riprova'));
      await tester.pumpAndSettle();
      expect(api.ids, 1);
      expect(api.submissions, hasLength(1));
      expect(api.store.items, isEmpty);
      await tester.pumpWidget(const SizedBox());
      api.close();
    },
  );

  testWidgets('read-only membership has no composer', (tester) async {
    final api = _TestApi(writable: false);
    await open(tester, api);
    expect(find.text('Puoi leggere questa conversazione.'), findsOneWidget);
    expect(find.byKey(const Key('workspace-composer')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
}
