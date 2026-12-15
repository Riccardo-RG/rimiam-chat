import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/message_search.dart';
import '../lib/message_diary.dart';
import '../lib/diary.dart';
import '../lib/studio_theme.dart';

typedef Json = Map<String, dynamic>;

class DiaryFixture extends RimiamApi {
  DiaryFixture() : super(Uri.parse('http://localhost')) {
    actorId = 'alice';
  }
  int version = 1;
  bool stale = false, lost = false, hidden = false;
  bool removed = false;
  Completer<void>? posting;
  final writes = <({String path, Json data})>[];
  @override
  String newId() => 'new';
  @override
  Future<Json> get(String path) async => {
    'version': version,
    'linked': version > 1,
    'canWrite': true,
    'entries': [
      {
        'id': 'note',
        'authorName': 'Alice',
        'authorId': 'alice',
        'body': 'Nota breve',
        'createdAt': '2026-12-01T10:00:00Z',
        'individuallyLinked': false,
        'sourceMessage': hidden
            ? null
            : {'workspaceId': 'group', 'messageId': 'original'},
      },
    ],
    'next': null,
  };
  @override
  Future<Json> post(String path, Json body) async {
    if (path == '/api/v1/personal-space') return {'id': 'own'};
    writes.add((path: path, data: body));
    await posting?.future;
    if (removed) throw const ApiError(404, 'MESSAGE_NOT_FOUND');
    if (stale) {
      stale = false;
      version++;
      throw const ApiError(409, 'STATE_STALE');
    }
    if (lost) {
      lost = false;
      throw const SocketException('receipt');
    }
    return {'id': body['id'], 'linked': false, 'version': version};
  }
}

