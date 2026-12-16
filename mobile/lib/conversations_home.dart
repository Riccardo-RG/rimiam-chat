import 'ui_language.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'account_guide.dart';
import 'chat_journal.dart';
import 'journey.dart';
import 'message_search.dart' show foldChatSearch;
import 'incoming_invitations.dart';
import 'file_library.dart';
import 'assistant_settings.dart';
import 'participant_profile.dart';
import 'protected_thumbnail.dart';
import 'personal_chat.dart';
import 'personal_navigation.dart';
import 'diary.dart';
import 'studio_theme.dart';

class Conversation {
  Conversation(Map<String, dynamic> row, {required this.direct})
    : id = row['id'] as String,
      name = row['name'] as String,
      at = DateTime.tryParse(row['lastActivityAt'] as String? ?? '')?.toLocal(),
      photoVersion = row['photoVersion'] as int?,
      preview = row['preview'] as String?,
      previewDeleted = row['previewDeleted'] == true,
      unread = row['unreadCount'] as int,
      mentions = row['mentionCount'] as int? ?? 0,
      requests = row['requestCount'] as int? ?? 0,
      firstMention = row['firstMentionId'] as String?,
      firstRequest = row['firstRequestId'] as String?;
  final String id, name;
  final DateTime? at;
  final int? photoVersion;
  final String? preview, firstMention, firstRequest;
  final int unread, mentions, requests;
  final bool direct, previewDeleted;
}

class ConversationsHome extends StatefulWidget {
  const ConversationsHome({
    super.key,
    required this.api,
    required this.open,
    required this.contacts,
    required this.personal,
    required this.logout,
    required this.createSpace,
    required this.enterSpace,
    required this.agenda,
    this.vault = const DeviceDraftVault(),
  });
  final RimiamApi api;
  final Future<void> Function(Conversation room, String? messageId) open;
  final Future<void> Function() contacts, personal, logout, createSpace;
  final Future<void> Function(String id, String name) enterSpace;
  final Widget agenda;
  final DraftVault vault;
  @override
  State<ConversationsHome> createState() => _ConversationsHomeState();
}

enum _ConversationFilter {
  all('Tutte'),
  unread('Da leggere'),
  mentions('Menzioni');

  const _ConversationFilter(this.label);
  final String label;
}

