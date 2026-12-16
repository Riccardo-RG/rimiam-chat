import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'journey.dart';
import 'personal_navigation.dart';
import 'studio_theme.dart';
import 'ui_language.dart';
import 'workspace_governance.dart' show GroupRecord, groupDate, groupIssue;

class DiaryPage extends StatefulWidget {
  DiaryPage({Key? key, required this.api, this.workspaceId})
    : super(key: key ?? ValueKey((api, api.actorId, workspaceId)));

  final RimiamApi api;
  final String? workspaceId;

  @override
  State<DiaryPage> createState() => _DiaryState();
}

class _DiaryState extends State<DiaryPage> with WidgetsBindingObserver {
  late final _actor = widget.api.actorId;
  final _body = TextEditingController();
  List<GroupRecord> _entries = [];
  String? _workspace, _next, _error, _pendingId;
  bool _active = true, _busy = false, _canWrite = false;
  bool _composing = false, _linked = false, _loaded = false;
  int _epoch = 0, _version = 0;
  bool get _authorizedSession =>
      mounted && _active && _actor.isNotEmpty && widget.api.actorId == _actor;
  bool _current(int epoch) => _authorizedSession && epoch == _epoch;
  String get _path =>
      '/api/v1/workspaces/${Uri.encodeComponent(_workspace!)}/diary';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _body.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_active &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused)) {
      _epoch++;
      setState(() {
        _active = false;
        _loaded = _canWrite = _busy = false;
        _entries = [];
        _next = _error = null;
      });
    } else if (!_active && state == AppLifecycleState.resumed) {
      setState(() => _active = true);
      _load();
    }
  }

  void _resetDraft() {
    _body.clear();
    _composing = false;
    _pendingId = null;
  }

  void _failed(Object error) {
    setState(() {
      _error = groupIssue(error);
      if (error is ApiError &&
          ({401, 403, 404}.contains(error.status) ||
              error.code == 'AUTH_CONTEXT_CHANGED')) {
        _entries = [];
        _loaded = _canWrite = false;
        _next = null;
        _resetDraft();
      }
    });
  }

  Future<void> _load({bool older = false}) async {
    if (!_authorizedSession || _busy || (older && _next == null)) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final target =
          widget.workspaceId ??
          _workspace ??
          (await widget.api.post('/api/v1/personal-space', {
                'expectedActorId': _actor,
              }))['id']
              as String;
      if (!_current(epoch)) return;
      _workspace = target;
      var result = await widget.api.get(
        older ? '$_path?before=${Uri.encodeQueryComponent(_next!)}' : _path,
      );
      if (!_current(epoch)) return;
      // Avoid merging per-note selections that came from different revisions.
      if (older && result['version'] != _version) {
        older = false;
        result = await widget.api.get(_path);
        if (!_current(epoch)) return;
      }
      final page = (result['entries'] as List).cast<GroupRecord>();
      setState(() {
        _entries = older
            ? [
                ..._entries,
                ...page.where(
                  (entry) => !_entries.any((old) => old['id'] == entry['id']),
                ),
              ]
            : page;
        _canWrite = result['canWrite'] == true;
        _linked = result['linked'] as bool;
        _version = result['version'] as int;
        _next = result['next'] as String?;
        _loaded = true;
        if (!_canWrite ||
            (_pendingId != null && page.any((e) => e['id'] == _pendingId))) {
          _resetDraft();
        }
      });
    } catch (error) {
      if (_current(epoch)) _failed(error);
    } finally {
      if (_current(epoch)) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool? link, String? entryId}) async {
    if (!_authorizedSession || !_canWrite || _busy) return;
    final body = _body.text.trim();
    if (link == null && (body.isEmpty || body.length > 2000)) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool reload = false, linkChanged = false;
    try {
      if (link == null) {
        await widget.api.post(_path, {
          'action': 'create',
          'expectedActorId': _actor,
          'id': _pendingId ??= widget.api.newId(),
          'body': body,
        });
        if (!_current(epoch)) return;
        FocusManager.instance.primaryFocus?.unfocus();
        setState(_resetDraft);
        reload = true;
      } else {
        final result = await widget.api.post(_path, {
          'action': entryId == null ? 'link' : 'link_entry',
          if (entryId != null) 'id': entryId,
          'expectedActorId': _actor,
          'linked': link,
          'expectedVersion': _version,
        });
        if (!_current(epoch)) return;
        final version = result['version'] as int;
        final linked = result['linked'] as bool;
        setState(() {
          _version = version;
          _linked = linked;
          if (entryId != null) {
            _entries = [
              for (final entry in _entries)
                if (entry['id'] == entryId)
                  {...entry, 'individuallyLinked': link}
                else
                  entry,
            ];
          }
        });
      }
    } catch (error) {
      if (!_current(epoch)) return;
      if (link == null && error is ApiError && error.status == 400) {
        _pendingId = null;
      }
      // A stale link can be the acknowledgement of a successful previous tap.
      // Reconcile with the server before offering the control again.
      linkChanged =
          link != null && error is ApiError && error.code == 'STATE_STALE';
      reload = linkChanged;
      if (link == null &&
          error is ApiError &&
          error.code == 'COMMAND_ID_REUSED') {
        setState(() {
          _pendingId = null;
          _error = 'La prima nota è già salvata. Puoi salvare le modifiche come nuova nota.';
        });
      } else {
        _failed(error);
      }
    } finally {
      if (_current(epoch)) setState(() => _busy = false);
    }
    if (_current(epoch) && reload) {
      await _load();
      if (_authorizedSession && linkChanged && _loaded && _error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(
                context,
                'La selezione delle note è cambiata. Controlla lo stato aggiornato.',
              ),
            ),
          ),
        );
      }
    }
  }

  Widget _entry(GroupRecord entry) {
    final theme = Theme.of(context);
    final linked = entry['individuallyLinked'];
    final inContext = _linked || linked == true;
    return Padding(
      key: ValueKey(entry['id'] as String),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${entry['authorName']} · ${groupDate(context, entry['createdAt'])}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (inContext) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: uiText(context, 'Nel contesto'),
                  child: Image.asset(
                    'assets/brand.png',
                    width: 18,
                    height: 18,
                    excludeFromSemantics: true,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            entry['body'] as String,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.48),
          ),
          const SizedBox(height: 4),
          if (entry['sourceMessage'] case {
            'workspaceId': final String space,
            'messageId': final String message,
          })
            TextButton.icon(
              icon: const Icon(Icons.chat_bubble_outline, size: 18),
              label: Text(uiText(context, 'Vai al messaggio')),
              onPressed: _busy
                  ? null
                  : () async {
                      if (!_authorizedSession) return;
                      if (widget.workspaceId == space) {
                        Navigator.pop(context, message);
                      } else if (widget.workspaceId == null) {
                        await Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => WorkspaceJourney(
                              api: widget.api,
                              workspaceId: space,
                              workspaceName: uiText(context, 'Spazio'),
                              initialMessageId: message,
                            ),
                          ),
                        );
                        if (_authorizedSession) await _load();
                      }
                    },
            )
          else if (entry.containsKey('sourceMessage'))
            Text(
              uiText(context, 'Il messaggio originale non è più disponibile.'),
              style: theme.textTheme.labelMedium,
            ),
          if (linked is bool)
            if (_linked || !_canWrite)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  uiText(
                    context,
                    _linked
                        ? 'Inclusa con tutto il diario'
                        : linked
                        ? 'Nel contesto'
                        : 'Fuori dal contesto',
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () =>
                          _save(link: !linked, entryId: entry['id'] as String),
                icon: Icon(linked ? Icons.check_rounded : Icons.link, size: 18),
                label: Text(
                  uiText(
                    context,
                    linked ? 'Rimuovi dal contesto' : 'Aggiungi al contesto',
                  ),
                ),
              ),
          const SizedBox(height: 12),
          const Divider(height: 1),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final personal = widget.workspaceId == null;
    final title = uiText(
      context,
      personal ? 'Diario personale' : 'Diario dello spazio',
    );
    return Scaffold(
      appBar: AppBar(
        title: personal ? PersonalNavTitle(title) : Text(title),
        flexibleSpace: const StudioPanelHeaderSurface(),
      ),
      body: !_authorizedSession
          ? const SizedBox.shrink()
          : SafeArea(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  itemCount: _entries.length + 2,
                  itemBuilder: (context, index) {
                    if (index > 0 && index <= _entries.length)
                      return _entry(_entries[index - 1]);
                    if (index == 0)
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                personal
                                    ? Icons.lock_outline
                                    : Icons.group_outlined,
                                size: 16,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  uiText(
                                    context,
                                    personal ? 'Note visibili solo a te.' : 'Note visibili ai partecipanti dello spazio.',
                                  ),
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          if (_error != null)
                            Semantics(
                              liveRegion: true,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(uiText(context, _error!)),
                                trailing: TextButton(
                                  onPressed: _busy ? null : () => _load(),
                                  child: Text(uiText(context, 'Riprova')),
                                ),
                              ),
                            ),
                          if (_busy && !_loaded)
                            Center(
                              child: StudioLoading(
                                label: uiText(context, 'Caricamento…'),
                              ),
                            )
                          else if (_busy)
                            const LinearProgressIndicator(),
                          if (_loaded && _canWrite && !_composing)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: FilledButton.icon(
                                style: studioPrimaryAction,
                                icon: const Icon(Icons.add),
                                onPressed: _busy
                                    ? null
                                    : () => setState(() => _composing = true),
                                label: Text(uiText(context, 'Aggiungi nota')),
                              ),
                            ),
                          if (_loaded && _canWrite && _composing) ...[
                            TextField(
                              autofocus: true,
                              controller: _body,
                              readOnly: _busy || _pendingId != null,
                              minLines: 2,
                              maxLines: 5,
                              maxLength: 2000,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: uiText(context, 'Testo della nota'),
                                counterText: '${_body.text.trim().length}/2000',
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton(
                                  style: studioPrimaryAction,
                                  onPressed:
                                      _busy ||
                                          _body.text.trim().isEmpty ||
                                          _body.text.trim().length > 2000
                                      ? null
                                      : () => _save(),
                                  child: Text(uiText(context, 'Salva nota')),
                                ),
                                TextButton(
                                  onPressed: _busy || _pendingId != null
                                      ? null
                                      : () => setState(_resetDraft),
                                  child: Text(uiText(context, 'Annulla')),
                                ),
                              ],
                            ),
                          ],
                          if (_loaded)
                            SwitchListTile.adaptive(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              tileColor: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerLow,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              title: Text(
                                uiText(context, 'Collega tutto il diario'),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              subtitle: Text(
                                uiText(
                                  context,
                                  _entries.isEmpty ||
                                          _entries.first['individuallyLinked']
                                              is! bool
                                      ? 'Quando è collegato, l’assistente può consultare tutte le note presenti e future.'
                                      : _linked
                                      ? 'L’assistente può consultare tutte le note presenti e future. Scollegando il diario si torna alle note scelte singolarmente.'
                                      : 'L’assistente può consultare solo le note aggiunte al contesto.',
                                ),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      height: 1.35,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                              value: _linked,
                              onChanged: !_canWrite || _busy
                                  ? null
                                  : (value) => _save(link: value),
                            ),
                          if (_loaded && _entries.isEmpty && !_composing)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: StudioEmpty(
                                icon: Icons.menu_book_outlined,
                                label: uiText(
                                  context,
                                  'Nessuna nota nel diario.',
                                ),
                              ),
                            ),
                        ],
                      );
                    if (_next == null) return const SizedBox.shrink();
                    return TextButton(
                      onPressed: _busy ? null : () => _load(older: true),
                      child: Text(uiText(context, 'Note precedenti')),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