Future<void> openCapture(
  WidgetTester t,
  DiaryFixture api, {
  bool contribute = true,
}) async {
  addTearDown(api.close);
  await t.pumpWidget(
    MaterialApp(
      theme: studioTheme(Brightness.dark),
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push<bool>(
              c,
              MaterialPageRoute(
                builder: (_) => MessageDiaryPage(
                  api: api,
                  workspace: 'group',
                  name: 'Studio',
                  message: 'original',
                  canContribute: contribute,
                ),
              ),
            ),
            child: const Text('Apri'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Apri'));
  await t.pumpAndSettle();
}

Future<void> save(WidgetTester t, String label) async {
  final btn = find.text(label);
  await t.ensureVisible(btn);
  await t.tap(btn);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'a message note defaults to private and retries with the same recipient and id',
    (t) async {
      final api = DiaryFixture()..lost = true;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      await openCapture(t, api);
      expect(find.text('Diario personale'), findsOneWidget);
      await t.enterText(find.byType(TextField), '  Da discutere  ');
      await t.pump();
      await save(t, 'Salva nota');
      expect(api.writes.single.path, '/api/v1/workspaces/own/diary');
      expect(api.writes.single.data, {
        'id': 'new',
        'action': 'create',
        'expectedActorId': 'alice',
        'body': 'Da discutere',
        'expectedVersion': 1,
        'sourceMessage': {'workspaceId': 'group', 'messageId': 'original'},
      });
      expect(t.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
      await save(t, 'Riprova');
      expect(api.writes[0].data, api.writes[1].data);
      expect(api.writes[0].path, api.writes[1].path);
      expect(find.text('Apri'), findsOneWidget);
    },
  );
  testWidgets(
    'shared destination rechecks journal visibility after a concurrent context change',
    (t) async {
      final api = DiaryFixture()..stale = true;
      await openCapture(t, api);
      await save(t, 'Diario personale');
      await save(t, 'Diario dello spazio');
      await t.enterText(find.byType(TextField), 'Nota breve');
      await t.pump();
      await save(t, 'Salva nota');
      expect(api.writes.single.path, '/api/v1/workspaces/group/diary');
      expect(find.textContaining('Questo diario è collegato.'), findsOneWidget);
      expect(find.text('Nota breve'), findsOneWidget);
      await save(t, 'Salva nota');
      expect(api.writes.last.data['expectedVersion'], 2);
    },
  );
  testWidgets(
    'Back cannot discard a pending save, success still closes the editor',
    (t) async {
      final api = DiaryFixture()..posting = Completer<void>();
      await openCapture(t, api);
      await t.enterText(find.byType(TextField), 'Nota in corso');
      await t.pump();
      await t.tap(find.text('Salva nota'));
      await t.pump();
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Salvataggio…'),
            )
            .onPressed,
        isNull,
      );
      await t.binding.handlePopRoute();
      await t.pump();
      expect(find.byType(MessageDiaryPage), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(api.writes, hasLength(1));
      api.posting!.complete();
      await t.pumpAndSettle();
      expect(find.text('Apri'), findsOneWidget);
      expect(api.writes, hasLength(1));
    },
  );
  testWidgets(
    'an uncertain save needs an explicit exit and never retries on Back',
    (t) async {
      final api = DiaryFixture()..lost = true;
      await openCapture(t, api);
      await t.enterText(find.byType(TextField), 'Nota senza ricevuta');
      await t.pump();
      await save(t, 'Salva nota');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Verifica salvataggio'), findsOneWidget);
      await save(t, 'Annulla');
      expect(find.text('Nota senza ricevuta'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await save(t, 'Chiudi comunque');
      expect(find.text('Apri'), findsOneWidget);
      expect(api.writes, hasLength(1));
    },
  );
  testWidgets(
    'a withdrawn message ends retries without losing the text to copy',
    (t) async {
      final api = DiaryFixture()..lost = true;
      await openCapture(t, api);
      await t.enterText(find.byType(TextField), 'Nota da recuperare');
      await t.pump();
      await save(t, 'Salva nota');
      api.removed = true;
      await save(t, 'Riprova');
      expect(api.writes.last.data, api.writes.first.data);
      expect(
        find.text('Il messaggio originale non è più disponibile.'),
        findsOneWidget,
      );
      expect(find.text('Riprova'), findsNothing);
      expect(find.text('Salva nota'), findsNothing);
      expect(find.text('Nota da recuperare'), findsOneWidget);
      await save(t, 'Chiudi');
      expect(find.text('Apri'), findsOneWidget);
      expect(api.writes, hasLength(2));
    },
  );
  testWidgets('a reader can only save a personal note', (t) async {
    final api = DiaryFixture();
    await openCapture(t, api, contribute: false);
    expect(find.text('Diario dello spazio'), findsNothing);
    expect(find.text('La nota è visibile solo a te.'), findsOneWidget);
  });
  for (final hidden in [false, true]) {
    testWidgets('diary opens an available source only, hidden=$hidden', (
      t,
    ) async {
      final api = DiaryFixture()..hidden = hidden;
      addTearDown(api.close);
      String? target;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () async {
                  target = await Navigator.push<String>(
                    c,
                    MaterialPageRoute(
                      builder: (_) => DiaryPage(api: api, workspaceId: 'group'),
                    ),
                  );
                },
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      );
      await save(t, 'Apri');
      if (hidden) {
        expect(find.text('Vai al messaggio'), findsNothing);
        expect(
          find.text('Il messaggio originale non è più disponibile.'),
          findsOneWidget,
        );
      } else {
        await save(t, 'Vai al messaggio');
        expect(target, 'original');
      }
    });
  }
  testWidgets(
    'finder fits landscape keyboard with large type and closes on background',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(640, 320);
      addTearDown(t.view.reset);
      final states = <bool>[];
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: MessageSearchButton(
              onOpenChanged: states.add,
              rows: () => [],
              jump: (_) => fail('no results'),
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Cerca nella chat'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 215);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.enterText(find.byType(TextField), 'Nessuna');
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(states, [true, false]);
      expect(find.byType(TextField), findsNothing);
    },
  );
  testWidgets(
    'the chat finder searches text and author and refreshes after withdrawal',
    (t) async {
      final rows = <SearchRow>[
        (
          id: '1',
          author: 'Elisa',
          text: 'Caffè in ufficio',
          date: DateTime(2026, 12, 15),
        ),
        (
          id: '2',
          author: 'Luigi',
          text: 'Una nota',
          date: DateTime(2026, 12, 14),
        ),
      ];
      String? target;
      late StateSetter update;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (c, set) {
                update = set;
                return MessageSearchButton(
                  rows: () => rows,
                  jump: (id) => target = id,
                );
              },
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Cerca nella chat'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'CAFFE');
      await t.pumpAndSettle();
      expect(find.text('Caffè in ufficio'), findsOneWidget);
      update(() => rows.removeAt(0));
      await t.pumpAndSettle();
      expect(find.text('Caffè in ufficio'), findsNothing);
      await t.enterText(find.byType(TextField), 'Luigi');
      await t.pumpAndSettle();
      await t.tap(find.text('Una nota'));
      await t.pumpAndSettle();
      expect(target, '2');
    },
  );
}
