import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'ui_language.dart';

const _path = '/api/v1/account-guide';
final _changes = ValueNotifier<int>(0);

enum GuideMove { next, previous }

enum GuideStop {
  home(
    'Parti dai tuoi spazi',
    'Apri una conversazione dalla Home o crea uno spazio per il tuo gruppo. In «Tu ed Emme» la conversazione è personale.',
  ),
  chat(
    'La chat del tuo spazio',
    'Apri il menu accanto a «Invia» e scegli «Coinvolgi Emme». Quando invii, domanda e risposta restano nella chat.',
  ),
  commands(
    'I comandi della chat',
    'Scrivi / nella chat per vedere i comandi. Con /contesto apri le informazioni di riferimento del gruppo.',
  ),
  tools(
    'Gli strumenti dello spazio',
    'Apri Strumenti nella chat. In Direzione trovi l’obiettivo del gruppo, in Diario puoi annotare ciò che vuoi ricordare.',
  ),
  shared(
    'Ritrova quello che avete condiviso',
    'In Condivisi trovi file, foto e link dello spazio. Apri una foto in Media e scegli «Vai al messaggio» per tornare alla conversazione.',
  ),
  model(
    'Modello e istruzioni',
    'Il modello riceve le regole di RIMIAM e le istruzioni dello spazio. Chi ha creato lo spazio può scegliere il modello e indicare come deve rispondere.',
  ),
  personalChat('Tu ed Emme', 'Visibile solo a te.'),
  documents('Documenti personali', 'File, foto e note visibili solo a te.'),
  personalModel(
    'Modello e istruzioni',
    'Per «Tu ed Emme» scegli il modello e le istruzioni su come rispondere. Puoi leggere le regole di RIMIAM che il modello riceve.',
  );

  const GuideStop(this.title, this.copy);
  final String title, copy;
}

List<GuideStop> workspaceGuideStops({
  required bool fromHome,
  bool commands = true,
}) => [
  if (fromHome) GuideStop.home,
  GuideStop.chat,
  if (commands) GuideStop.commands,
  GuideStop.tools,
  GuideStop.shared,
  GuideStop.model,
];

const personalGuideStops = [
  GuideStop.home,
  GuideStop.personalChat,
  GuideStop.documents,
  GuideStop.personalModel,
];

typedef GuideProgress = ({List<GuideStop> stops, int index});

Future<void> dismissAccountGuide(RimiamApi api) async {
  final owner = api.actorId;
  final result = await api.post(_path, {'expectedActorId': owner});
  if (api.actorId != owner ||
      result['actorId'] != owner ||
      result['dismissed'] != true) {
    throw StateError('AUTH_CONTEXT_CHANGED');
  }
  _changes.value++;
}

class GuideInvitation extends StatefulWidget {
  const GuideInvitation({super.key, required this.api, required this.start});
  final RimiamApi api;
  final VoidCallback start;
  @override
  State<GuideInvitation> createState() => _GuideInvitationState();
}

class _GuideInvitationState extends State<GuideInvitation>
    with WidgetsBindingObserver {
  bool visible = false, busy = false, failed = false;
  int read = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changes.addListener(refresh);
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    final owner = widget.api.actorId, request = ++read;
    try {
      final value = await widget.api.get(_path);
      if (mounted && widget.api.actorId == owner && request == read) {
        setState(
          () => visible =
              value['actorId'] == owner && value['dismissed'] == false,
        );
      }
    } catch (_) {
      /* A missing introduction must never block the conversation. */
    }
  }

  Future<void> acknowledge(bool start) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    final open = widget.start;
    final owner = widget.api.actorId;
    try {
      await dismissAccountGuide(widget.api);
      if (!mounted || owner != widget.api.actorId) return;
      setState(() => visible = false);
      if (start && ModalRoute.of(context)?.isCurrent == true) open();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.explore_outlined, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    uiText(context, 'Vuoi fare un giro in RIMIAM?'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: busy ? null : () => acknowledge(false),
                  child: Text(uiText(context, 'Salta')),
                ),
                FilledButton.tonal(
                  onPressed: busy ? null : () => acknowledge(true),
                  child: Text(uiText(context, 'Fammi vedere')),
                ),
              ],
            ),
            if (failed)
              Text(uiText(context, 'Non riesco a salvare la scelta. Riprova.')),
          ],
        ),
      ),
    );
  }
}

// Show the room picker over Home. After entering, the same controls sit
// below the live chat and tool pages, leaving their content in view.
Future<GuideMove?> showGuidePrompt(
  BuildContext c,
  GuideProgress progress, {
  Widget? roomPicker,
}) => showModalBottomSheet<GuideMove>(
  context: c,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) => GuideControls(
    progress: progress,
    roomPicker: roomPicker,
    onMove: (move) => Navigator.pop(context, move),
    onClose: () => Navigator.pop(context),
  ),
);

class GuideControls extends StatelessWidget {
  const GuideControls({
    super.key,
    required this.progress,
    required this.onMove,
    required this.onClose,
    this.roomPicker,
  });
  final GuideProgress progress;
  final ValueChanged<GuideMove> onMove;
  final VoidCallback onClose;
  final Widget? roomPicker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stop = progress.stops[progress.index];
    final last = progress.index + 1 == progress.stops.length;
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .40,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.explore_outlined, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        stop == GuideStop.home
                            ? uiText(context, 'Guida a RIMIAM')
                            : uiText(context, 'Passaggio {0} di {1}', [
                                progress.index + 1,
                                progress.stops.length,
                              ]),
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: uiText(context, 'Chiudi'),
                      onPressed: onClose,
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                Semantics(
                  liveRegion: true,
                  header: true,
                  child: Text(
                    uiText(context, stop.title),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  uiText(context, stop.copy),
                  style: theme.textTheme.bodyMedium,
                ),
                if (roomPicker != null) roomPicker!,
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      if (progress.index > 0)
                        TextButton(
                          onPressed: () => onMove(GuideMove.previous),
                          child: Text(uiText(context, 'Indietro')),
                        ),
                      FilledButton.tonal(
                        onPressed: last
                            ? onClose
                            : () => onMove(GuideMove.next),
                        child: Text(uiText(context, last ? 'Fine' : 'Avanti')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GuidedPage extends StatefulWidget {
  const GuidedPage({super.key, required this.progress, required this.child});
  final GuideProgress progress;
  final Widget child;
  @override
  State<GuidedPage> createState() => _GuidedPageState();
}

class _GuidedPageState extends State<GuidedPage> {
  bool guiding = true;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: widget.child),
      if (guiding)
        GuideControls(
          progress: widget.progress,
          onMove: (move) => Navigator.of(context).maybePop(move),
          onClose: () => setState(() => guiding = false),
        ),
    ],
  );
}
