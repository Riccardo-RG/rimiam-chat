import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/api.dart';
import '../lib/chat_journal.dart';
import '../lib/conversations_home.dart';
import '../lib/personal_navigation.dart';
import '../lib/studio_theme.dart';
import '../lib/ui_language.dart';

Map<String, dynamic> entry(String id, String name, int day, int unread) => {
  'id': id,
  'name': name,
  'lastActivityAt': '2026-11-${day}T10:00:00Z',
  'preview': 'Ultimo messaggio',
  'unreadCount': unread,
};

class _Vault implements DraftVault {
  final entries = <String, String>{};
  int reads = 0;
  @override
  Future<String?> read(String key) async {
    reads++;
    return entries[key];
  }

  @override
  Future<void> replace(String key, String? value) async {
    if (value == null) {
      entries.remove(key);
    } else {
      entries[key] = value;
    }
  }
}

class _Directory extends RimiamApi {
  _Directory() : super(Uri.parse('http://localhost'));
  bool hideSpaces = false;
  bool invited = false;
  bool removed = false;
  int accepted = 0;
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path == '/api/v1/workspaces/personal-archive/diary') {
      return {
        'entries': [],
        'next': null,
        'canWrite': true,
        'linked': false,
        'version': 0,
      };
    }
    if (path == '/api/v1/invitations')
      return {
        'invitations': [
          if (invited)
            {
              'id': 'invite',
              'workspaceName': 'Spazio di prova',
              'inviterName': 'Giulia',
              'expiresAt': '2027-01-01T12:00:00Z',
            },
        ],
      };
    if (path != '/api/v1/workspaces') throw StateError(path);
    if (hideSpaces) throw const ApiError(403, 'ACCESS_DENIED');
    return {
      'workspaces': [
        {
          ...entry('space', 'Lancio RIMIAM', 24, 2),
          if (removed) ...{'preview': null, 'previewDeleted': true},
          'mentionCount': 1,
          'firstMentionId': 'msg-42',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (path == '/api/v1/personal-space') {
      expect(body, {'expectedActorId': actorId});
      return {'id': 'personal-archive'};
    }
    expect(path, '/api/v1/invitations/invite/accept');
    expect(body, {'fullHistoryAccepted': true});
    invited = false;
    accepted++;
    return {'workspaceId': 'admitted'};
  }

  @override
  Future<List<dynamic>> getList(String path) async {
    if (path != '/api/v1/direct-chats') throw StateError(path);
    return [
      {
        ...entry('contact', 'Nicolò Rossi', 25, 1),
        if (removed) ...{'preview': null, 'previewDeleted': true},
      },
    ];
  }
}

class _LongHistory extends _Directory {
  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path != '/api/v1/workspaces') return super.get(path);
    return {
      'workspaces': [
        for (final year in [2026, 2024, 2015])
          {
            ...entry('space-$year', 'Revisione $year', 24, 0),
            'lastActivityAt': '${year}-06-01T10:00:00Z',
          },
      ],
    };
  }

  @override
  Future<List<dynamic>> getList(String path) async => [];
}

