import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/chat_journal.dart';
import '../lib/direct_contacts.dart';
import '../lib/direct_conversation.dart';
import 'chat_keyboard_helper.dart';

class _Vault implements DraftVault {
  final records = <String, String>{};
  int reads = 0;
  @override
  Future<String?> read(String key) async {
    reads++;
    return records[key];
  }

  @override
  Future<void> replace(String key, String? value) async {
    if (value == null) {
      records.remove(key);
    } else {
      records[key] = value;
    }
  }
}

class _Api extends RimiamApi {
  _Api() : super(Uri.parse('http://localhost')) {
    actorId = 'ada';
  }
  static const chat = '00000000-0000-4000-a000-000000000001';
  static String messageId(int index) =>
      '00000000-0000-4000-b000-${index.toString().padLeft(12, '0')}';
  final rows = <Map<String, dynamic>>[],
      posts = <Map<String, dynamic>>[],
      recaps = <Map<String, dynamic>>[];
  final unread = <String>{};
  bool ownConsent = false,
      peerConsent = false,
      loseBefore = false,
      loseAfter = false,
      wrongActor = false,
      atBottom = false,
      recapProcessing = false;
  int consentVersion = 0, cursor = 0;
  String? anchor;
  Map<String, dynamic> message(int i) => {
    'id': messageId(i),
    'authorId': 'matteo',
    'name': 'Matteo',
    'text': 'Revisione $i',
    'sentAt': '2026-11-26T12:00:00Z',
    'quoteId': null,
    'files': [],
  };
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path == '/api/v1/assistant-settings') {
      return {
        'connections': [
          {
            'id': 'default',
            'label': 'Predefinito',
            'revision': 'a' * 64,
            'configured': false,
          },
        ],
      };
    }
    if (path.startsWith('/api/v1/contacts?')) {
      return {
        'contacts': [
          {'id': 'matteo', 'name': 'Matteo', 'nameAmbiguous': false},
          {'id': 'amb', 'name': 'Paolo', 'nameAmbiguous': true},
        ],
        'nextOffset': null,
      };
    }
    expect(path, '/api/v1/direct-chats/$chat');
    return {
      'id': chat,
      'me': wrongActor ? 'another' : actorId,
      'peer': {'id': 'matteo', 'name': 'Matteo', 'photoVersion': null},
      'consent': ownConsent,
      'peerConsent': peerConsent,
      'consentVersion': consentVersion,
      'messages': [...rows],
      'reading': {
        'anchorId': anchor,
        'anchorAtBottom': atBottom,
        'cursorVersion': cursor,
        'unreadIds': [...unread],
      },
      'recaps': [...recaps],
    };
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    posts.add(body);
    if (path == '/api/v1/direct-chats') {
      expect(body, {'expectedActorId': 'ada', 'contactId': 'matteo'});
      return {'id': chat};
    }
    expect(path, '/api/v1/direct-chats/$chat');
    expect(body['expectedActorId'], actorId);
    switch (body['type']) {
      case 'delete':
        final message = rows.singleWhere((r) => r['id'] == body['messageId']);
        expect(message['authorId'], actorId);
        expect(body['confirmed'], true);
        message['deleted'] = true;
        message['text'] = '';
        message['files'] = [];
        return {'messageId': message['id']};
      case 'read':
        unread.removeAll(body['seen'] as List);
        if (body['anchor'] != null) {
          anchor = body['anchor']['id'];
          atBottom = body['anchor']['atBottom'];
          cursor++;
        }
        return {'cursorVersion': cursor};
      case 'send':
        if (loseBefore) {
          loseBefore = false;
          throw const SocketException('Richiesta persa');
        }
        if (!rows.any((m) => m['id'] == body['id'])) {
          rows.add({
            ...message(1),
            'id': body['id'],
            'authorId': actorId,
            'name': 'Ada',
            'text': body['text'],
            'quoteId': body['quoteId'],
          });
        }
        if (loseAfter) {
          loseAfter = false;
          throw const SocketException('Risposta persa');
        }
        return {'messageId': body['id']};
      case 'consent':
        expect(body['expectedVersion'], consentVersion);
        ownConsent = body['enabled'] as bool;
        return {'consentVersion': ++consentVersion};
      case 'recap':
        expect(ownConsent && peerConsent, isTrue);
        if (recapProcessing)
          throw const ApiError(409, 'DIRECT_RECAP_ATTEMPT_EXISTS');
        recaps.add({
          'id': body['id'],
          'text': 'Risultato privato di test',
          'createdAt': '2026-11-26T12:03:00Z',
          'sourceIds': [rows.first['id']],
        });
        return {'recapId': body['id']};
      default:
        throw StateError('Comando inatteso');
    }
  }
}

