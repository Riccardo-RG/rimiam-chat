import 'ui_language.dart';
import 'studio_theme.dart';

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'chat_journal.dart';
import 'agenda_commands.dart';
import 'agenda_editor.dart';

/// Same two actions on the home preview and day view. Keep the labels
/// readable when the available width or the user's text size changes.
class AgendaActions extends StatelessWidget {
  const AgendaActions({super.key, required this.create});
  final ValueChanged<AgendaAction>? create;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final stacked =
          bounds.maxWidth < 23 * MediaQuery.textScalerOf(context).scale(14);
      Widget action(AgendaAction kind, IconData icon, String label) {
        final glyph = Icon(icon, size: 21);
        final title = Text(
          label,
          textAlign: stacked ? TextAlign.start : TextAlign.center,
        );
        return TextButton(
          style: TextButton.styleFrom(
            shape: const RoundedRectangleBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            minimumSize: const Size(48, 48),
          ),
          onPressed: create == null ? null : () => create!(kind),
          child: stacked
              ? Row(
                  children: [
                    glyph,
                    const SizedBox(width: 10),
                    Expanded(child: title),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [glyph, const SizedBox(height: 5), title],
                ),
        );
      }

      final reminder = action(
        AgendaAction.reminder,
        Icons.add_alert_outlined,
        uiText(context, 'Nuovo promemoria'),
      );
      final event = action(
        AgendaAction.appointment,
        Icons.event_available_outlined,
        uiText(context, 'Nuovo appuntamento'),
      );
      return StudioGroup(
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  reminder,
                  const Divider(height: 1, indent: 12, endIndent: 12),
                  event,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: reminder),
                    const VerticalDivider(width: 1, indent: 14, endIndent: 14),
                    Expanded(child: event),
                  ],
                ),
              ),
      );
    },
  );
}

class HomeAgendaPreview extends StatefulWidget {
  HomeAgendaPreview({
    Key? key,
    required this.api,
    required this.open,
    this.vault = const DeviceDraftVault(),
    this.timeZone = agendaLocalZone,
    this.now = DateTime.now,
  }) : super(key: key ?? ValueKey((api, api.actorId)));
  final RimiamApi api;
  final Future<void> Function(AgendaAction?) open;
  final DraftVault vault;
  final Future<String> Function() timeZone;
  final DateTime Function() now;
  @override
  State<HomeAgendaPreview> createState() => _HomeAgendaPreviewState();
}

class _HomeAgendaPreviewState extends State<HomeAgendaPreview>
    with WidgetsBindingObserver {
  late final _actor = widget.api.actorId,
      _key =
          'rimiam.home.agenda.${sha256.convert(utf8.encode(jsonEncode([widget.api.origin.origin, _actor])))}';
  bool _visible = true, _started = false, _active = true, _loading = false;
  List<AgendaJson> _items = [];
  String? _error;
  int _generation = 0;
  late final Timer _timer;
  Future<void> _preferenceWrites = Future.value();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_active && _visible && ModalRoute.of(context)?.isCurrent != false)
        unawaited(_refresh());
    });
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    String? pref;
    try {
      pref = await widget.vault.read(_key);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _visible = pref != 'hidden';
      _started = true;
    });
    if (_visible) await _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _active = false;
      _generation++;
      if (mounted) setState(() => _items = []);
    } else if (s == AppLifecycleState.resumed) {
      _active = true;
      if (_visible) unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    if (!_started || !_visible || !_active || widget.api.actorId != _actor)
      return;
    final g = ++_generation;
    setState(() => _loading = true);
    try {
      final z = await widget.timeZone();
      final result = await widget.api.get(agendaPath(widget.now(), z));
      if (mounted && g == _generation && widget.api.actorId == _actor)
        setState(() {
          _items = agendaRows(result['items']);
          _error = null;
        });
    } catch (_) {
      if (mounted && g == _generation)
        setState(() {
          _error = 'Impossibile aggiornare gli impegni.';
          _items = [];
        });
    } finally {
      if (mounted && g == _generation) setState(() => _loading = false);
    }
  }

  void _toggle() {
    final value = !_visible;
    _generation++;
    setState(() {
      _visible = value;
      _items = [];
      _error = null;
      _loading = false;
    });
    _preferenceWrites = _preferenceWrites
        .then((_) => widget.vault.replace(_key, value ? null : 'hidden'))
        .catchError((Object _) {
          if (mounted)
            setState(
              () =>
                  _error = 'Impossibile salvare la preferenza sul dispositivo.',
            );
        });
    if (value) unawaited(_refresh());
  }

  Future<void> _open(AgendaAction? action) async {
    await widget.open(action);
    if (mounted && _visible) await _refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _open(null),
                child: Text(
                  uiText(context, 'Oggi'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          ),
          if (_visible && _started)
            if (MediaQuery.sizeOf(context).width <
                20 * MediaQuery.textScalerOf(context).scale(14))
              IconButton(
                tooltip: uiText(context, 'Calendario'),
                onPressed: () => _open(null),
                icon: const Icon(Icons.calendar_month_outlined, size: 21),
              )
            else
              TextButton.icon(
                onPressed: () => _open(null),
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: Text(uiText(context, 'Calendario')),
              ),
          IconButton(
            tooltip: _visible
                ? uiText(context, 'Nascondi Oggi')
                : uiText(context, 'Mostra Oggi'),
            onPressed: _started ? _toggle : null,
            icon: Icon(_visible ? Icons.expand_less : Icons.expand_more),
          ),
        ],
      ),
      if (_visible && _started) ...[
        AgendaActions(create: _open),
        const SizedBox(height: 6),
        if (_error != null)
          TextButton(
            onPressed: _refresh,
            child: Text(uiText(context, '{0} Riprova', [_error])),
          )
        else if (_items.isEmpty && _loading)
          const LinearProgressIndicator()
        else if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            child: Text(
              uiText(context, 'Nessun impegno oggi.'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          for (final i in _items.take(3))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Text(
                agendaTime(
                  context,
                  DateTime.parse(i['at'] as String).toLocal(),
                ),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              title: Text(
                i['title'] as String,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  if (i['personal'] == true)
                    uiText(context, 'Solo io')
                  else
                    i['workspaceName'] as String,
                  if (i['rsvp'] == 'pending') uiText(context, 'Da confermare'),
                ].join(' · '),
              ),
              onTap: () => _open(null),
            ),
          if (_items.length > 3)
            TextButton(
              onPressed: () => _open(null),
              child: Text(
                uiText(context, 'Tutti gli impegni ({0})', [_items.length]),
              ),
            ),
        ],
      ],
    ],
  );
}
