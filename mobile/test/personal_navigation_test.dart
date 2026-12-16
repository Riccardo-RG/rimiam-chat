import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/chat_journal.dart';
import '../lib/personal_navigation.dart';

class _Pins implements DraftVault {
  final values = <String, String>{};
  bool locked = false;
  @override
  Future<String?> read(String key) async {
    if (locked) throw StateError('Locked');
    return values[key];
  }

  @override
  Future<void> replace(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

class _Api extends RimiamApi {
  _Api({String actor = 'owner', int port = 3102})
    : super(Uri.parse('http://127.0.0.1:$port')) {
    actorId = actor;
  }
  Completer<Map<String, dynamic>>? deferred;
  int reads = 0;
  @override
  Future<Map<String, dynamic>> get(String path) async {
    expect(path, '/api/v1/workspaces');
    reads++;
    return deferred?.future ??
        Future.value({
          'workspaces': [
            {
              'id': 'w',
              'name': 'Spazio riservato',
              'lastActivityAt': '2026-11-26T09:00:00Z',
            },
          ],
        });
  }
}

class _Routes extends NavigatorObserver {
  final pages = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pages.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pages.remove(route);
  }
}

Widget entry(_Api api, _Routes routes, {bool edit = false, DraftVault? vault}) {
  final actor = api.actorId;
  Widget section(PersonalSection s) => PopScope(
    canPop: !(edit && s == PersonalSection.today),
    child: Scaffold(
      appBar: AppBar(title: PersonalNavTitle(s.label)),
      body: Text('Contenuto · ${s.label}'),
    ),
  );
  return MaterialApp(
    navigatorObservers: [routes],
    home: PersonalNavigation(
      api: api,
      vault: vault ?? const DeviceDraftVault(),
      initial: PersonalSection.home,
      child: section(PersonalSection.home),
      buildSection: section,
      sessionIsCurrent: () => api.actorId == actor,
      openSpace: (_, _) async {},
    ),
  );
}

Future<void> menu(WidgetTester t, String label) async {
  await t.tap(find.byTooltip('Apri menu di navigazione'));
  await t.pumpAndSettle();
  final item = find.descendant(
    of: find.byType(Drawer),
    matching: find.text(label),
  );
  await t.ensureVisible(item);
  await t.tap(item);
  await t.pumpAndSettle();
}

void main() {
  void screen(WidgetTester t, Size size) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
  }