class _ConversationsHomeState extends State<ConversationsHome>
    with WidgetsBindingObserver, RouteAware {
  late final Timer _timer;
  List<Conversation> _spaces = [], _direct = [];
  List<ReceivedInvite> _invites = [];
  Map<String, dynamic> _spacePhotos = {};
  _ConversationFilter _filter = _ConversationFilter.all;
  String? _query;
  int _draftRevision = 0;
  List<Conversation>? _ordered;

  List<Conversation> get _entries =>
      _ordered ??= [..._spaces, ..._direct]
        ..sort((a, b) {
          if (a.at != b.at) {
            if (a.at == null) return 1;
            if (b.at == null) return -1;
            final date = b.at!.compareTo(a.at!);
            if (date != 0) return date;
          }
          return a.id.compareTo(b.id);
        });

  Future<void> _refreshPhotos() async {
    final actor = widget.api.actorId;
    Map<String, dynamic> photos = {};
    try {
      final result = await widget.api.get('/api/v1/identity-photos');
      if (result['actor'] == actor && result['rooms'] is Map<String, dynamic>) {
        photos = result['rooms'] as Map<String, dynamic>;
      }
    } catch (_) {
      // Photos are optional; the room glyph and contact initials stay available.
    }
    if (mounted && _foreground && widget.api.actorId == actor) {
      setState(() => _spacePhotos = photos);
    }
  }

  ({String thread, String workId})? _readyResearch;
  String? _spaceIssue, _directIssue, _inviteIssue;
  Future<void>? _reading;
  bool _first = true, _foreground = true;
  PageRoute<dynamic>? _homeRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && !identical(route, _homeRoute)) {
      homeRouteObserver.unsubscribe(this);
      _homeRoute = route;
      homeRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    if (_foreground && mounted) unawaited(_refreshDraftsAndHome());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_foreground && ModalRoute.of(context)?.isCurrent == true)
        unawaited(_refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _readyResearch != null)
      setState(() => _readyResearch = null);
    if (_foreground && ModalRoute.of(context)?.isCurrent == true)
      unawaited(_refreshDraftsAndHome());
  }

  @override
  void dispose() {
    homeRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Future<void> _part(bool direct) async {
    final actor = widget.api.actorId;
    try {
      final rows = direct
          ? await widget.api.getList('/api/v1/direct-chats')
          : (await widget.api.get('/api/v1/workspaces'))['workspaces'] as List;
      final entries = [
        for (final row in rows)
          Conversation(row as Map<String, dynamic>, direct: direct),
      ];
      if (!mounted || !_foreground || actor != widget.api.actorId) return;
      setState(() {
        _ordered = null;
        if (direct) {
          _direct = entries;
          _directIssue = null;
        } else {
          _spaces = entries;
          _spaceIssue = null;
        }
      });
    } catch (_) {
      if (!mounted || !_foreground || actor != widget.api.actorId) return;
      setState(() {
        _ordered = null;
        if (direct) {
          _direct = [];
          _directIssue = 'Chat private temporaneamente non disponibili.';
        } else {
          _spaces = [];
          _spaceIssue = 'Spazi temporaneamente non disponibili.';
        }
      });
    }
  }

  Future<void> _refreshInvites() async {
    final actor = widget.api.actorId;
    try {
      final response = await widget.api.get('/api/v1/invitations');
      if (!mounted || widget.api.actorId != actor) return;
      final list = (response['invitations'] as List)
          .map((v) => ReceivedInvite(v as Map<String, dynamic>))
          .toList();
      setState(() {
        _invites = list;
        _inviteIssue = null;
      });
    } on Object {
      if (mounted && widget.api.actorId == actor)
        setState(() {
          _invites = [];
          _inviteIssue = 'Inviti temporaneamente non disponibili.';
        });
    }
  }

  Future<void> _openInvites() async {
    final actor = widget.api.actorId;
    final selected = await Navigator.of(context)
        .push<({String id, String name})>(
          MaterialPageRoute(
            builder: (_) =>
                InvitationInbox(api: widget.api, items: List.of(_invites)),
          ),
        );
    if (!mounted || widget.api.actorId != actor) return;
    if (selected != null) await widget.enterSpace(selected.id, selected.name);
    if (mounted) await _refresh();
  }

  Future<void> _refreshResearch() async {
    final actor = widget.api.actorId;
    try {
      final home = await widget.api.get('/api/v1/personal-space');
      if (!mounted || !_foreground || widget.api.actorId != actor) return;
      final result = home['readyResearch'];
      setState(
        () => _readyResearch = switch (result) {
          {'thread': final String thread, 'workId': final String workId} => (
            thread: thread,
            workId: workId,
          ),
          _ => null,
        },
      );
    } catch (_) {
      if (mounted && widget.api.actorId == actor)
        setState(() => _readyResearch = null);
    }
  }

  Future<void> _refreshDraftsAndHome() {
    setState(() => _draftRevision++);
    return _refresh();
  }

  Future<void> _refresh() => _reading ??=
      Future.wait([
            _part(false),
            _part(true),
            _refreshInvites(),
            _refreshPhotos(),
            _refreshResearch(),
          ])
          .then<void>((_) {
            if (mounted) setState(() => _first = false);
          })
          .whenComplete(() => _reading = null);

  Future<void> _guide() async {
    final owner = widget.api.actorId;
    bool current() => mounted && widget.api.actorId == owner && _foreground;
    if (_first) await _refresh();
    if (!current()) return;
    var selected = _spaces.firstOrNull?.id;
    var index = 0;
    while (current()) {
      final rooms = List.of(_spaces);
      if (!rooms.any((item) => item.id == selected))
        selected = rooms.firstOrNull?.id;
      final stops = selected == null
          ? personalGuideStops
          : workspaceGuideStops(fromHome: true);
      final progress = (stops: stops, index: index);
      if (index == 0) {
        final next = await showGuidePrompt(
          context,
          progress,
          roomPicker: rooms.isEmpty
              ? null
              : DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: uiText(context, 'Spazio da esplorare'),
                  ),
                  items: [
                    for (final item in rooms)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(item.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) => selected = value,
                ),
        );
        if (!current() || next != GuideMove.next) return;
        if (selected != null) {
          final room = _spaces.where((item) => item.id == selected).firstOrNull;
          if (room == null) continue;
          final result = await Navigator.of(context).push<GuideMove>(
            MaterialPageRoute(
              builder: (_) => WorkspaceJourney(
                api: widget.api,
                workspaceId: room.id,
                workspaceName: room.name,
                continueGuide: true,
              ),
            ),
          );
          if (result == GuideMove.previous) continue;
          break;
        }
        index++;
        continue;
      }

      final (section, page) = switch (personalGuideStops[index]) {
        GuideStop.personalChat => (
          PersonalSection.emme,
          PersonalChatPage(api: widget.api),
        ),
        GuideStop.documents => (
          PersonalSection.documents,
          FileLibrary(api: widget.api),
        ),
        GuideStop.personalModel => (
          PersonalSection.settings,
          AssistantSettingsScreen(api: widget.api),
        ),
        _ => throw StateError('Unknown personal tour destination'),
      };
      final destination = PersonalNavigation.page(
        context,
        section,
        GuidedPage(
          progress: (stops: personalGuideStops, index: index),
          child: page,
        ),
      );
      final result = await Navigator.of(context)
          .push<Object?>(MaterialPageRoute(builder: (_) => destination));
      if (result is! GuideMove) break;
      index += result == GuideMove.next ? 1 : -1;
    }
    if (current()) await _refresh();
  }

  Future<void> _visit(Future<void> Function() action) async {
    await action();
    if (mounted) await _refreshDraftsAndHome();
  }

  Future<void> _newConversation() async {
    final actor = widget.api.actorId;
    final create = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const ImageIcon(spaceIcon),
              title: Text(uiText(context, 'Nuovo spazio')),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(uiText(context, 'Scrivi a un contatto')),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (mounted && actor == widget.api.actorId && create != null) {
      await _visit(create ? widget.createSpace : widget.contacts);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _entries;
    final query = foldChatSearch(_query?.trim() ?? '');
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final grouped = <DateTime?, List<Conversation>>{};
    var unread = 0, mentions = 0;
    for (final room in entries) {
      if (query.isNotEmpty && !foldChatSearch(room.name).contains(query))
        continue;
      if (room.unread > 0) unread++;
      if (room.mentions > 0) mentions++;
      if (_filter == _ConversationFilter.unread && room.unread == 0) continue;
      if (_filter == _ConversationFilter.mentions && room.mentions == 0)
        continue;
      final at = room.at;
      final day = at == null ? null : DateUtils.dateOnly(at);
      grouped.putIfAbsent(day, () => []).add(room);
    }
    String dayLabel(DateTime? date) {
      if (date == null) return uiText(context, 'In precedenza');
      if (DateUtils.isSameDay(date, now)) return uiText(context, 'Oggi');
      if (DateUtils.isSameDay(date, yesterday)) return uiText(context, 'Ieri');
      final dates = MaterialLocalizations.of(context);
      return date.year == now.year
          ? dates.formatMediumDate(date)
          : dates.formatShortDate(date);
    }

    final issue = [
      _spaceIssue,
      _directIssue,
      _inviteIssue,
    ].nonNulls.map((s) => uiText(context, s)).join(' ');
    return Scaffold(
      appBar: AppBar(
        title: PersonalNavTitle('rimiam', brand: true),
        actions: [
          IconButton(
            tooltip: uiText(context, 'Il mio profilo'),
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => _visit(() async {
              final owner = widget.api.actorId;
              final action = await Navigator.push<ProfileAction>(
                context,
                MaterialPageRoute(
                  builder: (_) => AccountProfilePage(api: widget.api),
                ),
              );
              if (mounted &&
                  owner == widget.api.actorId &&
                  action == ProfileAction.guide)
                await _guide();
            }),
          ),
          IconButton(
            tooltip: uiText(context, 'Esci dall’account'),
            onPressed: widget.logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: _refreshDraftsAndHome,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  if (!_first && _invites.isEmpty)
                    GuideInvitation(
                      key: ValueKey(widget.api.actorId),
                      api: widget.api,
                      start: _guide,
                    ),
                  if (_query != null)
                    TextField(
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: studioSearchField(
                        context,
                        uiText(context, 'Cerca persone e spazi'),
                        suffixIcon: IconButton(
                          tooltip: uiText(context, 'Chiudi la ricerca'),
                          onPressed: () => setState(() => _query = null),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              uiText(context, 'I tuoi spazi'),
                              style:
                                  (MediaQuery.sizeOf(context).width < 360
                                          ? theme.textTheme.titleLarge
                                          : theme.textTheme.headlineSmall)
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -.7,
                                      ),
                            ),
                          ),
                        ),
                        if (entries.isNotEmpty)
                          IconButton(
                            tooltip: uiText(context, 'Cerca persone e spazi'),
                            icon: const Icon(Icons.search),
                            onPressed: () => setState(() => _query = ''),
                          ),
                        FilledButton.icon(
                          onPressed: _newConversation,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(uiText(context, 'Nuovo')),
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  if (_first)
                    StudioLoading(
                      label: uiText(context, 'Caricamento dei tuoi spazi…'),
                    ),
                  if (_invites.isNotEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.mail_outline),
                      title: Text(
                        _invites.length == 1
                            ? _invites.first.space
                            : uiText(context, '{0} inviti agli spazi', [
                                _invites.length,
                              ]),
                      ),
                      subtitle: Text(
                        _invites.length == 1
                            ? uiText(context, 'Ti invita {0}', [
                                _invites.first.from,
                              ])
                            : uiText(context, 'Vedi gli inviti'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openInvites,
                    ),
                  if (issue.isNotEmpty)
                    ListTile(
                      title: Text(issue),
                      trailing: TextButton(
                        onPressed: _refresh,
                        child: Text(uiText(context, 'Riprova')),
                      ),
                    ),
                  if (!_first && entries.isNotEmpty)
                    Semantics(
                      container: true,
                      label: uiText(context, 'Filtra le conversazioni'),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final item in _ConversationFilter.values)
                            ChoiceChip(
                              showCheckmark: false,
                              shape: const StadiumBorder(),
                              side: BorderSide(
                                color: _filter == item
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.outlineVariant,
                              ),
                              selectedColor: theme.colorScheme.onSurface,
                              backgroundColor: theme.colorScheme.surface,
                              labelPadding: EdgeInsets.symmetric(
                                horizontal:
                                    MediaQuery.sizeOf(context).width < 370
                                    ? 2
                                    : 5,
                              ),
                              labelStyle:
                                  (MediaQuery.sizeOf(context).width < 370
                                          ? theme.textTheme.labelMedium
                                          : theme.textTheme.labelLarge)
                                      ?.copyWith(
                                        color: _filter == item
                                            ? theme.colorScheme.surface
                                            : theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                      ),
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                [
                                  uiText(context, item.label),
                                  if (item == _ConversationFilter.unread &&
                                      unread > 0)
                                    unread,
                                  if (item == _ConversationFilter.mentions &&
                                      mentions > 0)
                                    mentions,
                                ].join('  '),
                              ),
                              selected: _filter == item,
                              onSelected: (_) => setState(() => _filter = item),
                            ),
                        ],
                      ),
                    ),
                  if (!_first && grouped.isEmpty && issue.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Semantics(
                        liveRegion: true,
                        child: StudioEmpty(
                          icon: query.isNotEmpty
                              ? Icons.search_off
                              : Icons.forum_outlined,
                          label: uiText(
                            context,
                            query.isNotEmpty
                                ? 'Nessuna conversazione trovata.'
                                : switch (_filter) {
                                    _ConversationFilter.all =>
                                      'Ancora nessuna conversazione.',
                                    _ConversationFilter.unread =>
                                      'Nessun messaggio da leggere.',
                                    _ConversationFilter.mentions =>
                                      'Nessuna menzione da leggere.',
                                  },
                          ),
                        ),
                      ),
                    ),
                  for (final day in grouped.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 0, 3),
                      child: Semantics(
                        header: true,
                        child: Text(
                          dayLabel(day.key),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    for (final room in day.value)
                      _conversationRow(context, room),
                  ],
                  const SizedBox(height: 18),
                  _personalActions(context),
                  if (_readyResearch case final ready?)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.travel_explore),
                      title: Text(uiText(context, 'Ricerca pronta')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _visit(
                        () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PersonalNavigation.page(
                              context,
                              PersonalSection.emme,
                              PersonalChatPage(
                                api: widget.api,
                                research: ready,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  widget.agenda,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _personalActions(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    Widget item(PersonalSection section, Widget? page) {
      final label = uiText(context, section.label);
      return Expanded(
        child: Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _visit(
              page == null
                  ? widget.personal
                  : () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              PersonalNavigation.page(context, section, page),
                        ),
                      );
                    },
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (section == PersonalSection.emme)
                    const ImageIcon(emmeIcon, size: 21)
                  else
                    Icon(
                      section.icon,
                      size: 21,
                      color: colors.onSurfaceVariant,
                    ),
                  const SizedBox(height: 7),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, bounds) {
        final width =
            bounds.maxWidth / (MediaQuery.textScalerOf(context).scale(14) / 14);
        final columns = width >= 650
            ? 4
            : width >= 250
            ? 2
            : 1;
        final links = [
          item(PersonalSection.emme, null),
          item(PersonalSection.documents, FileLibrary(api: widget.api)),
          item(PersonalSection.diary, DiaryPage(api: widget.api)),
          item(
            PersonalSection.settings,
            AssistantSettingsScreen(api: widget.api),
          ),
        ];
        return Column(
          children: [
            for (var start = 0; start < links.length; start += columns) ...[
              if (start > 0) const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: links.sublist(start, start + columns),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _conversationRow(BuildContext context, Conversation room) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final photo = _spacePhotos[room.id];
    final path = room.direct
        ? (room.photoVersion == null
              ? null
              : '/api/v1/direct-chats/${Uri.encodeComponent(room.id)}/photo?v=${room.photoVersion}')
        : (photo is Map && photo['present'] == true && photo['version'] is int
              ? profilePhotoPath(
                  version: photo['version'] as int,
                  workspace: room.id,
                )
              : null);
    final fallback = Center(
      child: room.direct
          ? Text(profileInitials(room.name), style: theme.textTheme.labelLarge)
          : const ImageIcon(spaceIcon, size: 23),
    );
    final preview = room.previewDeleted
        ? uiText(context, 'Messaggio eliminato')
        : (room.preview?.isNotEmpty == true
              ? room.preview!
              : uiText(context, room.direct ? 'Chat privata' : 'Spazio'));
    final summaryColor = colors.onSurfaceVariant;
    final attention = room.unread > 0;
    final name = Text(
      room.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(
        fontWeight: attention ? FontWeight.w700 : FontWeight.w500,
      ),
    );
    final details = <Widget>[
      if (attention)
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.onSurface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Text(
              '${room.unread}',
              semanticsLabel: uiText(context, '{0} non letti', [room.unread]),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.surface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      if (room.mentions > 0 && room.firstMention != null)
        TextButton(
          onPressed: () => _visit(() => widget.open(room, room.firstMention)),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Text(
                '@ ${room.mentions}',
                semanticsLabel: uiText(
                  context,
                  'Vai alla prima menzione non letta',
                ),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colors.primary,
                ),
              ),
            ),
          ),
        ),
      if (room.direct)
        Text(
          uiText(context, 'Privata'),
          style: theme.textTheme.labelSmall?.copyWith(color: summaryColor),
        ),
    ];
    final time = room.at == null
        ? null
        : Text(
            TimeOfDay.fromDateTime(room.at!).format(context),
            style: theme.textTheme.labelMedium?.copyWith(color: summaryColor),
          );
    final snippet = Text(
      preview,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(color: summaryColor),
    );
    final draft = _DraftLabel(
      key: ValueKey((
        widget.api.origin,
        widget.api.actorId,
        room.direct,
        room.id,
        _draftRevision,
      )),
      origin: widget.api.origin,
      actor: widget.api.actorId,
      room: room,
      vault: widget.vault,
    );
    return DecoratedBox(
      key: ValueKey((room.direct, room.id)),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: .55),
            width: .75,
          ),
        ),
      ),
      child: InkWell(
        onTap: () => _visit(() => widget.open(room, null)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(room.direct ? 24 : 12),
                  child: SizedBox.square(
                    dimension: 43,
                    child: ColoredBox(
                      color: colors.surfaceContainerHigh,
                      child: path == null
                          ? fallback
                          : ProtectedThumbnail(
                              key: ValueKey((widget.api.actorId, path)),
                              api: widget.api,
                              path: path,
                              fallback: fallback,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (MediaQuery.textScalerOf(context).scale(14) > 18 ||
                        room.unread > 999 ||
                        room.mentions > 99) ...[
                      name,
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [if (time != null) time, ...details],
                      ),
                      draft,
                      snippet,
                    ] else ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: name),
                          if (time != null) ...[
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: time,
                            ),
                          ],
                        ],
                      ),
                      Row(
                        children: [
                          draft,
                          Expanded(child: snippet),
                          if (details.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Row(
                              spacing: 6,
                              mainAxisSize: MainAxisSize.min,
                              children: details,
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (room.firstRequest != null)
                      TextButton(
                        onPressed: () =>
                            _visit(() => widget.open(room, room.firstRequest)),
                        child: Text(
                          uiText(context, 'Da decidere · {0}', [room.requests]),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read only visible rooms. Filters and background polls shouldn't unlock
/// the same journal again. Refresh on return to Home or a manual refresh.
class _DraftLabel extends StatefulWidget {
  const _DraftLabel({
    required super.key,
    required this.origin,
    required this.actor,
    required this.room,
    required this.vault,
  });
  final Uri origin;
  final String actor;
  final Conversation room;
  final DraftVault vault;

  @override
  State<_DraftLabel> createState() => _DraftLabelState();
}

class _DraftLabelState extends State<_DraftLabel> {
  late final _present = ChatJournal.hasSavedDraft(
    vault: widget.vault,
    origin: widget.origin,
    actor: widget.actor,
    workspace: widget.room.id,
    direct: widget.room.direct,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _present,
    builder: (context, snapshot) => snapshot.data == true
        ? Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Text(
              uiText(context, 'Bozza'),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          )
        : const SizedBox.shrink(),
  );
}
