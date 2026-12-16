import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';

import 'dart:typed_data';

import '../lib/api.dart';
import '../lib/studio_theme.dart';
import '../lib/chat_journal.dart';
import '../lib/profile_photo_codec.dart';
import '../lib/workspace_people.dart';

class Vault implements DraftVault {
  final data = <String, String>{};
  @override
  Future<String?> read(String k) async => data[k];
  @override
  Future<void> replace(String k, String? value) async {
    if (value == null) {
      data.remove(k);
    } else {
      data[k] = value;
    }
  }
}

class Fixture extends RimiamApi {
  Fixture({this.steward = true, this.creator = false})
    : super(Uri.parse('http://127.0.0.1')) {
    actorId = 'a';
  }
  final bool steward, creator;
  bool denied = false, protected = false;
  int version = 3;
  String? phone;
  final commands = <Map<String, dynamic>>[];
  final requests = <String>[];
  final invitations = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> get members => [
    {'user_id': 'a', 'name': 'Ada Rossi', 'active': true, 'contributes': true},
    {'user_id': 'b', 'name': 'Matteo Blu', 'active': true, 'contributes': true},
  ];
  @override
  Future<Map<String, dynamic>> get(String path) async {
    requests.add(path);
    if (denied) throw const ApiError(403, 'WORKSPACE_ACCESS_DENIED');
    final u = Uri.parse(path);
    if (u.path.endsWith('/workspace'))
      return {
        'workspace': {'id': 'w', 'name': 'Lancio', 'can_delete': creator},
        'members': members,
        'invitations': invitations,
      };
    if (u.path.endsWith('/access'))
      return {
        'accessRevision': 11,
        'next': null,
        'proposals': [],
        'relationships': [
          if (steward)
            {
              'id': 'r',
              'holderId': 'a',
              'holderName': 'Ada Rossi',
              'kind': 'stewardship',
              'active': true,
              'available': true,
              'invitations': true,
              'removeMembers': true,
              'changeAccess': true,
              'protected': false,
            },
          if (protected)
            {
              'id': 'r2',
              'holderId': 'b',
              'holderName': 'Matteo Blu',
              'kind': 'stewardship',
              'active': true,
              'available': true,
              'invitations': true,
              'removeMembers': true,
              'changeAccess': true,
              'protected': true,
            },
        ],
        'members': [
          for (final m in members)
            {'id': m['user_id'], 'name': m['name'], 'active': true},
        ],
      };
    if (u.path.endsWith('/identity-photos'))
      return {
        'actor': 'a',
        'own': {'version': 0, 'present': false},
        'rooms': {},
        'members': {},
      };
    if (u.path.endsWith('/profiles/b') || u.path.endsWith('/profile')) {
      final mine = u.path.endsWith('/profile');
      return {
        'id': mine ? 'a' : 'b',
        'name': mine ? 'Ada Rossi' : 'Matteo Blu',
        'email': mine ? 'ada@example.test' : 'matteo@example.test',
        'phone': phone,
        'version': version,
      };
    }
    throw StateError(path);
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (path.endsWith('/profile')) {
      if (body['expectedActorId'] != actorId) {
        throw const ApiError(403, 'AUTH_CONTEXT_CHANGED');
      }
      if (body['expectedVersion'] != version) {
        throw const ApiError(409, 'PROFILE_VERSION_CHANGED');
      }
      phone = body['phone'];
      version++;
      return get(path);
    }
    if (path.endsWith('/commands')) {
      final command = body['command'] as Map<String, dynamic>;
      commands.add(command);
      var result = <String, dynamic>{};
      if (command['type'] == 'invitation.create') {
        invitations.add({
          'id': 'i',
          'recipient_email': command['email'],
          'expires_at': '2100-01-01T00:00:00Z',
          'accepted_at': null,
          'revoked_at': null,
        });
        result = {
          'invitationId': 'i',
          'invitationUrl': 'https://test.invalid/?invite=synthetic',
        };
      }
      if (command['type'] == 'invitation.revoke')
        invitations.single['revoked_at'] = '2026-10-01';
      return {
        'status': 'committed',
        'commandId': body['commandId'],
        'result': result,
      };
    }
    throw StateError(path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('trasforma foto ruotata in JPEG entro 512 px senza orientamento EXIF, gestisce trasparenza e limita dimensioni', () async {
    final img = image.Image(width: 800, height: 400, numChannels: 3)
      ..exif.imageIfd.orientation = 6;
    final result = await profilePhotoJpeg(image.encodeJpg(img));
    final decoded = image.decodeJpg(result)!;
    expect([decoded.width, decoded.height], [256, 512]);
    expect(decoded.exif.imageIfd.hasOrientation, isFalse);
    expect(result.length, lessThanOrEqualTo(360000));
    final transparent = image.Image(width: 4, height: 4, numChannels: 4);
    final white = image
        .decodeJpg(await profilePhotoJpeg(image.encodePng(transparent)))!
        .getPixel(0, 0);
    expect(white.r, greaterThan(248));
    expect(white.b, greaterThan(248));
    await expectLater(
      profilePhotoJpeg(Uint8List(8 * 1024 * 1024 + 1)),
      throwsFormatException,
    );
  });
  testWidgets(
    'a 320 px il creatore raggiunge le azioni dopo i partecipanti senza modificare gli accessi',
    (t) async {
      final api = Fixture(creator: true);
      addTearDown(api.close);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: studioTheme(Brightness.dark),
          home: WorkspacePeoplePage(api: api, workspace: 'w', vault: Vault()),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.byTooltip('Invita una persona').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Matteo Blu').hitTestable(), findsOneWidget);
      final remove = find.text('Elimina spazio');
      await t.scrollUntilVisible(
        remove,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(remove.hitTestable(), findsOneWidget);
      expect(
        t.getTopLeft(remove).dy,
        greaterThan(t.getTopLeft(find.text('Lascia lo spazio')).dy),
      );
      await t.tap(remove);
      await t.pumpAndSettle();
      expect(find.text('Elimina per tutti'), findsOneWidget);
      await t.tap(find.text('Annulla'));
      await t.pumpAndSettle();
      expect(api.commands, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  for (final creator in [true, false]) {
    testWidgets(
      'member actions are visible and deletion follows creator permission $creator',
      (t) async {
        final api = Fixture(creator: creator);
        addTearDown(api.close);
        await t.pumpWidget(
          MaterialApp(
            home: WorkspacePeoplePage(api: api, workspace: 'w', vault: Vault()),
          ),
        );
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          find.text('Lascia lo spazio'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Elimina spazio'),
          creator ? findsOneWidget : findsNothing,
        );
        if (creator) {
          final delete = find.text('Elimina spazio');
          await t.ensureVisible(delete);
          await t.tap(delete);
          await t.pumpAndSettle();
          expect(find.textContaining('«Lancio» per tutti?'), findsOneWidget);
          await t.tap(find.text('Annulla'));
          await t.pumpAndSettle();
          expect(api.commands, isEmpty);
          await t.tap(delete);
          await t.pumpAndSettle();
          await t.tap(find.text('Elimina per tutti'));
          await t.pumpAndSettle();
          expect(api.commands, [
            {'type': 'workspace.delete', 'confirmed': true},
          ]);
        }
      },
    );
  }
  testWidgets(
    'il comando invito apre il modulo una sola volta con la delega attiva',
    (t) async {
      final a = Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: WorkspacePeoplePage(
            api: a,
            workspace: 'w',
            vault: Vault(),
            inviteOnOpen: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Indirizzo email'), findsOneWidget);
      expect(a.commands, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Aggiorna partecipanti'));
      await t.pumpAndSettle();
      expect(find.text('Indirizzo email'), findsNothing);
    },
  );
  testWidgets(
    'il comando invito senza autorizzazione apre la lista partecipanti',
    (t) async {
      final a = Fixture(steward: false);
      await t.pumpWidget(
        MaterialApp(
          home: WorkspacePeoplePage(
            api: a,
            workspace: 'w',
            vault: Vault(),
            inviteOnOpen: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Indirizzo email'), findsNothing);
      expect(
        find.text('Gli inviti sono gestiti da chi ha la delega nello spazio.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'un partecipante vede iniziali e scheda. Senza accesso la scheda scompare',
    (t) async {
      final a = Fixture(steward: false);
      await t.pumpWidget(
        MaterialApp(
          home: WorkspacePeoplePage(api: a, workspace: 'w', vault: Vault()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Invita una persona'), findsNothing);
      expect(find.byTooltip('Opzioni per Matteo Blu'), findsNothing);
      expect(find.text('MB'), findsOneWidget);
      await t.tap(find.text('Matteo Blu'));
      await t.pumpAndSettle();
      expect(find.text('matteo@example.test'), findsOneWidget);
      expect(find.text('Salva numero'), findsNothing);
      a.denied = true;
      await t.tap(find.byTooltip('Aggiorna profilo'));
      await t.pumpAndSettle();
      expect(find.text('matteo@example.test'), findsNothing);
      expect(find.text('Il profilo non è più disponibile.'), findsOneWidget);
    },
  );
  testWidgets(
    'invito con cronologia esplicita, revoca con conferma, link nascosto dopo revoca',
    (t) async {
      final a = Fixture();
      await t.pumpWidget(
        MaterialApp(
          home: WorkspacePeoplePage(api: a, workspace: 'w', vault: Vault()),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Invita una persona'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '  Giulia@example.test  ');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Invia invito'),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.byType(SwitchListTile));
      await t.tap(find.byType(CheckboxListTile));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Crea invito'));
      await t.pumpAndSettle();
      expect(a.commands.single, {
        'type': 'invitation.create',
        'email': 'giulia@example.test',
        'sendEmail': false,
        'fullHistoryDisclosed': true,
      });
      expect(find.text('Copia il link dell’invito'), findsOneWidget);
      final opts = find.byTooltip('Opzioni invito');
      if (opts.evaluate().isEmpty) {
        await t.tap(find.text('Inviti · 1'));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(opts);
      await t.tap(opts);
      await t.pumpAndSettle();
      await t.tap(find.text('Revoca invito'));
      await t.pumpAndSettle();
      expect(a.commands.length, 1);
      await t.tap(find.widgetWithText(FilledButton, 'Revoca invito'));
      await t.pumpAndSettle();
      expect(a.commands.last, {
        'type': 'invitation.revoke',
        'invitationId': 'i',
      });
      expect(find.text('Copia il link dell’invito'), findsNothing);
    },
  );
  testWidgets('rimozione con revisione e conferma, titolare protetto escluso', (
    t,
  ) async {
    final a = Fixture();
    await t.pumpWidget(
      MaterialApp(
        home: WorkspacePeoplePage(api: a, workspace: 'w', vault: Vault()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Opzioni per Matteo Blu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rimuovi accesso'));
    await t.pumpAndSettle();
    expect(a.commands, isEmpty);
    await t.tap(find.widgetWithText(FilledButton, 'Rimuovi accesso'));
    await t.pumpAndSettle();
    expect(a.commands.single, {
      'type': 'member.remove',
      'personId': 'b',
      'expectedAccessRevision': 11,
      'confirmed': true,
    });
    a.protected = true;
    await t.tap(find.byTooltip('Aggiorna partecipanti'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Opzioni per Matteo Blu'), findsNothing);
  });
  testWidgets('il telefono facoltativo è versionato e correggibile', (t) async {
    final a = Fixture();
    await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: a)));
    await t.pumpAndSettle();
    final field = find.byType(TextField);
    await t.enterText(field, '123');
    await t.pump();
    await t.ensureVisible(find.text('Salva numero'));
    await t.tap(find.text('Salva numero'));
    await t.pumpAndSettle();
    expect(a.version, 3);
    expect(
      find.text('Inserisci da 6 a 15 cifre, prefisso compreso.'),
      findsOneWidget,
    );
    await t.enterText(field, '+39 020 123456');
    await t.pump();
    await t.ensureVisible(find.text('Salva numero'));
    await t.tap(find.text('Salva numero'));
    await t.pumpAndSettle();
    expect(a.phone, '+39020123456');
    expect(a.version, 4);
    await t.enterText(field, '');
    await t.pump();
    await t.ensureVisible(find.text('Salva numero'));
    await t.tap(find.text('Salva numero'));
    await t.pumpAndSettle();
    expect(a.phone, isNull);
    expect(a.version, 5);
  });
  testWidgets(
    'rifiuta digitazione e incolla senza salvare un numero alterato',
    (t) async {
      final a = Fixture();
      await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: a)));
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      final save = find.widgetWithText(FilledButton, 'Salva numero');
      expect(find.text('Italia (+39)'), findsOneWidget);
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(field, '06 0000 0000');
      await t.pump();
      for (final invalid in ['06 0000 0000a', '123abc456']) {
        await t.enterText(field, invalid);
        await t.pump();
        expect(t.widget<TextField>(field).controller!.text, '06 0000 0000');
        expect(
          find.textContaining('testo inserito è stato rifiutato'),
          findsOneWidget,
        );
        expect(t.widget<FilledButton>(save).onPressed, isNull);
        expect(a.phone, isNull);
      }
      await t.ensureVisible(find.text('Mantieni il numero visualizzato'));
      await t.tap(find.text('Mantieni il numero visualizzato'));
      await t.pumpAndSettle();
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(a.phone, '+390600000000');
    },
  );

  testWidgets(
    'riconosce 00 digitato cifra per cifra e conserva lo zero nazionale',
    (t) async {
      final api = Fixture();
      await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: api)));
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      final save = find.widgetWithText(FilledButton, 'Salva numero');
      final controller = t.widget<TextField>(field).controller!;
      for (final (input, country, canonical) in [
        ('0033100000000', 'Francia (+33)', '+33100000000'),
        ('00390600000001', 'Italia (+39)', '+390600000001'),
      ]) {
        await t.enterText(field, '');
        for (final digit in input.split('')) {
          await t.enterText(field, controller.text + digit);
          await t.pump();
        }
        expect(find.text(country), findsOneWidget);
        await t.ensureVisible(save);
        await t.tap(save);
        await t.pumpAndSettle();
        expect(api.phone, canonical);
      }
    },
  );

  testWidgets(
    'seleziona il paese, riconosce un numero incollato e riapre il prefisso estero',
    (t) async {
      final a = Fixture()..phone = '06 0000 0000';
      await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: a)));
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      final save = find.widgetWithText(FilledButton, 'Salva numero');
      expect(t.widget<TextField>(field).controller!.text, '06 0000 0000');
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.tap(find.text('Italia (+39)'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).hitTestable(), 'Francia');
      await t.pumpAndSettle();
      await t.tap(find.text('Francia (+33)'));
      await t.pumpAndSettle();
      expect(find.text('Francia (+33)'), findsOneWidget);
      await t.enterText(field, '0033 1 00 00 00 00');
      await t.pump();
      expect(t.widget<TextField>(field).controller!.text, '100000000');
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(a.phone, '+33100000000');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(MaterialApp(home: AccountProfilePage(api: a)));
      await t.pumpAndSettle();
      expect(find.text('Francia (+33)'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, '100000000');
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(field, '+39 06 0000 0001');
      await t.pump();
      expect(find.text('Italia (+39)'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, '0600000001');
      await t.tap(find.text('Italia (+39)'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).hitTestable(), 'Vaticano');
      await t.pumpAndSettle();
      await t.tap(find.text('Città del Vaticano (+39)'));
      await t.pumpAndSettle();
      await t.enterText(field, '+39 06 0000 0002');
      await t.pump();
      expect(find.text('Città del Vaticano (+39)'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, '0600000002');
      await t.enterText(field, '+1 202 555 0100');
      await t.pump();
      expect(find.text('Altro prefisso internazionale'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, '+1 202 555 0100');
      await t.enterText(field, '+800 1234 5678');
      await t.pump();
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(a.phone, '+80012345678');
      await t.ensureVisible(find.text('Altro prefisso internazionale'));
      await t.tap(find.text('Altro prefisso internazionale'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).hitTestable(), 'Francia');
      await t.pumpAndSettle();
      await t.tap(find.text('Francia (+33)'));
      await t.pumpAndSettle();
      expect(
        find.text('Inserisci il numero nazionale per il paese scelto.'),
        findsOneWidget,
      );
      expect(t.widget<TextField>(field).controller!.text, '+80012345678');
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      expect(a.phone, '+80012345678');
    },
  );
}