  testWidgets(
    'a landscape notch does not squeeze the space names on a phone or tablet',
    (t) async {
      final api = _Api();
      addTearDown(api.close);
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(874, 402);
      t.view.padding = const FakeViewPadding(left: 62, right: 62);
      t.view.viewPadding = const FakeViewPadding(left: 62, right: 62);
      await t.pumpWidget(entry(api, _Routes(), vault: _Pins()));
      await t.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      await t.tap(find.byTooltip('Apri menu di navigazione'));
      await t.pumpAndSettle();
      final name = find.text('Spazio riservato');
      expect(t.getSize(name).width, greaterThan(100));
      await t.tap(name);
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(1024, 768);
      await t.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(t.getSize(name).width, greaterThan(100));
      expect(t.getTopLeft(name).dx, greaterThan(62));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a pinned space stays local to the account and server and never restores a lost membership',
    (t) async {
      screen(t, const Size(1024, 768));
      final vault = _Pins();
      final pin = find.byTooltip('Fissa spazio');
      final unpin = find.byTooltip('Rimuovi dai fissati');
      final recent = find.text('Spazio recente');
      final old = find.text('Spazio riservato');
      Future<void> visit({
        String owner = 'owner',
        int port = 3102,
        bool revoked = false,
      }) async {
        await t.pumpWidget(const SizedBox());
        final api = _Api(actor: owner, port: port);
        addTearDown(api.close);
        api.deferred = Completer()
          ..complete({
            'workspaces': [
              {
                'id': 'recent',
                'name': 'Spazio recente',
                'lastActivityAt': '2026-11-27T09:00:00Z',
              },
              if (!revoked)
                {
                  'id': 'old',
                  'name': 'Spazio riservato',
                  'lastActivityAt': '2026-11-25T09:00:00Z',
                },
            ],
          });
        await t.pumpWidget(entry(api, _Routes(), vault: vault));
        await t.pumpAndSettle();
      }

      await visit();
      expect(t.getTopLeft(old).dy, greaterThan(t.getTopLeft(recent).dy));
      await t.tap(pin.last);
      await t.pumpAndSettle();
      expect(t.getTopLeft(old).dy, lessThan(t.getTopLeft(recent).dy));
      expect(vault.values.values.single, '["old"]');
      await visit(owner: 'other');
      expect(unpin, findsNothing);
      await visit(port: 3103);
      expect(unpin, findsNothing);
      await visit(revoked: true);
      expect(old, findsNothing);
      expect(unpin, findsNothing);
      await visit();
      expect(t.getTopLeft(old).dy, lessThan(t.getTopLeft(recent).dy));
      vault.locked = true;
      await t.tap(unpin);
      await t.pumpAndSettle();
      expect(
        find.text('Impossibile salvare la preferenza su questo dispositivo.'),
        findsOneWidget,
      );
      expect(vault.values.values.single, '["old"]');
      vault.locked = false;
      await t.tap(unpin);
      await t.pumpAndSettle();
      expect(vault.values, isEmpty);
      expect(t.getTopLeft(old).dy, greaterThan(t.getTopLeft(recent).dy));
    },
  );

  testWidgets(
    'phone menu keeps one personal route and returns to Home after switching between chat and today',
    (t) async {
      screen(t, const Size(390, 844));
      final api = _Api(), routes = _Routes();
      addTearDown(api.close);
      await t.pumpWidget(entry(api, routes));
      await t.pumpAndSettle();
      await menu(t, 'Tu ed Emme');
      expect(find.text('Contenuto · Tu ed Emme'), findsOneWidget);
      expect(routes.pages.length, 2);
      await menu(t, 'Oggi');
      expect(find.text('Contenuto · Oggi'), findsOneWidget);
      expect(routes.pages.length, 2);
      await menu(t, 'I tuoi spazi');
      expect(find.text('Contenuto · I tuoi spazi'), findsOneWidget);
      expect(routes.pages.length, 1);
      await menu(t, 'Tu ed Emme');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Contenuto · I tuoi spazi'), findsOneWidget);
      expect(routes.pages.length, 1);
    },
  );

  testWidgets(
    'phone destinations share one route and preserve Back at large text',
    (t) async {
      screen(t, const Size(320, 568));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _Api(), routes = _Routes();
      addTearDown(api.close);
      await t.pumpWidget(entry(api, routes));
      await t.pumpAndSettle();
      Future<void> tapDestination(String label) async {
        final item = find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tapDestination('Diario');
      expect(find.text('Contenuto · Diario personale'), findsOneWidget);
      await tapDestination('Oggi');
      expect(find.text('Contenuto · Oggi'), findsOneWidget);
      expect(routes.pages.length, 2);
      await tapDestination('Spazi');
      expect(routes.pages.length, 1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'tablet displays the persistent sidebar, respects edit guards and masks the previous actor’s delayed listing',
    (t) async {
      screen(t, const Size(1024, 768));
      final api = _Api(), routes = _Routes();
      addTearDown(api.close);
      await t.pumpWidget(entry(api, routes, edit: true));
      await t.pumpAndSettle();
      expect(find.byTooltip('Apri menu di navigazione'), findsNothing);
      expect(find.text('Spazio riservato'), findsOneWidget);
      api.deferred = Completer();
      await t.tap(find.text('Oggi'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tu ed Emme'));
      await t.pumpAndSettle();
      expect(find.text('Contenuto · Oggi'), findsOneWidget);
      expect(
        find.text('Chiudi la modifica in corso prima di cambiare sezione.'),
        findsOneWidget,
      );
      api.actorId = 'other';
      api.deferred!.complete({
        'workspaces': [
          {'id': 'x', 'name': 'Risultato precedente'},
        ],
      });
      await t.pumpAndSettle();
      expect(find.text('Risultato precedente'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Contenuto · Oggi'), findsNothing);
      expect(find.text('Spazio riservato'), findsNothing);
    },
  );
}
