part of 'native_push.dart';

class NativePushSettings extends StatefulWidget {
  const NativePushSettings({
    super.key,
    required this.api,
    required String workspaceId,
  }) : workspaceId = workspaceId,
       personal = false;
  const NativePushSettings.personal({
    super.key,
    required this.api,
    String? thread,
  }) : workspaceId = thread,
       personal = true;
  final RimiamApi api;
  final String? workspaceId;
  final bool personal;
  @override
  State<NativePushSettings> createState() => _NativePushSettingsState();
}

class _NativePushSettingsState extends State<NativePushSettings>
    with WidgetsBindingObserver {
  late PushRegistration _registration;
  late final StreamSubscription<String> _listener;
  Map<String, dynamic>? _preference;
  late String _actor;
  String? _workspace;
  bool? _configured;
  bool _allowed = false,
      _matches = false,
      _checkingToken = false,
      _mutating = false;
  String _issue = '';
  int _turn = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _actor = widget.api.actorId;
    _registration = PushRegistration.forApi(widget.api);
    _listener = _registration.device.events
        .where((e) => e == 'tokenChanged')
        .listen((_) {
          if (!_mutating) unawaited(_refresh());
        });
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(NativePushSettings old) {
    super.didUpdateWidget(old);
    if (old.api != widget.api ||
        _actor != widget.api.actorId ||
        old.workspaceId != widget.workspaceId ||
        old.personal != widget.personal) {
      _preference = null;
      _workspace = null;
      _configured = null;
      _actor = widget.api.actorId;
      _registration = PushRegistration.forApi(widget.api);
      unawaited(_refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_mutating) unawaited(_refresh());
  }

  @override
  void dispose() {
    _turn++;
    WidgetsBinding.instance.removeObserver(this);
    _listener.cancel();
    super.dispose();
  }

  bool _current(int turn) =>
      mounted &&
      turn == _turn &&
      _actor.isNotEmpty &&
      widget.api.actorId == _actor;

  Future<void> _refresh() async {
    final turn = ++_turn;
    if (!_current(turn)) return;
    setState(() {
      _issue = '';
      _configured = null;
      _matches = false;
    });
    try {
      final workspace =
          widget.workspaceId ??
          _workspace ??
          (await widget.api.post('/api/v1/personal-space', {
            'expectedActorId': _actor,
          }))['id'];
      if (!_current(turn)) return;
      if (workspace is! String || !_uuid.hasMatch(workspace))
        throw const FormatException();
      _workspace = workspace;
      final saved = await _registration.binding();
      if (!_current(turn)) return;
      final pref = await _registration.preference(workspace, saved);
      if (!_current(turn)) return;
      setState(() {
        _preference = pref;
        _checkingToken = false;
      });
      // A server-side opt-out needs no push provider or native permission.
      if (pref['configured'] != true) return;
      final os = await _registration.device.status();
      if (!_current(turn)) return;
      setState(() {
        _configured = os['configured'] == true;
        _allowed = os['allowed'] == true;
        _checkingToken =
            _configured == true &&
            _allowed &&
            pref['enabled'] == true &&
            saved['deviceId'] == pref['deviceId'];
      });
      if (!_checkingToken) return;
      final actual = await _registration.device.token();
      if (_current(turn)) {
        setState(() {
          _checkingToken = false;
          _matches = saved['tokenHash'] == _hash(actual);
        });
      }
    } on Object {
      if (_current(turn)) {
        setState(() {
          _issue =
              'Verifica del telefono non riuscita. Riprova quando sei online.';
          _checkingToken = false;
        });
      }
    }
  }

  Future<void> _change(bool enable) async {
    final workspace = _workspace;
    if (_mutating || workspace == null || !_current(_turn)) return;
    final turn = ++_turn;
    setState(() {
      _mutating = true;
      _issue = '';
    });
    try {
      if (enable) {
        if (!await _registration.enable(workspace)) {
          if (_current(turn))
            setState(
              () => _issue = 'Per ricevere gli avvisi, consenti le notifiche nelle impostazioni del telefono.',
            );
          return;
        }
      } else {
        final id = _preference?['deviceId'];
        if (id is! String) return;
        await _registration.disable(workspace, id);
      }
      if (_current(turn)) await _refresh();
    } on Object {
      if (_current(turn))
        setState(
          () => _issue = 'Il telefono non ha confermato la modifica. Verifica la connessione e riprova.',
        );
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  String? _status() {
    final preference = _preference;
    if (preference?['configured'] == false)
      return 'Le notifiche per questo sistema sono disattivate sul server.';
    if (_configured == false)
      return 'Questa versione dell’app non include le notifiche per il telefono.';
    if (preference == null || _configured == null)
      return _issue.isEmpty ? 'Verifica degli avvisi…' : null;
    if (_checkingToken) return 'Verifica della registrazione…';
    if (preference['optedIn'] == true) {
      if (_matches)
        return widget.personal
            ? 'Avvisi attivi su questo telefono.'
            : 'Avvisi attivi per questo spazio.';
      if (_issue.isNotEmpty) return null;
      if (!_allowed)
        return 'Per ricevere gli avvisi, consenti le notifiche nelle impostazioni del telefono.';
      return 'La registrazione del telefono è cambiata. Conferma per ricevere di nuovo gli avvisi.';
    }
    if (!widget.personal)
      return 'Ricevi un avviso quando ci sono novità nello spazio. Il testo dei messaggi resta nella chat.';
    return widget.workspaceId == null
        ? 'Ricevi su questo telefono gli avvisi dei tuoi promemoria personali.'
        : 'Ricevi un avviso per le ricerche di questa conversazione quando scegli «Avvisami».';
  }

  @override
  Widget build(BuildContext context) {
    final pref = _preference, optedIn = pref?['optedIn'] == true;
    final available = pref?['configured'] == true && _configured == true;
    final personal = widget.personal,
        research = personal && widget.workspaceId != null;
    final status = _status();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          uiText(
            context,
            research
                ? 'Avvisi per questa conversazione'
                : personal
                ? 'Notifiche personali'
                : 'Notifiche sul telefono',
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (status != null)
              StudioGroup(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 22,
                ),
                child: Column(
                  children: [
                    Icon(
                      _matches
                          ? Icons.notifications_active_outlined
                          : available
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_paused_outlined,
                      size: 32,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        uiText(context, status),
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(height: 1.4),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            if (available && !_checkingToken && !_matches)
              FilledButton(
                style: studioPrimaryAction,
                onPressed: _mutating ? null : () => _change(true),
                child: Text(
                  uiText(
                    context,
                    optedIn
                        ? 'Riattiva gli avvisi'
                        : personal
                        ? 'Attiva su questo telefono'
                        : 'Attiva per questo spazio',
                  ),
                ),
              ),
            if (optedIn && available && !_checkingToken && !_matches)
              const SizedBox(height: 8),
            if (optedIn)
              OutlinedButton(
                onPressed: _mutating ? null : () => _change(false),
                child: Text(
                  uiText(
                    context,
                    personal
                        ? 'Disattiva su questo telefono'
                        : 'Disattiva per questo spazio',
                  ),
                ),
              ),
            if (available)
              TextButton.icon(
                icon: const Icon(Icons.settings_outlined, size: 19),
                onPressed: () async {
                  try {
                    await _registration.device.settings();
                  } on Object {
                    if (mounted)
                      setState(
                        () => _issue = 'Apri le impostazioni del telefono e seleziona le notifiche di RIMIAM.',
                      );
                  }
                },
                label: Text(
                  uiText(context, 'Apri impostazioni del dispositivo'),
                ),
              ),
            if (_issue.isNotEmpty) ...[
              Semantics(liveRegion: true, child: Text(uiText(context, _issue))),
              TextButton(
                onPressed: _mutating ? null : _refresh,
                child: Text(uiText(context, 'Riprova verifica')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
