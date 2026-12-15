import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'ui_language.dart';
import 'workspace_governance.dart' show groupIssue, groupDenied;

/// This form receives a reference only. The original conversation never
/// becomes a second copy in the journal or in the assistant context.
class MessageDiaryPage extends StatefulWidget {
  const MessageDiaryPage({
    super.key,
    required this.api,
    required this.workspace,
    required this.name,
    required this.message,
    required this.canContribute,
  });
  final RimiamApi api;
  final String workspace, name, message;
  final bool canContribute;
  @override
  State<MessageDiaryPage> createState() => _CaptureState();
}

class _CaptureState extends State<MessageDiaryPage> {
  late final actor = widget.api.actorId;
  late final id = widget.api.newId();
  final body = TextEditingController();
  int epoch = 0;
  bool shared = false, saving = false, unavailable = false;
  Map<String, dynamic>? unconfirmed;
  bool get uncertain => unconfirmed != null;
  bool get locked => saving || uncertain || unavailable;
  ({String path, int version, bool linked})? destination;
  String? error;
  bool get active => mounted && actor.isNotEmpty && actor == widget.api.actorId;
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> _prepare({bool stale = false}) async {
    if (locked || !active) return;
    final ticket = ++epoch;
    final api = widget.api;
    setState(() {
      destination = null;
      error = stale
          ? 'Le impostazioni del diario sono cambiate. Ricontrollale prima di salvare.'
          : null;
    });
    try {
      final target = shared
          ? widget.workspace
          : (await api.post('/api/v1/personal-space', {
                  'expectedActorId': actor,
                }))['id']
                as String;
      if (!active || ticket != epoch) return;
      final path = '/api/v1/workspaces/${Uri.encodeComponent(target)}/diary';
      final data = await api.get('$path?entry=${Uri.encodeQueryComponent(id)}');
      if (!active || ticket != epoch) return;
      if (data['canWrite'] != true)
        throw const ApiError(403, 'WORKSPACE_ACCESS_DENIED');
      setState(
        () => destination = (
          path: path,
          version: data['version'] as int,
          linked: data['linked'] as bool,
        ),
      );
    } catch (e) {
      if (active && ticket == epoch) setState(() => error = groupIssue(e));
    }
  }

  Future<void> _confirmExit() async {
    if (!active ||
        saving ||
        !uncertain ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(uiText(ctx, 'Verifica salvataggio')),
        content: Text(
          uiText(
            ctx,
            'La nota potrebbe essere già salvata. Se esci, controlla il Diario prima di crearla di nuovo.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(uiText(ctx, 'Annulla')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(uiText(ctx, 'Chiudi comunque')),
          ),
        ],
      ),
    );
    if (leave == true &&
        active &&
        !saving &&
        uncertain &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  Future<void> _save() async {
    final target = destination;
    final note = unconfirmed?['body'] as String? ?? body.text.trim();
    if (!active ||
        unavailable ||
        target == null ||
        saving ||
        note.isEmpty ||
        note.length > 2000 ||
        (shared && !widget.canContribute))
      return;
    setState(() {
      saving = true;
      error = null;
    });
    final payload =
        unconfirmed ??
        {
          'action': 'create',
          'expectedActorId': actor,
          'id': id,
          'body': note,
          'expectedVersion': target.version,
          'sourceMessage': {
            'workspaceId': widget.workspace,
            'messageId': widget.message,
          },
        };
    try {
      final result = await widget.api.post(target.path, payload);
      if (result['id'] != id ||
          result['linked'] is! bool ||
          result['version'] is! int)
        throw const FormatException('Unexpected receipt');
      if (active && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, shared);
    } catch (e) {
      if (!active) return;
      setState(() {
        saving = false;
        if (e is ApiError && e.code == 'STATE_STALE') {
          unconfirmed = null;
        } else if (e is ApiError && e.code == 'MESSAGE_NOT_FOUND') {
          // A committed retry is acknowledged before the server checks the source.
          unconfirmed = null;
          unavailable = true;
          destination = null;
          error = 'Il messaggio originale non è più disponibile.';
        } else if (groupDenied(e)) {
          unavailable = true;
          destination = null;
          error = groupIssue(e);
        } else {
          unconfirmed = payload;
          error = 'Salvataggio da verificare. Riprova con la stessa nota.';
        }
      });
      if (e is ApiError && e.code == 'STATE_STALE') await _prepare(stale: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => uiText(context, key);
    return PopScope<Object?>(
      canPop: !active || (!saving && !uncertain),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !saving && uncertain) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !saving,
          title: Text(t('Salva nel Diario')),
        ),
        body: !active
            ? const SizedBox.shrink()
            : SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Text(
                      t(
                        'La nota conterrà un collegamento al messaggio. Il testo originale resta in chat.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (widget.canContribute)
                      DropdownButtonFormField<bool>(
                        initialValue: shared,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: t('Dove salvare la nota'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: false,
                            child: Text(t('Diario personale')),
                          ),
                          DropdownMenuItem(
                            value: true,
                            child: Text(t('Diario dello spazio')),
                          ),
                        ],
                        onChanged: locked
                            ? null
                            : (value) {
                                if (locked || value == null || shared == value)
                                  return;
                                shared = value;
                                _prepare();
                              },
                      ),
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        shared
                            ? uiText(
                                context,
                                'Tutti in «{0}» potranno leggere la nota.',
                                [widget.name],
                              )
                            : t('La nota è visibile solo a te.'),
                      ),
                    ),
                    if (destination?.linked == true)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          t(
                            'Questo diario è collegato. L’assistente potrà consultare anche la tua nota.',
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: body,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: 2000,
                      readOnly: locked,
                      decoration: InputDecoration(
                        labelText: t('Testo della nota'),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          t(error!),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (saving || (destination == null && error == null))
                      const LinearProgressIndicator(),
                    if (unavailable)
                      TextButton(
                        onPressed: () => Navigator.maybePop(context),
                        child: Text(t('Chiudi')),
                      )
                    else if (destination == null && error != null)
                      TextButton(
                        onPressed: () => _prepare(),
                        child: Text(t('Riprova')),
                      )
                    else
                      FilledButton(
                        onPressed:
                            saving ||
                                destination == null ||
                                body.text.trim().isEmpty ||
                                body.text.trim().length > 2000
                            ? null
                            : _save,
                        child: Text(
                          t(
                            saving
                                ? 'Salvataggio…'
                                : uncertain
                                ? 'Riprova'
                                : 'Salva nota',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