void main() {
  testWidgets(
    'landscape Home keeps two complete conversations above the navigation bar and searches with keyboard',
    (t) async {
      final api = _Directory()..actorId = 'member';
      addTearDown(api.close);
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(874, 402);
      const safe = FakeViewPadding(left: 62, right: 62, bottom: 34);
      t.view.padding = safe;
      t.view.viewPadding = safe;
      final vault = _Vault();
      String? target;
      await t.pumpWidget(
        MaterialApp(
          theme: studioTheme(Brightness.light),
          home: PersonalNavigation(
            api: api,
            vault: vault,
            initial: PersonalSection.home,
            buildSection: (_) => const SizedBox(),
            openSpace: (_, _) async {},
            sessionIsCurrent: () => true,
            child: ConversationsHome(
              api: api,
              vault: vault,
              open: (_, id) async {
                target = id;
              },
              createSpace: () async {},
              enterSpace: (_, _) async {},
              agenda: const SizedBox(),
              contacts: () async {},
              personal: () async {},
              logout: () async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final bottom = t.getTopLeft(find.byType(NavigationBar)).dy;
      for (final finder in [
        find.byKey(const ValueKey((true, 'contact'))),
        find.byKey(const ValueKey((false, 'space'))),
      ]) {
        final rect = t.getRect(finder);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(bottom));
        expect(finder.hitTestable(), findsOneWidget);
      }
      await t.tap(find.text('@ 1'));
      await t.pumpAndSettle();
      expect(target, 'msg-42');
      await t.tap(find.byTooltip('Cerca persone e spazi'));
      await t.pumpAndSettle();
      t.view.padding = const FakeViewPadding(left: 62, right: 62);
      t.view.viewInsets = const FakeViewPadding(bottom: 218);
      await t.enterText(find.byType(TextField), 'rossi');
      await t.pumpAndSettle();
      expect(find.text('Nicolò Rossi'), findsOneWidget);
      expect(find.text('Lancio RIMIAM'), findsNothing);
      expect(t.getRect(find.byType(TextField)).bottom, lessThanOrEqualTo(184));
      await t.tap(find.byTooltip('Chiudi la ricerca'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'local drafts are private to the account, ordered by activity, and never searched or previewed',
    (t) async {
      final api = _Directory()..actorId = 'owner';
      addTearDown(api.close);
      final vault = _Vault();
      ChatJournal journal(String actor, bool direct) => ChatJournal(
        actor: actor,
        origin: api.origin,
        workspace: direct ? 'contact' : 'space',
        direct: direct,
        vault: vault,
      );
      final group = journal('owner', false);
      final other = journal('guest', true);
      final direct = journal('owner', true);
      for (final draft in [group, other, direct]) {
        await draft.open();
        draft.edit(draft == direct ? '  ' : 'Promemoria privato');
        await draft.saveAgain();
      }
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ConversationsHome(
            api: api,
            vault: vault,
            open: (_, _) async {
              group.edit('');
              await group.saveAgain();
              direct.edit('Nuova bozza riservata');
              await direct.saveAgain();
            },
            contacts: () async {},
            personal: () async {},
            logout: () async {},
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final badge = find.text('Bozza');
      final person = find.text('Nicolò Rossi');
      final space = find.text('Lancio RIMIAM');
      expect(badge, findsOneWidget);
      expect(find.text('Promemoria privato'), findsNothing);
      expect(t.getTopLeft(person).dy, lessThan(t.getTopLeft(space).dy));
      expect(t.getTopLeft(badge).dy, greaterThan(t.getTopLeft(space).dy));
      final reads = vault.reads;
      await t.pump(const Duration(seconds: 21));
      await t.pumpAndSettle();
      expect(
        vault.reads,
        reads,
        reason: 'Background refresh must not reread the vault.',
      );
      await t.tap(find.byTooltip('Cerca persone e spazi'));
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      await t.enterText(field, 'privato');
      await t.pumpAndSettle();
      expect(find.text('Nessuna conversazione trovata.'), findsOneWidget);
      await t.enterText(field, '  NiCoLo  ');
      await t.pumpAndSettle();
      expect(person, findsOneWidget);
      expect(space, findsNothing);
      expect(badge, findsNothing);
      await t.tap(find.textContaining('Menzioni'));
      await t.pumpAndSettle();
      expect(person, findsNothing);
      await t.tap(find.byTooltip('Chiudi la ricerca'));
      await t.pumpAndSettle();
      expect(person, findsNothing);
      expect(find.text('@ 1'), findsOneWidget);
      await t.tap(find.text('Tutte'));
      await t.pumpAndSettle();
      await t.tap(space);
      await t.pumpAndSettle();
      expect(badge, findsOneWidget);
      expect(t.getTopLeft(badge).dy, lessThan(t.getTopLeft(space).dy));
      expect(find.text('Nuova bozza riservata'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'equal weekday and month in different years preserve their chronological groups',
    (t) async {
      final api = _LongHistory();
      addTearDown(api.close);
      await t.pumpWidget(
        MaterialApp(
          home: ConversationsHome(
            api: api,
            open: (_, _) async {},
            contacts: () async {},
            personal: () async {},
            logout: () async {},
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Revisione 2024')).dy,
        lessThan(t.getTopLeft(find.text('Revisione 2015')).dy),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a deleted last message shows a localized preview in both chat types',
    (tester) async {
      await tester.runAsync(() => UiMessages.delegate.load(const Locale('en')));
      final api = _Directory()..removed = true;
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [UiMessages.delegate],
          home: ConversationsHome(
            api: api,
            open: (_, _) async {},
            contacts: () async {},
            personal: () async {},
            logout: () async {},
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Message deleted'), findsNWidgets(2));
      expect(find.bySemanticsLabel(RegExp('Unread, 1')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Unread, 2')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'an invitation opens the correct space only after the history disclosure',
    (tester) async {
      final api = _Directory()
        ..actorId = 'member'
        ..invited = true;
      addTearDown(api.close);
      String? target;
      await tester.pumpWidget(
        MaterialApp(
          home: ConversationsHome(
            api: api,
            open: (_, _) async {},
            contacts: () async {},
            personal: () async {},
            logout: () async {},
            createSpace: () async {},
            enterSpace: (id, name) async => target = id,
            agenda: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ti invita Giulia'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Accetta ed entra'),
            )
            .onPressed,
        isNull,
      );
      expect(target, isNull);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accetta ed entra'));
      await tester.pumpAndSettle();
      expect(target, 'admitted');
      expect(api.accepted, 1);
      expect(find.text('Ti invita Giulia'), findsNothing);
    },
  );
  testWidgets(
    'conversation actions remain reachable with 200 percent text at 320 px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Directory()..actorId = 'member';
      addTearDown(api.close);
      final vault = _Vault();
      final draft = ChatJournal(
        actor: api.actorId,
        origin: api.origin,
        workspace: 'contact',
        direct: true,
        vault: vault,
      );
      await draft.open();
      draft.edit('Non ancora inviato');
      await draft.saveAgain();
      var personalOpened = false;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: ConversationsHome(
            api: api,
            vault: vault,
            open: (_, _) async {},
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
            contacts: () async {},
            logout: () async {},
            personal: () async {
              personalOpened = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Cerca persone e spazi'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rossi');
      await tester.pumpAndSettle();
      expect(find.text('Bozza'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Chiudi la ricerca'));
      await tester.pumpAndSettle();
      final personal = find.text('Tu ed Emme');
      await tester.scrollUntilVisible(
        personal.hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(personal);
      await tester.pumpAndSettle();
      expect(personalOpened, isTrue);
      final diary = find.text('Diario personale');
      await tester.scrollUntilVisible(
        diary.hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(diary);
      await tester.pumpAndSettle();
      expect(find.text('Note visibili solo a te.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'group spaces and contacts share the activity order; return refreshes access',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Directory();
      addTearDown(api.close);
      Conversation? opened;
      String? target;
      final visits = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ConversationsHome(
            api: api,
            open: (row, messageId) async {
              opened = row;
              target = messageId;
            },
            createSpace: () async {},
            enterSpace: (_, _) async {},
            agenda: const SizedBox(),
            contacts: () async {
              visits.add('contacts');
            },
            personal: () async {
              visits.add('personal');
            },
            logout: () async {
              visits.add('logout');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final direct = find.text('Nicolò Rossi'),
          space = find.text('Lancio RIMIAM');
      expect(
        tester.getTopLeft(direct).dy,
        lessThan(tester.getTopLeft(space).dy),
      );
      expect(find.text('NR'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Da leggere, 1')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Da leggere, 2')), findsOneWidget);
      expect(find.textContaining('@ 1'), findsOneWidget);
      await tester.tap(find.textContaining('Menzioni'));
      await tester.pumpAndSettle();
      expect(direct, findsNothing);
      expect(space, findsOneWidget);
      await tester.tap(find.text('Tutte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@ 1'));
      await tester.pumpAndSettle();
      expect(opened?.id, 'space');
      expect(target, 'msg-42');
      await tester.tap(direct);
      await tester.pumpAndSettle();
      expect(opened?.id, 'contact');
      expect(opened?.direct, isTrue);
      api.hideSpaces = true;
      await tester.tap(find.text('Nuovo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scrivi a un contatto'));
      await tester.pumpAndSettle();
      expect(space, findsNothing);
      expect(direct, findsOneWidget);
      expect(
        find.text('Spazi temporaneamente non disponibili.'),
        findsOneWidget,
      );
      // The error row may push the lazy personal shortcut outside the
      // viewport cache on small screens.
      await tester.scrollUntilVisible(
        find.text('Tu ed Emme').hitTestable(),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tu ed Emme'));
      await tester.pumpAndSettle();
      expect(visits, ['contacts', 'personal']);
    },
  );
}
