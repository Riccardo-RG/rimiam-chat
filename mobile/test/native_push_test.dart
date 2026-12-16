import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rimiam_mobile/api.dart';
import 'package:rimiam_mobile/native_push.dart';
import 'package:rimiam_mobile/participant_profile.dart';

const workspace = 'b05da1aa-fd1d-491b-a51d-ec8cd00409b6',
    deviceId = '60d1c461-0225-442e-b60a-dc902617370b',
    delivery = '5c3c7df8-d2d5-4f67-8943-146454d48c12',
    message = 'd10b4f39-60da-4611-a62c-390aa27ccd33';
const address = (id: delivery, deviceId: deviceId);
const channel = MethodChannel('rimiam/native_push');

class TestApi extends RimiamApi {
  TestApi([String host = 'https://example.test']) : super(Uri.parse(host)) {
    actorId = 'recipient';
  }
  bool optedIn = false, configured = true;
  Map<String, dynamic> target = {
    'workspaceId': workspace,
    'messageId': message,
  };
  final paths = <String>[], writes = <Map<String, dynamic>>[];
  int? reject;
  @override
  Future<Map<String, dynamic>> get(String path) async {
    paths.add(path);
    if (reject != null) throw ApiError(reject!, 'PUSH_DELIVERY_UNAVAILABLE');
    if (path == '/api/v1/profile')
      return {
        'id': actorId,
        'name': 'Ada',
        'email': 'ada@example.test',
        'version': 1,
      };
    if (path == '/api/v1/identity-photos')
      return {
        'actor': actorId,
        'own': {'present': false, 'version': 0},
      };
    if (path.contains('/target?')) return target;
    return {
      'configured': configured,
      'optedIn': optedIn,
      'enabled': optedIn,
      'deviceId': optedIn ? deviceId : null,
    };
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    paths.add(path);
    if (path == '/api/v1/personal-space') {
      expect(body, {'expectedActorId': actorId});
      return {'id': workspace};
    }
    writes.add(body);
    optedIn = body['operation'] == 'enable';
    return {'enabled': optedIn, 'deviceId': deviceId};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late TestApi api;
  late bool allowed, osConfigured;
  late String token;
  Object? pending;
  late List<String> native;
  bool failReading = false;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    api = TestApi();
    native = [];
    allowed = true;
    osConfigured = true;
    token = 'a' * 64;
    pending = null;
    failReading = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call.method);
      return switch (call.method) {
        'status' => {'configured': osConfigured, 'allowed': allowed},
        'request' => allowed,
        'token' =>
          failReading ? throw PlatformException(code: 'unavailable') : token,
        'pending' => pending,
        'ack' => pending = null,
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('individua soltanto l’indirizzo opaco delle notifiche APNs attuali, precedenti e FCM', () {
    expect(
      notificationAddress({
        'body': {'id': delivery, 'deviceId': deviceId},
      }),
      address,
    );
    expect(
      notificationAddress({
        'id': delivery,
        'deviceId': deviceId,
        'workspaceId': 'forged',
      }),
      address,
    );
    expect(
      notificationAddress({
        'deviceId': deviceId,
        'url': 'https://example.test',
      }),
      null,
    );
    expect(notificationAddress({'id': '?a=b', 'deviceId': deviceId}), null);
  });
  test('il consenso usa una installazione stabile per origine e un vincolo distinto per account', () async {
    final reg = PushRegistration(api, NativePushDevice.instance, 'apns');
    allowed = false;
    expect(await reg.enable(workspace), isFalse);
    expect(api.writes, isEmpty);
    expect(native, isNot(contains('token')));
    allowed = true;
    await reg.enable(workspace);
    final first = api.writes.single;
    expect(first, containsPair('consent', true));
    expect(first['subscription'], {'provider': 'apns', 'token': token});
    expect(first['localizedAlerts'], true);
    await reg.enable(workspace);
    expect(api.writes.last['installation'], first['installation']);
    expect(await reg.resolve(address), (
      workspaceId: workspace,
      messageId: message,
      reminder: null,
      workId: null,
    ));
    expect(api.paths.last, contains('anchor=message'));
    expect(api.paths.last, contains('occurrence=1'));
    api.target = {
      'workspaceId': workspace,
      'reminder': {'id': message, 'version': 2, 'at': '2026-11-29T11:00:00Z'},
    };
    expect((await reg.resolve(address))?.reminder, (
      workspaceId: workspace,
      id: message,
      version: 2,
      at: DateTime.utc(2026, 11, 29, 11),
    ));
    api.target['reminder']['at'] = 'invalid';
    expect(await reg.resolve(address), isNull);
    api.target = {'workspaceId': workspace, 'workId': delivery};
    expect((await reg.resolve(address))?.workId, delivery);
    expect(api.paths.last, contains('research=1'));
    api.target['messageId'] = message;
    expect(await reg.resolve(address), null);
    api.target = {'workspaceId': workspace, 'workId': 'invalid'};
    expect(await reg.resolve(address), null);
    api.actorId = 'other';
    expect(await reg.resolve(address), null);
    expect((await reg.binding()), isEmpty);
    final another = PushRegistration(
      TestApi('https://other.test'),
      NativePushDevice.instance,
      'apns',
    );
    expect(await another.resolve(address), null);
    await reg.enable(workspace);
    expect(api.writes.last['installation'], first['installation']);
  });
  testWidgets(
    'assenza della configurazione, token cambiato e provider irraggiungibile conservano la possibilità di revocare',
    (t) async {
      Future<void> render() async {
        await t.pumpWidget(
          MaterialApp(
            home: NativePushSettings(
              key: UniqueKey(),
              api: api,
              workspaceId: workspace,
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      api.configured = false;
      await render();
      expect(find.textContaining('disattivate sul server'), findsOneWidget);
      expect(find.text('Apri impostazioni del dispositivo'), findsNothing);
      expect(native, isEmpty);
      expect(find.text('Attiva per questo spazio'), findsNothing);
      expect(native, isNot(contains('request')));
      api.configured = true;
      osConfigured = false;
      await render();
      expect(find.textContaining('Questa versione'), findsOneWidget);
      expect(native, isNot(contains('request')));
      osConfigured = true;
      await render();
      await t.tap(find.text('Attiva per questo spazio'));
      await t.pumpAndSettle();
      expect(find.text('Avvisi attivi per questo spazio.'), findsOneWidget);
      token = 'b' * 64;
      await render();
      expect(find.text('Riattiva gli avvisi'), findsOneWidget);
      expect(api.writes.length, 1);
      failReading = true;
      await render();
      expect(find.text('Riprova verifica'), findsOneWidget);
      await t.tap(find.text('Disattiva per questo spazio'));
      await t.pumpAndSettle();
      expect(api.writes.last, {
        'operation': 'disable',
        'deviceId': deviceId,
        'workspaceId': workspace,
        'provider': 'fcm',
      });
      expect(api.optedIn, isFalse);
    },
  );
  testWidgets(
    'il profilo attiva solo i promemoria personali e la ricerca solo il thread scelto',
    (t) async {
      await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: api)));
      await t.pumpAndSettle();
      final settings = find.text('Notifiche personali');
      await t.ensureVisible(settings);
      await t.tap(settings);
      await t.pumpAndSettle();
      expect(api.paths, contains('/api/v1/personal-space'));
      expect(api.paths.last, contains('workspace=$workspace'));
      allowed = false;
      await t.tap(find.text('Attiva su questo telefono'));
      await t.pumpAndSettle();
      expect(find.textContaining('consenti le notifiche'), findsOneWidget);
      expect(api.writes, isEmpty);
      allowed = true;
      await t.tap(find.text('Attiva su questo telefono'));
      await t.pumpAndSettle();
      expect(api.writes.single['workspaceId'], workspace);
      await t.tap(find.text('Disattiva su questo telefono'));
      await t.pumpAndSettle();
      expect(api.writes.last['operation'], 'disable');
      await t.pageBack();
      await t.pumpAndSettle();
      api.paths.clear();
      await t.pumpWidget(
        MaterialApp(
          home: NativePushSettings.personal(api: api, thread: delivery),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Avvisi per questa conversazione'), findsOneWidget);
      expect(api.paths.single, contains('workspace=$delivery'));
      await t.tap(find.text('Attiva su questo telefono'));
      await t.pumpAndSettle();
      expect(api.writes.last['workspaceId'], delivery);
    },
  );

  testWidgets(
    'il tocco risolve il messaggio, riprova dopo un errore temporaneo, scarta una revoca e ignora avvisi di un altro account',
    (t) async {
      final reg = PushRegistration.forApi(api);
      await reg.enable(workspace);
      final opened = <PushDestination>[];
      Future<void> visit() async {
        pending = {
          'body': {'id': delivery, 'deviceId': deviceId},
        };
        await t.pumpWidget(
          MaterialApp(
            home: NativePushNavigation(
              key: UniqueKey(),
              api: api,
              onOpen: opened.add,
              child: const SizedBox(),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      api.reject = 503;
      await visit();
      expect(opened, isEmpty);
      expect(pending, isNotNull);
      api.reject = null;
      await visit();
      expect(opened, [
        (
          workspaceId: workspace,
          messageId: message,
          reminder: null,
          workId: null,
        ),
      ]);
      expect(pending, null);
      api.reject = 404;
      await visit();
      expect(opened.length, 1);
      expect(pending, null);
      api.actorId = 'other';
      api.reject = null;
      final requests = api.paths.length;
      await visit();
      expect(api.paths.length, requests);
      expect(opened.length, 1);
      expect(pending, null);
    },
  );

  testWidgets(
    'apre promemoria e ricerche risolti dal server, ignora payload ambigui e doppi tocchi',
    (t) async {
      await PushRegistration.forApi(api).enable(workspace);
      final opened = <PushDestination>[];
      Future<void> tap(Map<String, dynamic> target, String id) async {
        api.target = target;
        pending = {
          'id': id,
          'deviceId': deviceId,
          'workspaceId': 'inatteso',
          'messageId': 'inatteso',
        };
        if (find.byType(NativePushNavigation).evaluate().isEmpty) {
          await t.pumpWidget(
            MaterialApp(
              home: NativePushNavigation(
                api: api,
                onOpen: opened.add,
                child: const SizedBox(),
              ),
            ),
          );
        } else {
          await messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('notice'),
            ),
            (_) {},
          );
        }
        await t.pumpAndSettle();
        expect(pending, isNull);
      }

      final reminder = {
        'id': message,
        'version': 1,
        'at': '2026-12-10T09:30:00Z',
      };
      final response = {'workspaceId': workspace, 'reminder': reminder};
      await tap(response, delivery);
      expect(opened.single.reminder, (
        workspaceId: workspace,
        id: message,
        version: 1,
        at: DateTime.utc(2026, 12, 10, 9, 30),
      ));
      await tap(response, delivery);
      expect(opened, hasLength(1));
      await tap({'workspaceId': workspace, 'workId': delivery}, message);
      expect(opened.last.workId, delivery);
      await tap({...response, 'workId': delivery}, workspace);
      await tap({...response, 'messageId': message}, workspace);
      await tap({
        'workspaceId': workspace,
        'workId': delivery,
        'messageId': message,
      }, workspace);
      expect(opened, hasLength(2));
    },
  );
}
