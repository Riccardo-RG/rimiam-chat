import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/attachment_staging.dart';
import '../lib/chat_journal.dart';
import '../lib/direct_conversation.dart';
import '../lib/incoming_share.dart';
import '../lib/incoming_share_draft.dart';
import '../lib/studio_theme.dart';

const _channel = MethodChannel('rimiam/incoming_share');
const _url = 'https://example.test/guide';
const _actor = 'reader';

class _Vault implements DraftVault {
  final values = <String, String>{};
  bool fail = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> replace(String key, String? value) async {
    if (fail) throw StateError('Locked');
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

class _Api extends RimiamApi {
  _Api() : super(Uri.parse('https://example.test')) {
    actorId = _actor;
  }
  bool contributes = true, expired = false;
  String peerView = _actor;
  Completer<void>? hold;
  final posts = <String>[];
  @override
  Future<List<dynamic>> getList(String path) async {
    if (path != '/api/v1/direct-chats') throw StateError(path);
    return [
      {'id': 'private', 'name': 'Ada'},
    ];
  }

  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (expired) throw const ApiError(401, 'UNAUTHORIZED');
    if (path == '/api/v1/workspaces') {
      return {
        'workspaces': [
          {'id': 'group', 'name': 'Lancio'},
        ],
      };
    }
    await hold?.future;
    if (path == '/api/v1/workspaces/group/workspace') {
      return {
        'workspace': {'id': 'group', 'name': 'Lancio'},
        'members': [
          {'user_id': _actor, 'active': true, 'contributes': contributes},
        ],
      };
    }
    if (path == '/api/v1/direct-chats/private') {
      return {
        'id': 'private',
        'me': peerView,
        'peer': {'id': 'ada', 'name': 'Ada', 'photoVersion': null},
        'consent': false,
        'peerConsent': false,
        'consentVersion': 0,
        'messages': [],
        'reading': {
          'anchorId': null,
          'anchorAtBottom': true,
          'cursorVersion': 0,
          'unreadIds': [],
        },
        'recaps': [],
      };
    }
    throw StateError(path);
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    posts.add(path);
    throw StateError(path);
  }
}

Uint8List get _pdf => Uint8List.fromList(ascii.encode('%PDF-1.6\n%%EOF'));
Uint8List get _photo => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIW2P4//8/AwAI/AL+KDvKAAAAAElFTkSuQmCC',
);
IncomingShareDraft _draft({String text = _url, bool files = true}) =>
    IncomingShareDraft.parse({
      'text': text,
      'files': [
        if (files) ...[
          {'name': 'foto.png', 'bytes': _photo},
          {'name': 'guida.pdf', 'bytes': _pdf},
        ],
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Api api;
  late _Vault vault;
  late Object? pending;
  late List<String> owners;
  setUp(() {
    api = _Api();
    vault = _Vault();
    pending = {
      'text': _url,
      'files': [],
      'workspaceId': 'injected',
      'send': true,
    };
    owners = [];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'clear') {
        pending = null;
        return null;
      }
      expect(call.method, 'take');
      owners.add(call.arguments as String);
      final current = pending;
      pending = null;
      return current;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('rifiuta percorsi, formati falsi, gruppi vuoti o troppo grandi, testo oltre il limite', () {
    for (final invalid in [
      {'text': ' ', 'files': []},
      {'text': 'a' * 12001, 'files': []},
      {
        'text': '',
        'files': [
          {'name': ('a' * 177) + '.pdf', 'bytes': _pdf},
        ],
      },
      {
        'text': 'a',
        'files': [
          {'name': '../x.pdf', 'bytes': _pdf},
        ],
      },
      {
        'text': 'a',
        'files': [
          {'name': 'x.pdf', 'bytes': _photo},
        ],
      },
      {
        'text': 'a',
        'files': [
          {'name': 'x.pdf', 'path': '/tmp/x.pdf'},
        ],
      },
      {
        'text': 'a',
        'files': List.filled(11, {'name': 'x.png', 'bytes': _photo}),
      },
      {
        'text': 'a',
        'files': [
          {'name': 'x.png', 'bytes': _photo},
          {'name': 'x.pdf', 'bytes': Uint8List(attachmentByteLimit)},
        ],
      },
    ]) {
      expect(
        () => IncomingShareDraft.parse(invalid),
        throwsA(anyOf(isA<FormatException>(), isA<AttachmentProblem>())),
      );
    }
  });

  group('bozza cifrata', () {
    late Directory cache;
    late ChatJournal journal;
    setUp(() async {
      cache = await Directory.systemTemp.createTemp('rimiam-share-test-');
      journal = ChatJournal(
        vault: vault,
        origin: api.origin,
        actor: _actor,
        workspace: 'group',
        staging: AttachmentStaging(scope: 'session', root: () async => cache),
      );
    });
    tearDown(() async {
      await cache.delete(recursive: true);
    });
    test('foto e PDF nello stesso ordine, invio solo esplicito, niente AI implicita', () async {
      await _draft(text: '@Emme esempio')
          .prepare(api: api, journal: journal, active: () => true);
      final other = ChatJournal(
        vault: vault,
        origin: api.origin,
        actor: _actor,
        workspace: 'group',
        staging: journal.staging,
      );
      await other.open();
      expect(other.text, '@Emme esempio');
      expect(other.groupOnly, isTrue);
      expect(other.files.map((file) => file.filename), [
        'foto.png',
        'guida.pdf',
      ]);
      expect(other.pending, isNull);
      expect(await other.staging.payloads(other.files), hasLength(2));
      expect(api.posts, isEmpty);
      expect(vault.values.values.single, isNot(contains(base64Encode(_pdf))));
    });
    test(
      'scartare tutti gli allegati senza testo consente una nuova condivisione',
      () async {
        await _draft(text: '')
            .prepare(api: api, journal: journal, active: () => true);
        expect(journal.acceptsImportedDraft, isFalse);
        await journal.replaceFiles([]);
        expect(journal.acceptsImportedDraft, isTrue);
        await _draft(files: false)
            .prepare(api: api, journal: journal, active: () => true);
        expect(journal.text, _url);
        expect(journal.groupOnly, isTrue);
        expect(api.posts, isEmpty);
      },
    );
    for (final reason in [
      'revoca',
      'logout',
      'nuova bozza',
      'archivio bloccato',
    ]) {
      test('rimuove i file provvisori in caso di $reason', () async {
        api.hold = Completer<void>();
        final attempt = _draft().prepare(
          api: api,
          journal: journal,
          active: () => true,
        );
        final checked = expectLater(
          attempt,
          throwsA(
            anyOf(isA<ApiError>(), isA<FormatException>(), isA<StateError>()),
          ),
        );
        await journal.open();
        switch (reason) {
          case 'revoca':
            api.contributes = false;
          case 'logout':
            api.actorId = 'other';
          case 'nuova bozza':
            journal.edit('Già qui');
          case 'archivio bloccato':
            vault.fail = true;
        }
        api.hold!.complete();
        await checked;
        expect(journal.text, reason == 'nuova bozza' ? 'Già qui' : '');
        expect(journal.groupOnly, isFalse);
        expect(journal.files, isEmpty);
        expect(
          await cache
              .list(recursive: true)
              .where((entity) => entity is File)
              .toList(),
          isEmpty,
        );
        expect(api.posts, isEmpty);
      });
    }
  });
  Future<void> open(
    WidgetTester t, {
    double width = 320,
    Brightness brightness = Brightness.light,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 640);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        theme: studioTheme(brightness),
        home: IncomingShareNavigation(
          api: api,
          vault: vault,
          child: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'a 320 px il contenuto è visibile e annullare non modifica le chat',
    (t) async {
      pending = {
        'text': _url,
        'files': [
          {'name': 'guida.pdf', 'bytes': _pdf},
        ],
      };
      await open(t);
      expect(owners.single, matches(RegExp('^[0-9a-f]{64}\$')));
      expect(find.text('Scegli una chat'), findsOneWidget);
      expect(find.text('guida.pdf'), findsOneWidget);
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('Lancio'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Scegli una chat'), findsNothing);
      expect(vault.values, isEmpty);
      expect(api.posts, isEmpty);
    },
  );

  testWidgets(
    'a 390 px apre la chat privata selezionata e mantiene il link modificabile',
    (t) async {
      await open(t, width: 390, brightness: Brightness.dark);
      await t.tap(find.text('Ada'));
      await t.pumpAndSettle();
      expect(find.byType(DirectConversation), findsOneWidget);
      expect(find.widgetWithText(TextField, _url), findsOneWidget);
      expect(vault.values.keys.single, startsWith('rimiam.direct.'));
      expect(api.posts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'non sovrascrive una bozza già aperta e controlla la destinazione privata',
    (t) async {
      final existing = ChatJournal.forSession(
        api,
        actor: _actor,
        workspace: 'group',
        vault: vault,
      );
      await existing.open();
      existing.edit('Testo mio');
      api.peerView = 'other';
      await open(t);
      await t.tap(find.text('Lancio'));
      await t.pumpAndSettle();
      expect(find.textContaining('già una bozza'), findsOneWidget);
      await t.ensureVisible(find.text('Ada'));
      await t.tap(find.text('Ada'));
      await t.pumpAndSettle();
      expect(find.textContaining('Non puoi scrivere'), findsOneWidget);
      expect(existing.text, 'Testo mio');
      expect(api.posts, isEmpty);
      expect(vault.values, hasLength(1));
    },
  );

  testWidgets(
    'sessione scaduta, nessun contenuto esposto, logout svuota la coda',
    (t) async {
      api.expired = true;
      await open(t);
      expect(find.text(_url), findsNothing);
      expect(find.textContaining('Accedi di nuovo'), findsOneWidget);
      pending = {'text': 'Nuovo', 'files': []};
      await IncomingShareNavigation.discardPending();
      expect(pending, isNull);
      expect(vault.values, isEmpty);
      expect(api.posts, isEmpty);
    },
  );

  testWidgets(
    'cambio account durante la verifica non crea bozze e non apre il contenuto per un altro utente',
    (t) async {
      api.hold = Completer<void>();
      await open(t);
      await t.tap(find.text('Ada'));
      await t.pump();
      api.actorId = 'new-reader';
      api.hold!.complete();
      await t.pumpAndSettle();
      expect(find.text(_url), findsNothing);
      expect(find.textContaining('Accedi di nuovo'), findsOneWidget);
      expect(vault.values, isEmpty);
      expect(api.posts, isEmpty);
      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(owners, hasLength(2));
      expect(owners.first, isNot(owners.last));
      expect(find.text(_url), findsNothing);
    },
  );
  testWidgets(
    'a caldo accoglie uno screenshot e un link da una sola condivisione',
    (t) async {
      pending = null;
      await open(t);
      expect(find.text('Scegli una chat'), findsNothing);
      pending = {
        'text': _url,
        'files': [
          {'name': 'screenshot.png', 'bytes': _photo},
        ],
      };
      await messenger.handlePlatformMessage(
        _channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('available'),
        ),
        (_) {},
      );
      await t.pumpAndSettle();
      expect(find.text('Scegli una chat'), findsOneWidget);
      expect(find.text('screenshot.png'), findsOneWidget);
      expect(find.text(_url), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Image && w.image is ResizeImage),
        findsOneWidget,
      );
      expect(vault.values, isEmpty);
      expect(api.posts, isEmpty);
    },
  );
}
