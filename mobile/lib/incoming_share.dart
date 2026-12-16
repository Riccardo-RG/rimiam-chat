import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'attachment_staging.dart';
import 'chat_journal.dart';
import 'direct_conversation.dart';
import 'incoming_share_draft.dart';
import 'journey.dart';
import 'participant_profile.dart' show IdentityAvatar;
import 'studio_theme.dart';
import 'ui_language.dart';

const _channel = MethodChannel('rimiam/incoming_share');
const _invalid =
    'Condivisione non disponibile. Scegli un testo, un link o file compatibili fino a 8 MiB totali.';

class IncomingShareNavigation extends StatefulWidget {
  const IncomingShareNavigation({
    super.key,
    required this.api,
    required this.child,
    this.vault = const DeviceDraftVault(),
  });
  final RimiamApi api;
  final Widget child;
  final DraftVault vault;

  static Future<void> discardPending() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Hosts built before inbound sharing have no native inbox.
    } on PlatformException {
      // Do not block sign-out on native cleanup.
    }
  }

  @override
  State<IncomingShareNavigation> createState() => _ShareNavigationState();
}

class _ShareNavigationState extends State<IncomingShareNavigation>
    with WidgetsBindingObserver {
  bool _checking = false, _queued = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') unawaited(_check());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_check());
  }

  Future<void> _check() async {
    if (!mounted || !_foreground) return;
    if (_checking) {
      _queued = true;
      return;
    }
    final api = widget.api, actor = api.actorId;
    if (actor.isEmpty) return;
    bool sameAccount() => mounted && widget.api == api && api.actorId == actor;
    void explain(String source) {
      if (!sameAccount()) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(uiText(context, source))));
    }

    _checking = true;
    try {
      final owner = sha256
          .convert(utf8.encode(jsonEncode([api.origin.origin, actor])))
          .toString();
      final raw = await _channel.invokeMethod<Object?>('take', owner);
      if (raw == null || !mounted || !sameAccount()) return;
      final draft = IncomingShareDraft.parse(raw);
      FocusManager.instance.primaryFocus?.unfocus();
      final target = await showModalBottomSheet<ShareDestination>(
        context: context,
        isScrollControlled: true,
        clipBehavior: Clip.antiAlias,
        useSafeArea: true,
        // Never allow a swipe to discard a draft while it is being persisted.
        enableDrag: false,
        isDismissible: false,
        builder: (_) => _ShareChooser(
          draft: draft,
          api: api,
          vault: widget.vault,
          actor: actor,
          sameAccount: sameAccount,
        ),
      );
      if (!mounted || target == null || !sameAccount()) return;
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => target.direct
                ? DirectConversation(
                    api: api,
                    id: target.id,
                    name: target.name,
                    vault: widget.vault,
                  )
                : WorkspaceJourney(
                    api: api,
                    workspaceId: target.id,
                    workspaceName: target.name,
                    vault: widget.vault,
                  ),
          ),
        ),
      );
    } on MissingPluginException {
      // Tests, non-mobile platforms or hosts built before the feature.
    } on PlatformException catch (error) {
      explain(
        error.code == 'owner'
            ? 'Apri RIMIAM con il tuo account e riprova la condivisione.'
            : _invalid,
      );
    } on AttachmentProblem catch (error) {
      explain(error.message);
    } on FormatException {
      explain(_invalid);
    } finally {
      _checking = false;
      if (_queued) {
        _queued = false;
        unawaited(_check());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ShareChooser extends StatefulWidget {
  const _ShareChooser({
    required this.api,
    required this.actor,
    required this.sameAccount,
    required this.draft,
    required this.vault,
  });
  final RimiamApi api;
  final String actor;
  final bool Function() sameAccount;
  final IncomingShareDraft draft;
  final DraftVault vault;

  @override
  State<_ShareChooser> createState() => _ShareChooserState();
}

class _ShareChooserState extends State<_ShareChooser>
    with WidgetsBindingObserver {
  bool _loading = true, _expired = false;
  List<ShareDestination>? _chats;
  String? _error;
  ShareDestination? _selected;
  int _epoch = 0;
  bool get _active => mounted && widget.sameAccount() && !_expired;
  bool get _busy => _selected != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy && !_expired) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _report(Object error) {
    setState(() {
      _selected = null;
      _loading = false;
      if (error is ApiError && error.status == 401 || !widget.sameAccount()) {
        _expired = true;
        _chats = null;
        _error = 'Accedi di nuovo e ripeti la condivisione.';
      } else if (error is FormatException) {
        _error = 'C’è già una bozza in questa chat. Completa la bozza o scegli un’altra chat.';
      } else if (error is ApiError && [403, 404].contains(error.status)) {
        _error = 'Non puoi scrivere in questa chat. Scegline un’altra.';
      } else {
        _error = 'Non riesco a preparare la bozza. Riprova.';
      }
    });
  }

  Future<void> _refresh() async {
    final epoch = ++_epoch;
    setState(() {
      _loading = true;
      _error = null;
      _chats = null;
    });
    try {
      if (!widget.sameAccount())
        throw const ApiError(401, 'AUTH_CONTEXT_CHANGED');
      final api = widget.api;
      final lists = await Future.wait([
        api.get('/api/v1/workspaces').then((r) => r['workspaces'] as List),
        api.getList('/api/v1/direct-chats'),
      ]);
      if (!mounted || epoch != _epoch) return;
      if (!widget.sameAccount())
        throw const ApiError(401, 'AUTH_CONTEXT_CHANGED');
      final chats = [
        for (final (index, list) in lists.indexed)
          for (final row in list)
            (
              id: row['id'] as String,
              name: row['name'] as String,
              direct: index == 1,
            ),
      ];
      setState(() {
        _chats = chats;
        _loading = false;
      });
    } catch (error) {
      if (mounted && epoch == _epoch) _report(error);
    }
  }

  Future<void> _choose(ShareDestination target) async {
    if (!_active || _busy) return;
    setState(() {
      _selected = target;
      _error = null;
    });
    final journal = ChatJournal.forSession(
      widget.api,
      actor: widget.actor,
      workspace: target.id,
      direct: target.direct,
      vault: widget.vault,
    );
    bool active() => _active && ModalRoute.of(context)?.isCurrent == true;
    try {
      await widget.draft.prepare(
        api: widget.api,
        journal: journal,
        active: active,
      );
      if (mounted && active())
        Navigator.of(context).pop(target);
      else if (mounted)
        setState(() => _selected = null);
    } catch (error) {
      if (mounted) _report(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final chats = _active ? _chats : null;
    final draft = widget.draft;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioSheetHeader(
                title: uiText(context, 'Scegli una chat'),
                onClose: _busy ? null : () => Navigator.pop(context),
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_error case final message?)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      uiText(context, message),
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                ),
              if (!_loading && chats == null && _active)
                TextButton(
                  onPressed: _refresh,
                  child: Text(uiText(context, 'Riprova')),
                ),
              if (chats != null)
                Flexible(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    shrinkWrap: true,
                    children: [
                      _Preview(draft),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 12,
                        ),
                        child: Text(
                          uiText(
                            context,
                            chats.isEmpty
                                ? 'Non ci sono ancora chat in cui condividere.'
                                : 'Il contenuto si apre in bozza. Decidi tu quando inviarlo.',
                          ),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                      for (final direct in [false, true])
                        if (chats.any((target) => direct == target.direct)) ...[
                          StudioSectionTitle(
                            uiText(
                              context,
                              direct ? 'Chat private' : 'I tuoi spazi',
                            ),
                          ),
                          for (final chat in chats.where(
                            (target) => target.direct == direct,
                          ))
                            ListTile(
                              enabled: !_busy,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              leading: direct
                                  ? IdentityAvatar(
                                      api: widget.api,
                                      name: chat.name,
                                      photo: null,
                                      radius: 16,
                                    )
                                  : Image(
                                      image: spaceIcon,
                                      width: 30,
                                      height: 30,
                                      color: colors.onSurfaceVariant,
                                    ),
                              title: Text(chat.name),
                              trailing: _selected == chat
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.chevron_right_rounded),
                              onTap: () => _choose(chat),
                            ),
                        ],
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

class _Preview extends StatelessWidget {
  const _Preview(this.draft);
  final IncomingShareDraft draft;
  static final _image = RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return StudioGroup(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (draft.text.isNotEmpty)
            Text(draft.text, maxLines: 4, overflow: TextOverflow.ellipsis),
          if (draft.text.isNotEmpty && draft.files.isNotEmpty)
            const SizedBox(height: 6),
          for (final file in draft.files)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: SizedBox.square(
                      dimension: 40,
                      child: _image.hasMatch(file.name)
                          ? Image.memory(
                              file.bytes,
                              cacheWidth: 120,
                              cacheHeight: 120,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.broken_image_outlined),
                            )
                          : ColoredBox(
                              color: colors.secondaryContainer,
                              child: Icon(
                                Icons.insert_drive_file_outlined,
                                color: colors.onSurfaceVariant,
                                size: 21,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
