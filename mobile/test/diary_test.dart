import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/diary.dart';
import '../lib/workspace_governance.dart';

typedef Json = Map<String, dynamic>;

class _Api extends RimiamApi {
  _Api() : super(Uri.parse('http://localhost')) {
    actorId = 'me';
  }
  final commands = <Json>[], reads = <String>[], personal = <Json>[];
  late final rows = [
    _entry('new', 'Nota di oggi', 'Marta'),
    _entry('old', 'Nota di ieri', 'Giulia'),
  ];
  bool linked = false, canWrite = true, denied = false;
  bool loseCreateReceipt = false, concurrentChange = false;
  String? serverActor;
  Completer<void>? gate;
  int version = 1, ids = 0;
  Json _entry(String id, String body, String author) => {
    'id': id,
    'body': body,
    'authorId': author,
    'authorName': author,
    'createdAt': id == 'old' ? '2026-11-29T08:00:00Z' : '2026-11-30T08:00:00Z',
  };
  @override
  String newId() => 'entry-${++ids}';
  @override
  Future<Json> get(String path) async {
    reads.add(path);
    await gate?.future;
    if (denied) throw const ApiError(403, 'WORKSPACE_ACCESS_REQUIRED');
    if (path.endsWith('/workspace')) {
      return {
        'workspace': {'id': 'group'},
        'members': [
          {'user_id': 'me', 'active': true, 'contributes': true},
        ],
      };
    }
    final single = Uri.parse(path).queryParameters['entry'];
    if (single != null) {
      return {
        'entries': rows.where((r) => r['id'] == single).toList(),
        'next': null,
        'canWrite': canWrite,
        'linked': linked,
        'version': version,
      };
    }
    final before = Uri.parse(path).queryParameters['before'];
    final start = before == null
        ? 0
        : rows.indexWhere((r) => r['id'] == before) + 1;
    final page = rows.skip(start).take(1).toList();
    return {
      'entries': page,
      'next': start + page.length < rows.length ? page.last['id'] : null,
      'canWrite': canWrite,
      'linked': linked,
      'version': version,
    };
  }

  @override
  Future<Json> post(String path, Json body) async {
    if (path == '/api/v1/personal-space') {
      personal.add(body);
      return {'id': 'my-archive'};
    }
    commands.add(body);
    if (body['expectedActorId'] != (serverActor ?? actorId)) {
      throw const ApiError(409, 'AUTH_CONTEXT_CHANGED');
    }
    if (body['action'] == 'link') {
      if (concurrentChange) {
        concurrentChange = false;
        linked = true;
        version++;
        throw const ApiError(409, 'STATE_STALE');
      }
      expect(body['expectedVersion'], version);
      linked = body['linked'] as bool;
      return {'id': 'scope', 'version': ++version, 'linked': linked};
    }
    if (!rows.any((r) => r['id'] == body['id'])) {
      rows.insert(0, _entry(body['id'], body['body'], 'me'));
    }
    if (loseCreateReceipt) {
      loseCreateReceipt = false;
      throw const SocketException('Reply lost');
    }
    return {'id': body['id'], 'version': version, 'linked': linked};
  }
}

