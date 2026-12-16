import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/api.dart';
import '../lib/session_shield.dart';
import '../lib/studio_theme.dart';

class _Local extends Fake implements LocalAuthentication {
  Future<bool> Function() result = () async => true;
  int attempts = 0;
  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    expect(biometricOnly, isTrue);
    expect(persistAcrossBackgrounding, isFalse);
    expect(sensitiveTransaction, isTrue);
    attempts++;
    return result();
  }
}

class _Account extends RimiamApi {
  _Account() : super(Uri.parse('https://example.test')) {
    actorId = 'local';
  }
  bool enabled = false;
  bool failLogout = false;
  int logouts = 0;
  @override
  bool get biometricLock => enabled;
  @override
  Future<void> setBiometricLock(bool value) async => enabled = value;
  @override
  Future<void> logout() async {
    logouts++;
    actorId = '';
    if (failLogout) throw StateError('offline');
    enabled = false;
  }
}

void main() {
  late _Local local;
  late _Account api;
  late SessionShieldState shield;
  late int cleared;

  Future<void> app(WidgetTester t, {bool locked = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    local = _Local();
    api = _Account()..enabled = locked;
    cleared = 0;
    addTearDown(api.close);
    await t.pumpWidget(
      MaterialApp(
        theme: studioTheme(Brightness.light),
        builder: (_, child) => SessionShield(
          clearPending: () async {
            cleared++;
          },
          authenticator: local,
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: api.actorId.isEmpty
                ? const Text('Accedi')
                : ListView(
                    children: [
                      const Text('Riservato'),
                      StudioToolsMenu(
                        tooltip: 'Strumenti dello spazio',
                        onSelected: (name) {},
                        tools: const [
                          StudioTool(
                            'private',
                            'Diario dello spazio',
                            Icons.book,
                          ),
                        ],
                      ),
                      SessionLockSetting(api: api),
                    ],
                  ),
          ),
        ),
      ),
    );
    shield = t.state(find.byType(SessionShield));
  }

  Future<void> lifecycle(WidgetTester t, AppLifecycleState state) async {
    t.binding.handleAppLifecycleStateChanged(state);
    await t.pumpAndSettle();
  }

  Future<void> background(WidgetTester t) async {
    await lifecycle(t, AppLifecycleState.inactive);
    await lifecycle(t, AppLifecycleState.hidden);
    await lifecycle(t, AppLifecycleState.paused);
    await lifecycle(t, AppLifecycleState.hidden);
    await lifecycle(t, AppLifecycleState.inactive);
    await lifecycle(t, AppLifecycleState.resumed);
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  testWidgets(
    'the OS preview channel gets only a local enable or disable bit',
    (t) async {
      const channel = MethodChannel('rimiam/app_privacy');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final values = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'protectPreview');
        values.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await app(t);
      await shield.bind(api);
      await tap(t, 'Blocco biometrico');
      await tap(t, 'Blocco biometrico');
      expect(values, [false, true, false]);
    },
  );

  testWidgets('320 px and 200 percent text allow access to the menu and lock', (
    t,
  ) async {
    await app(t);
    await shield.bind(api);
    t.view.physicalSize = const Size(320, 568);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Strumenti dello spazio'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.ensureVisible(find.text('Diario dello spazio'));
    await tap(t, 'Diario dello spazio');
    await tap(t, 'Blocco biometrico');
    await background(t);
    expect(find.text('Riservato'), findsNothing);
    await t.ensureVisible(find.text('Sblocca'));
    await tap(t, 'Sblocca');
    expect(find.text('Riservato'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('tablet keeps the anchored tools menu', (t) async {
    await app(t);
    await shield.bind(api);
    t.view.physicalSize = const Size(900, 800);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Strumenti dello spazio'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Diario dello spazio'), findsOneWidget);
  });

  testWidgets(
    'a session is unlocked by default and an unverified setting change is rejected',
    (t) async {
      await app(t);
      expect(await shield.bind(api), isTrue);
      await background(t);
      expect(find.text('Riservato'), findsOneWidget);
      expect(local.attempts, 0);
      local.result = () async => false;
      await tap(t, 'Blocco biometrico');
      expect(api.enabled, isFalse);
      expect(find.text('Verifica non completata. Riprova.'), findsOneWidget);
      local.result = () async => true;
      await tap(t, 'Blocco biometrico');
      expect(api.enabled, isTrue);
      local.result = () async => false;
      await tap(t, 'Blocco biometrico');
      expect(api.enabled, isTrue);
      local.result = () async => true;
      await tap(t, 'Blocco biometrico');
      expect(api.enabled, isFalse);
      expect(local.attempts, 4);
    },
  );

  testWidgets(
    'resume protects the modal and restores the same sheet only on success',
    (t) async {
      await app(t);
      await shield.bind(api);
      await tap(t, 'Blocco biometrico');
      await t.tap(find.byTooltip('Strumenti dello spazio'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await lifecycle(t, AppLifecycleState.inactive);
      expect(find.text('Diario dello spazio'), findsNothing);
      await lifecycle(t, AppLifecycleState.resumed);
      expect(find.text('Diario dello spazio'), findsOneWidget);
      await background(t);
      expect(find.text('Diario dello spazio'), findsNothing);
      expect(find.text('Riservato'), findsNothing);
      local.result = () async => false;
      await tap(t, 'Sblocca');
      expect(find.text('Diario dello spazio'), findsNothing);
      expect(find.text('RIMIAM è bloccata'), findsOneWidget);
      local.result = () async => true;
      await tap(t, 'Sblocca');
      expect(find.text('Diario dello spazio'), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await background(t);
      await tap(t, 'Esci e accedi di nuovo');
      expect(find.byType(BottomSheet, skipOffstage: false), findsNothing);
      expect(find.text('Accedi'), findsOneWidget);
    },
  );

  testWidgets(
    'cold restart requires a fresh confirmation, late callback cannot unlock',
    (t) async {
      await app(t, locked: true);
      final ready = shield.bind(api);
      await t.pumpAndSettle();
      final pending = Completer<bool>();
      local.result = () => pending.future;
      await tap(t, 'Sblocca');
      await background(t);
      pending.complete(true);
      await t.pumpAndSettle();
      expect(find.text('Riservato'), findsNothing);
      expect(find.text('Sblocca'), findsOneWidget);
      local.result = () async => true;
      await tap(t, 'Sblocca');
      expect(await ready, isTrue);
      expect(find.text('Riservato'), findsOneWidget);
      expect(local.attempts, 2);
    },
  );

  testWidgets(
    'hardware unavailable stays locked and failed logout retries without opening account',
    (t) async {
      await app(t, locked: true);
      final ready = shield.bind(api);
      await t.pumpAndSettle();
      local.result = () async => throw const LocalAuthException(
        code: LocalAuthExceptionCode.noBiometricHardware,
      );
      await tap(t, 'Sblocca');
      expect(find.textContaining('non supporta'), findsOneWidget);
      expect(find.text('Riservato'), findsNothing);
      api.failLogout = true;
      await tap(t, 'Esci e accedi di nuovo');
      expect(find.text('Riservato'), findsNothing);
      expect(find.text('Sblocca'), findsNothing);
      expect(find.text('Riprova'), findsOneWidget);
      api.failLogout = false;
      await tap(t, 'Riprova');
      expect(await ready, isFalse);
      expect(api.logouts, 2);
      expect(cleared, 2);
      expect(find.text('Accedi'), findsOneWidget);
      expect(find.text('Riservato', skipOffstage: false), findsNothing);
    },
  );
}