void main() {
  Future<void> open(
    WidgetTester t,
    _Api api,
    _Vault vault, {
    bool contacts = false,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: contacts
            ? DirectContacts(api: api, vault: vault)
            : DirectConversation(
                api: api,
                id: _Api.chat,
                name: 'Matteo',
                vault: vault,
              ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final (width, height, keyboard, scale) in writingViewports) {
    testWidgets('short viewport direct $width × $height with keyboard', (
      t,
    ) async {
      final api = _Api();
      addTearDown(api.close);
      await openWritingChat(
        t,
        Size(width, height),
        scale,
        DirectConversation(
          api: api,
          id: _Api.chat,
          name: 'Matteo',
          vault: _Vault(),
        ),
      );
      final editor = find.byKey(const Key('direct-composer'));
      const text = '@Emme\nSeconda riga\nTerza riga\nQuarta riga';
      await t.enterText(editor, text);
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final send = find.widgetWithIcon(IconButton, Icons.arrow_upward);
      checkWritingTarget(t, send, height - keyboard);
      checkWritingTarget(t, editor, height - keyboard);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(api.posts.singleWhere((p) => p['type'] == 'send')['text'], text);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'direct search remains open above the keyboard, refreshes withdrawals and jumps without losing the draft',
    (t) async {
      final api = _Api();
      addTearDown(api.close);
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      for (var i = 0; i < 50; i++) {
        api.rows.add(api.message(i));
      }
      api.unread.add(_Api.messageId(2));
      await open(t, api, _Vault());
      final composer = find.byKey(const Key('direct-composer'));
      await t.enterText(composer, 'Bozza privata');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Cerca nella chat'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      await t.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Testo o autore');
      expect(search, findsOneWidget);
      await t.enterText(search, 'Revisione 2');
      await t.pumpAndSettle();
      final result = find.widgetWithText(ListTile, 'Revisione 29');
      expect(result, findsOneWidget);
      api.rows[29] = {...api.rows[29], 'deleted': true, 'text': ''};
      api.rows.add(api.message(50));
      api.unread.add(_Api.messageId(50));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(result, findsNothing);
      expect(api.unread, containsAll([_Api.messageId(2), _Api.messageId(50)]));
      t.view.physicalSize = const Size(640, 320);
      t.view.viewInsets = const FakeViewPadding(bottom: 130);
      await t.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(t.getRect(search).bottom, lessThanOrEqualTo(190));
      await t.enterText(search, 'Revisione 1');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Revisione 19'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Revisione 19').hitTestable(), findsOneWidget);
      expect(t.widget<TextField>(composer).controller!.text, 'Bozza privata');
      expect(api.unread, contains(_Api.messageId(2)));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'direct search closes and clears results if access changes while open',
    (t) async {
      final api = _Api();
      addTearDown(api.close);
      api.rows.add(api.message(1));
      await open(t, api, _Vault());
      await t.tap(find.byTooltip('Cerca nella chat'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Testo o autore'),
        'Matteo',
      );
      await t.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Revisione 1'), findsOneWidget);
      api.wrongActor = true;
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(
        find.text('Conversazione privata non disponibile.'),
        findsOneWidget,
      );
      expect(find.text('Testo o autore'), findsNothing);
      expect(find.text('Revisione 1'), findsNothing);
      expect(find.byTooltip('Cerca nella chat'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'direct deletion identifies the peer, supports cancelling and leaves a quoted tombstone',
    (t) async {
      final api = _Api();
      addTearDown(api.close);
      final own = {
        ...api.message(1),
        'authorId': 'ada',
        'name': 'Ada',
        'text': 'Bolletta',
        'files': [
          {
            'id': 'file1',
            'filename': 'bolletta.pdf',
            'type': 'application/pdf',
          },
        ],
      };
      api.rows.addAll([
        own,
        {...api.message(2), 'quoteId': own['id']},
      ]);
      await open(t, api, _Vault());
      final mine = find.byTooltip('Azioni sul messaggio di Ada');
      expect(find.byTooltip('Azioni sul messaggio di Matteo'), findsNothing);
      Future<void> startDelete() async {
        await t.tap(mine);
        await t.pumpAndSettle();
        await t.tap(find.text('Elimina per tutti'));
        await t.pumpAndSettle();
        expect(find.textContaining('nella chat con Matteo'), findsOneWidget);
        expect(find.textContaining('Gli allegati condivisi'), findsOneWidget);
      }

      await startDelete();
      await t.tap(find.text('Annulla'));
      await t.pumpAndSettle();
      expect(api.posts.where((m) => m['type'] == 'delete'), isEmpty);
      await startDelete();
      await t.tap(find.text('Elimina per tutti'));
      await t.pumpAndSettle();
      expect(api.posts.singleWhere((m) => m['type'] == 'delete'), {
        'expectedActorId': 'ada',
        'type': 'delete',
        'messageId': own['id'],
        'confirmed': true,
      });
      expect(find.text('Messaggio eliminato'), findsOneWidget);
      expect(find.text('Ada · Messaggio eliminato'), findsOneWidget);
      expect(find.textContaining('Bolletta'), findsNothing);
      expect(find.text('bolletta.pdf'), findsNothing);
      expect(mine, findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'swiping a direct message prepares a private reply without sending',
    (t) async {
      final api = _Api();
      api.rows.addAll([api.message(1), api.message(2)]);
      addTearDown(api.close);
      await open(t, api, _Vault());
      final input = find.byKey(const Key('direct-composer'));
      await t.enterText(input, 'Bozza personale');
      await t.pumpAndSettle();
      await t.drag(find.text('Revisione 1'), const Offset(110, 0));
      await t.pumpAndSettle();
      expect(find.text('Matteo · Revisione 1'), findsOneWidget);
      await t.drag(find.text('Revisione 2'), const Offset(110, 0));
      await t.pumpAndSettle();
      expect(find.text('Matteo · Revisione 1'), findsOneWidget);
      expect(find.text('Matteo · Revisione 2'), findsNothing);
      expect(find.text('Bozza personale'), findsOneWidget);
      expect(find.text('Coinvolgi Emme'), findsNothing);
      expect(api.posts.where((op) => op['type'] != 'read'), isEmpty);
      await t.tap(find.byTooltip('Invia a Matteo'));
      await t.pumpAndSettle();
      expect(
        api.posts.singleWhere((op) => op['type'] == 'send')['quoteId'],
        api.rows.first['id'],
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'peer deletion on refresh clears private draft quotes without discarding the draft',
    (t) async {
      final api = _Api()..rows.add(_Api().message(1));
      addTearDown(api.close);
      await open(t, api, _Vault());
      await t.tap(find.byTooltip('Rispondi a Matteo'));
      await t.pumpAndSettle();
      final input = find.byKey(const Key('direct-composer'));
      await t.enterText(input, 'Bozza personale');
      await t.pump();
      api.rows[0] = {...api.rows[0], 'deleted': true, 'text': ''};
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.textContaining('Revisione 1'), findsNothing);
      expect(find.text('Messaggio eliminato'), findsNWidgets(2));
      final send = find.widgetWithIcon(IconButton, Icons.arrow_upward);
      expect(t.widget<IconButton>(send).onPressed, isNull);
      await t.tap(find.byTooltip('Rimuovi citazione'));
      await t.pumpAndSettle();
      expect(t.widget<IconButton>(send).onPressed, isNotNull);
      expect(t.widget<TextField>(input).controller!.text, 'Bozza personale');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a space started from a direct chat selects the actual peer and keeps direct history separate',
    (t) async {
      final api = _Api()..rows.add(_Api().message(1)), vault = _Vault();
      await open(t, api, vault, contacts: true);
      await t.tap(find.text('Matteo'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Altre azioni'));
      await t.pumpAndSettle();
      expect(find.textContaining('Diario'), findsNothing);
      await t.tap(find.text('Crea uno spazio con Matteo'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Rimuovi Matteo'), findsOneWidget);
      expect(find.text('Revisione 1'), findsNothing);
      final saved = jsonDecode(
        vault.records.entries
            .singleWhere((e) => e.key.startsWith('rimiam.create.'))
            .value,
      );
      expect(saved['recipients'], [
        {'contactId': 'matteo', 'label': 'Matteo'},
      ]);
      expect(saved['description'], '');
      expect(saved['files'], isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Revisione 1'), findsOneWidget);
      expect(api.posts.where((b) => b.containsKey('invitations')), isEmpty);
    },
  );

  testWidgets(
    'contact to direct chat, quote, slash text and @Emme remain private human messages',
    (t) async {
      final api = _Api();
      api.rows.add(api.message(1));
      final vault = _Vault();
      await open(t, api, vault, contacts: true);
      expect(
        t.widget<ListTile>(find.widgetWithText(ListTile, 'Paolo')).onTap,
        isNull,
      );
      await t.tap(find.text('Matteo'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Rispondi a Matteo'));
      await t.pumpAndSettle();
      final input = find.byKey(const Key('direct-composer'));
      await t.enterText(input, '/task @Emme');
      await t.pump();
      expect(
        find.textContaining('Il messaggio arriva a Matteo.'),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Invia a Matteo'));
      await t.pumpAndSettle();
      final msg = api.posts.singleWhere((r) => r['type'] == 'send');
      expect(msg['quoteId'], api.rows.first['id']);
      expect(msg['text'], '/task @Emme');
      expect(api.posts.any((m) => m['type'] == 'recap'), isFalse);
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await t.tap(find.text('Matteo · Revisione 1'));
      await t.pumpAndSettle();
      expect(find.text('Revisione 1'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      api.close();
    },
  );
  testWidgets(
    'only on-screen unread messages are marked and resume opens the stored anchor',
    (t) async {
      final api = _Api();
      for (var i = 0; i < 90; i++) {
        api.rows.add(api.message(i));
        api.unread.add(_Api.messageId(i));
      }
      api.anchor = _Api.messageId(40);
      await open(t, api, _Vault());
      expect(find.text('Revisione 40'), findsOneWidget);
      expect(api.unread, isNot(contains(_Api.messageId(40))));
      expect(api.unread, contains(_Api.messageId(0)));
      expect(api.unread, contains(_Api.messageId(89)));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -350));
      await t.pumpAndSettle();
      expect(
        api.posts.any((m) => m['type'] == 'read' && m['anchor'] != null),
        isTrue,
      );
      await t.tap(find.text('Vai in fondo'));
      await t.pumpAndSettle();
      expect(find.text('Revisione 89'), findsOneWidget);
      expect(api.unread, contains(_Api.messageId(20)));
      await t.pumpWidget(const SizedBox());
      api.close();
    },
  );
  testWidgets(
    'a bottom bookmark leaves no new direct message hidden in a short chat',
    (t) async {
      final api = _Api()
        ..anchor = _Api.messageId(1)
        ..atBottom = true;
      addTearDown(api.close);
      for (var i = 0; i < 3; i++) {
        api.rows.add(api.message(i));
      }
      api.unread.add(_Api.messageId(2));
      await open(t, api, _Vault());
      final timeline = t.getRect(find.byType(CustomScrollView));
      for (var i = 0; i < 3; i++) {
        expect(t.getRect(find.text('Revisione $i')).overlaps(timeline), isTrue);
      }
      expect(api.unread, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'returning to a direct chat restores the old last exchange even after new messages arrive',
    (t) async {
      final api = _Api();
      for (int i = 0; i < 90; i++) {
        api.rows.add(api.message(i));
        api.unread.add(_Api.messageId(i));
      }
      api.anchor = _Api.messageId(40);
      api.atBottom = true;
      await open(t, api, _Vault());
      final timeline = t.getRect(find.byType(CustomScrollView));
      expect(t.getRect(find.text('Revisione 40')).overlaps(timeline), isTrue);
      expect(api.unread, containsAll([_Api.messageId(70), _Api.messageId(89)]));
      await t.tap(find.text('Vai in fondo'));
      await t.pumpAndSettle();
      expect(api.anchor, _Api.messageId(89));
      expect(api.atBottom, isTrue);
      await t.pumpWidget(const SizedBox());
      api.close();
    },
  );
  testWidgets(
    'the full conversation recap needs both consents and stays in its private view',
    (t) async {
      final api = _Api();
      api.rows.add(api.message(1));
      await open(t, api, _Vault());
      await t.tap(find.byTooltip('Riepilogo personale'));
      await t.pumpAndSettle();
      final run = find.widgetWithText(FilledButton, 'Riassumi per me');
      expect(t.widget<FilledButton>(run).onPressed, isNull);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(api.ownConsent, isTrue);
      expect(t.widget<FilledButton>(run).onPressed, isNull);
      api.peerConsent = true;
      await t.pump(const Duration(seconds: 7));
      await t.pumpAndSettle();
      await t.tap(run);
      await t.pumpAndSettle();
      expect(find.text('Risultato privato di test'), findsOneWidget);
      expect(api.rows, hasLength(1));
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(api.ownConsent, isFalse);
      expect(t.widget<FilledButton>(run).onPressed, isNull);
      await t.tap(find.text('Messaggi originali'));
      await t.pumpAndSettle();
      await t.tap(find.text('Revisione 1'));
      await t.pumpAndSettle();
      expect(find.text('Risultato privato di test'), findsNothing);
      expect(find.byKey(const Key('direct-composer')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      api.close();
    },
  );
  testWidgets(
    'an unresolved private recap keeps its id after restart and never starts a second calculation while checking',
    (t) async {
      final api = _Api()
        ..ownConsent = true
        ..peerConsent = true
        ..recapProcessing = true;
      api.rows.add(api.message(1));
      final vault = _Vault();
      await open(t, api, vault);
      await t.tap(find.byTooltip('Riepilogo personale'));
      await t.pumpAndSettle();
      await t.tap(find.text('Riassumi per me'));
      await t.pumpAndSettle();
      List<Map<String, dynamic>> attempts() =>
          api.posts.where((op) => op['type'] == 'recap').toList();
      final id = attempts().single['id'];
      expect(find.text('Verifica richiesta'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await open(t, api, vault);
      await t.tap(find.byTooltip('Riepilogo personale'));
      await t.pumpAndSettle();
      expect(attempts(), hasLength(1));
      await t.tap(find.text('Verifica richiesta'));
      await t.pumpAndSettle();
      expect(attempts().map((a) => a['id']).toList(), [id, id]);
      await t.tap(find.text('Chiudi tentativo'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continua ad attendere'));
      await t.pumpAndSettle();
      api.recaps.add({
        'id': id,
        'text': 'Risultato recuperato',
        'sourceIds': [api.rows.first['id']],
      });
      await t.pump(const Duration(seconds: 7));
      await t.pumpAndSettle();
      expect(find.text('Risultato recuperato'), findsOneWidget);
      expect(find.text('Verifica richiesta'), findsNothing);
      expect(attempts(), hasLength(2));
      await t.pumpWidget(const SizedBox());
      api.close();
    },
  );
  for (final committed in [true, false]) {
    testWidgets(
      'direct drafts and quoted retry survive a cold start; committed=$committed',
      (t) async {
        final api = _Api();
        api.rows.add(api.message(7));
        final vault = _Vault();
        await open(t, api, vault);
        await t.tap(find.byTooltip('Rispondi a Matteo'));
        final input = find.byKey(const Key('direct-composer'));
        await t.enterText(input, 'Testo iniziale');
        await t.pump();
        api.loseAfter = committed;
        api.loseBefore = !committed;
        await t.tap(find.byTooltip('Invia a Matteo'));
        await t.pumpAndSettle();
        final original = api.posts.singleWhere((p) => p['type'] == 'send');
        expect(find.text('Invio da verificare.'), findsOneWidget);
        await t.enterText(input, 'Bozza successiva');
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
        final next = _Api()..rows.addAll(api.rows);
        final disk = _Vault()..records.addAll(vault.records);
        await open(t, next, disk);
        expect(t.widget<TextField>(input).controller!.text, 'Bozza successiva');
        expect(next.posts.where((c) => c['type'] == 'send'), isEmpty);
        expect(disk.records.keys.single, startsWith('rimiam.direct.v1.'));
        expect(find.text('Invio precedente'), findsOneWidget);
        await t.tap(find.text('Verifica e riprova'));
        await t.pumpAndSettle();
        final sent = next.posts.where((c) => c['type'] == 'send');
        expect(sent, committed ? isEmpty : equals([original]));
        expect(
          next.rows.where((r) => r['text'] == 'Testo iniziale'),
          hasLength(1),
        );
        expect(t.widget<TextField>(input).controller!.text, 'Bozza successiva');
        expect(find.text('Invio precedente'), findsNothing);
        await t.pumpWidget(const SizedBox());
        api.close();
        next.close();
      },
    );
  }
  testWidgets('a mismatched participant cannot open stored drafts or send', (
    t,
  ) async {
    final api = _Api()..wrongActor = true;
    final vault = _Vault();
    await open(t, api, vault);
    expect(vault.reads, 0);
    expect(find.byKey(const Key('direct-composer')), findsNothing);
    expect(api.posts, isEmpty);
    await t.pumpWidget(const SizedBox());
    api.close();
  });
  testWidgets(
    'a quoted direct message stays above the keyboard in portrait and landscape',
    (tester) async {
      final api = _Api();
      api.rows.add(api.message(1));
      final store = _Vault();
      final device = tester.view;
      addTearDown(device.reset);
      device.devicePixelRatio = 1;
      for (final size in [const Size(390, 844), const Size(640, 320)]) {
        device.physicalSize = size;
        final keyboard = size.height > 400 ? 310.0 : 130.0;
        device.viewInsets = FakeViewPadding(bottom: keyboard);
        await open(tester, api, store);
        final input = find.byKey(const Key('direct-composer'));
        if (find.byTooltip('Rimuovi citazione').evaluate().isEmpty) {
          await tester.tap(find.byTooltip('Rispondi a Matteo'));
        }
        await tester.enterText(input, '/test prima riga\nseconda riga');
        await tester.pumpAndSettle();
        expect(
          tester.getRect(input).bottom,
          lessThanOrEqualTo(size.height - keyboard),
        );
        expect(tester.getRect(input).width, greaterThan(size.width * .72));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      api.close();
    },
  );
  test('the old workspace journal payload is recovered only for that workspace', () async {
    final vault = _Vault(), api = _Api();
    final group = ChatJournal(
      vault: vault,
      origin: api.origin,
      actor: api.actorId,
      workspace: _Api.chat,
    );
    final direct = ChatJournal(
      vault: vault,
      origin: api.origin,
      actor: api.actorId,
      workspace: _Api.chat,
      direct: true,
    );
    const previousKey =
        'rimiam.chat.v1.b29f813875cab2483d72f684acc9a5880d6e629de8430b980c0950b87df82f1d';
    vault.records[previousKey] = jsonEncode({
      'v': 1,
      'revision': 2,
      'text': 'Bozza del gruppo',
      'pending': {
        'id': _Api.messageId(3),
        'content': 'Bozza del gruppo',
        'draftRevision': 2,
      },
    });
    await group.open();
    await direct.open();
    expect(group.key, previousKey);
    expect(group.text, 'Bozza del gruppo');
    expect(group.pending!.id, _Api.messageId(3));
    expect(group.pending!.quoteId, isNull);
    expect(direct.text, isEmpty);
    expect(direct.pending, isNull);
    api.close();
  });
}