void main() {
  Future<void> show(WidgetTester t, _Api api, {String? space = 'group'}) async {
    await t.pumpWidget(
      MaterialApp(
        home: DiaryPage(api: api, workspaceId: space),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    final target = find.text(text);
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pumpAndSettle();
  }

  SwitchListTile toggle(WidgetTester t) =>
      t.widget(find.byType(SwitchListTile));

  testWidgets('diario di gruppo in ordine, opzione unica e pagine precedenti', (
    t,
  ) async {
    final api = _Api();
    await show(t, api);
    expect(api.reads, ['/api/v1/workspaces/group/diary']);
    expect(find.text('Nota di oggi'), findsOneWidget);
    expect(find.textContaining('Marta · '), findsOneWidget);
    expect(toggle(t).value, isFalse);
    await tap(t, 'Note precedenti');
    expect(api.reads.last, '/api/v1/workspaces/group/diary?before=new');
    expect(
      t.getTopLeft(find.text('Nota di oggi')).dy,
      lessThan(t.getTopLeft(find.text('Nota di ieri')).dy),
    );
    expect(find.byType(SwitchListTile), findsOneWidget);
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    expect(api.commands, [
      {
        'action': 'link',
        'expectedActorId': 'me',
        'linked': true,
        'expectedVersion': 1,
      },
    ]);
    expect(toggle(t).value, isTrue);
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    expect(api.commands.last, {
      'action': 'link',
      'expectedActorId': 'me',
      'linked': false,
      'expectedVersion': 2,
    });
  });

  testWidgets(
    'appunto personale nell’archivio dell’account, un ID anche dopo perdita della risposta',
    (t) async {
      final api = _Api()..loseCreateReceipt = true;
      await show(t, api, space: null);
      expect(api.personal.single, {'expectedActorId': 'me'});
      expect(api.reads.single, '/api/v1/workspaces/my-archive/diary');
      await tap(t, 'Aggiungi nota');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Salva nota'),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextField), ' Ritirare la tavola ');
      await t.pumpAndSettle();
      await tap(t, 'Salva nota');
      expect(t.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
      await tap(t, 'Salva nota');
      expect(api.commands.first, {
        'action': 'create',
        'expectedActorId': 'me',
        'id': 'entry-1',
        'body': 'Ritirare la tavola',
      });
      expect(api.commands.last, api.commands.first);
      expect(find.text('Ritirare la tavola'), findsOneWidget);
      expect(api.rows.where((r) => r['id'] == 'entry-1'), hasLength(1));
      expect(toggle(t).value, isFalse);
    },
  );

  testWidgets(
    'lettore consulta e non cambia il diario, accesso revocato oscura le note',
    (t) async {
      final api = _Api()..canWrite = false;
      await show(t, api);
      expect(toggle(t).onChanged, isNull);
      expect(find.text('Aggiungi nota'), findsNothing);
      expect(find.text('Nota di oggi'), findsOneWidget);
      api.denied = true;
      api.gate = Completer<void>();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.text('Nota di oggi'), findsNothing);
      api.gate!.complete();
      await t.pumpAndSettle();
      expect(find.text('Nota di oggi'), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.text('Riprova'), findsOneWidget);
    },
  );

  testWidgets(
    'il cambio di identità sul server protegge la nota dell’autore originario',
    (t) async {
      final api = _Api();
      await show(t, api);
      await tap(t, 'Aggiungi nota');
      await t.enterText(find.byType(TextField), 'Nota di me');
      await t.pump();
      api.serverActor = 'altro-membro';
      await tap(t, 'Salva nota');
      expect(api.commands.single['expectedActorId'], 'me');
      expect(api.rows.any((r) => r['body'] == 'Nota di me'), isFalse);
      expect(find.text('Nota di oggi'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Riprova'), findsOneWidget);
    },
  );

  testWidgets('una modifica concorrente rilegge la scelta del gruppo', (
    t,
  ) async {
    final api = _Api()..concurrentChange = true;
    await show(t, api);
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    expect(api.reads, hasLength(2));
    expect(toggle(t).value, isTrue);
  });

  testWidgets(
    'una fonte citata apre solo la nota richiesta, con autore e data',
    (t) async {
      final api = _Api();
      await t.pumpWidget(
        MaterialApp(
          home: GroupReferencePage(
            group: GroupGovernance(
              api,
              'group',
              direction: false,
              referencesOnly: true,
            ),
            reference: {
              'kind': 'diary_entry',
              'id': 'old',
              'version': 1,
              'label': 'Nota del diario',
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(api.reads, [
        '/api/v1/workspaces/group/workspace',
        '/api/v1/workspaces/group/diary?entry=old',
      ]);
      expect(find.text('Nota di ieri'), findsOneWidget);
      expect(find.textContaining('Giulia · '), findsOneWidget);
      expect(find.text('Nota di oggi'), findsNothing);
      expect(find.text('Vai al messaggio'), findsNothing);
    },
  );
}
