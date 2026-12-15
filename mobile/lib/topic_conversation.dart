import 'ui_language.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'agenda_commands.dart' show agendaLocalZone;
import 'api.dart';
import 'assistant_settings.dart';
import 'assistant_settings_model.dart';
import 'chat_journal.dart';
import 'chat_mentions.dart';
import 'chat_recipient.dart';
import 'library_document_view.dart';
import 'workspace_assistant_connection.dart';
import 'workspace_governance.dart';

class TopicConversationPage extends StatefulWidget {
  const TopicConversationPage({
    super.key,
    required this.api,
    required this.workspaceId,
    required this.topicId,
    required this.vault,
  });
  final RimiamApi api;
  final String workspaceId, topicId;
  final DraftVault vault;
  @override
  State<TopicConversationPage> createState() => _TopicState();
}

class _TopicState extends State<TopicConversationPage>
    with WidgetsBindingObserver {
  late final group = GroupGovernance(
    widget.api,
    widget.workspaceId,
    direction: false,
    vault: widget.vault,
    journalName: 'topic-chat-${widget.topicId}',
  );
  final editor = TextEditingController();
  final focus = FocusNode();
  var connection = const WorkspaceAssistantConnection(null);
  var address = AssistantAddress('Emme');
  List<MentionPerson> recipients = const [];
  // Null follows typed addresses. An explicit Group always wins over a name.
  bool? ask;
  bool get addressed => address.matches(editor.text, recipients);
  bool get asking => ask ?? addressed;
  String? get documentPrompt => asking && group.journal.pending == null
      ? address.documentPrompt(editor.text)
      : null;
  List<GroupRecord> messages = [];
  GroupRecord? topic;
  int? older, through, draftVersion;
  int generation = 0;
  bool busy = false, paused = false;
  String? error, timeZone;
  bool get current =>
      mounted && !paused && group.admitted && group.actor == widget.api.actorId;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(readTimeZone());
    load();
  }

  Future<void> readTimeZone() async {
    try {
      final zone = await agendaLocalZone();
      if (mounted) timeZone = zone;
    } catch (_) {
      // Sending a conversation message does not require a device time zone.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    focus.dispose();
    editor.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!paused &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      setState(() {
        paused = true;
        generation++;
        group.suspend();
        messages = [];
        topic = null;
        editor.clear();
      });
    } else if (paused && state == AppLifecycleState.resumed) {
      paused = false;
      load();
    }
  }

  Future<void> readConnection(int gen) async {
    WorkspaceAssistantConnection next;
    try {
      final settings = await AssistantSettingsRepository(widget.api)
          .read(widget.workspaceId);
      next = WorkspaceAssistantConnection(settings);
    } catch (_) {
      next = const WorkspaceAssistantConnection(null, readFailed: true);
    }
    if (!current || generation != gen) return;
    setState(() {
      connection = next;
      address = AssistantAddress(next.settings?.name ?? 'Emme');
    });
  }

  Future<void> explainConnection() async {
    if (!current || connection.loading || busy) return;
    final gen = generation;
    final action = await connection.explain(context, asking: asking);
    if (!current || gen != generation) return;
    if (action == AssistantSetupAction.group) selectRecipient(false);
    if (action == AssistantSetupAction.settings) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AssistantSettingsScreen(
            api: widget.api,
            workspaceId: widget.workspaceId,
            workspaceName: group.snapshot['workspace']['name'] as String?,
          ),
        ),
      );
      if (current && generation == gen) await load();
    }
  }

  Future<void> load({bool previous = false}) async {
    final gen = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await group.load();
      if (!current || gen != generation) return;
      if (group.canWrite &&
          (!previous ||
              connection.loading ||
              group.snapshot['workspace']['assistant_settings_revision'] !=
                  connection.settings?.revision)) {
        connection = const WorkspaceAssistantConnection(null);
        unawaited(readConnection(gen));
      }
      final view = await widget.api.get('${group.path}/attention?limit=30');
      if (!current || gen != generation) return;
      final nextTopic = groupRows(view['workstreams'])
          .where((s) => s['id'] == widget.topicId)
          .firstOrNull;
      if (nextTopic == null) throw const ApiError(404, 'WORKSTREAM_NOT_FOUND');
      final tail = groupRows(group.snapshot['messages']).fold<int>(
        0,
        (n, s) => n > (s['sequence'] as int) ? n : s['sequence'] as int,
      );
      final query = Uri(
        queryParameters: {
          'limit': '30',
          'workstreamId': widget.topicId,
          'through': (previous ? through ?? tail : tail).toString(),
          if (previous && older != null) 'before': older.toString(),
        },
      );
      final page = await widget.api.get('${group.path}/history?${query.query}');
      if (!current || gen != generation) return;
      final items = groupRows(page['messages']);
      final merged =
          {
            for (final m in [...items, if (previous) ...messages]) m['id']: m,
          }.values.toList()..sort(
            (a, b) => (a['sequence'] as int).compareTo(b['sequence'] as int),
          );
      final stored = group.journal.draft;
      setState(() {
        topic = nextTopic;
        recipients = [
          for (final m in groupRows(group.snapshot['members']))
            if (m['active'] == true &&
                m['user_id'] != group.actor &&
                m['name'] is String)
              (id: m['user_id'] as String, name: m['name'] as String),
        ];
        messages = merged;
        through = page['through'] as int;
        older = page['hasMore'] == true ? page['nextBefore'] as int : null;
        draftVersion = stored?['version'] as int?;
        ask = stored?['ask'] as bool?;
        final text = stored?['text'] as String? ?? '';
        if (editor.text != text)
          editor.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
      });
    } catch (e) {
      if (mounted && gen == generation)
        setState(() {
          error = groupIssue(e);
          if (groupDenied(e)) {
            group.suspend();
            messages = [];
            topic = null;
            editor.clear();
          }
        });
    } finally {
      if (mounted && gen == generation) setState(() => busy = false);
    }
  }

  void selectRecipient(bool assistant) {
    if (!current || busy || group.journal.pending != null) return;
    unawaited(edit(editor.text, target: assistant));
    focus.requestFocus();
  }

  Future<void> edit(String text, {bool renew = false, bool? target}) async {
    if (!current || group.journal.pending != null || topic == null) return;
    final gen = generation;
    setState(() {
      ask = target ?? (text.isEmpty ? null : ask);
      draftVersion = text.isEmpty
          ? null
          : renew
          ? topic!['version'] as int
          : draftVersion ?? topic!['version'] as int;
    });
    group.journal.draft = text.isEmpty
        ? null
        : {'text': text, 'version': draftVersion, if (ask != null) 'ask': ask};
    try {
      await group.journal.store();
    } catch (e) {
      if (current && gen == generation)
        setState(() => error = 'Bozza non salvata sul dispositivo.');
    }
  }

  Future<void> submit() async {
    if (!current || busy || !group.canWrite || topic == null) return;
    final pending = group.journal.pending, gen = generation;
    final text = editor.text.trim();
    if (pending == null &&
        (topic!['state'] != 'active' ||
            text.isEmpty ||
            draftVersion != topic!['version']))
      return;
    if (pending == null && asking && !connection.ready) {
      await explainConnection();
      return;
    }
    final prompt = documentPrompt;
    final content = asking && !addressed ? '@Emme $text' : text;
    if (pending == null && content.length > 12000) {
      setState(() => error = 'Il messaggio supera i 12.000 caratteri.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (prompt != null) {
        focus.unfocus();
        final generated = await prepareChatDocument(
          context,
          api: widget.api,
          vault: widget.vault,
          workspace: widget.workspaceId,
          question: prompt,
        );
        if (generated &&
            current &&
            gen == generation &&
            editor.text.trim() == text) {
          editor.clear();
          await edit('');
        }
        return;
      }
      final command =
          pending?['command'] as GroupRecord? ??
          {
            'type': ask == false ? 'message.sendGroup' : 'message.send',
            'content': content,
            'workstreamFocus': {
              'workstreamId': widget.topicId,
              'version': draftVersion,
            },
            if (timeZone != null) 'clientTimeZone': timeZone,
          };
      if (!current || gen != generation) return;
      await group.send(command, fromEditor: true);
      if (current && gen == generation) {
        editor.clear();
        draftVersion = null;
        ask = null;
        await load();
      }
    } catch (e) {
      if (current && gen == generation) {
        setState(() => error = groupIssue(e));
      }
    } finally {
      if (mounted && gen == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = group.journal.pending != null;
    final stale = draftVersion != null && draftVersion != topic?['version'];
    final visibleHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).vertical;
    final short = visibleHeight < 320;
    final privateDocument = documentPrompt != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          topic?['title'] as String? ??
              uiText(context, 'Conversazione sull’argomento'),
        ),
        actions: [
          IconButton(
            tooltip: uiText(context, 'Aggiorna'),
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (error != null)
                    ListTile(
                      title: Text(uiText(context, error!)),
                      trailing: TextButton(
                        onPressed: busy ? null : load,
                        child: Text(uiText(context, 'Ricarica')),
                      ),
                    ),
                  if (current && older != null)
                    TextButton(
                      onPressed: busy ? null : () => load(previous: true),
                      child: Text(uiText(context, 'Messaggi precedenti')),
                    ),
                  if (current && topic != null && messages.isEmpty)
                    ListTile(
                      title: Text(
                        uiText(
                          context,
                          'Nessun messaggio in questo argomento.',
                        ),
                      ),
                    ),
                  if (current)
                    for (final m in messages)
                      ListTile(
                        title: Text(m['authorName'] as String),
                        subtitle: Text(
                          m['deleted'] == true
                              ? uiText(context, 'Messaggio eliminato')
                              : m['content'] as String,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.arrow_outward),
                          tooltip: uiText(context, 'Vai al messaggio'),
                          onPressed: () => Navigator.pop(context, m['id']),
                        ),
                      ),
                ],
              ),
            ),
            if (current &&
                topic != null &&
                group.canWrite &&
                (topic!['state'] == 'active' ||
                    pending ||
                    editor.text.isNotEmpty))
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (visibleHeight - kToolbarHeight - 10)
                      .clamp(0, 320)
                      .toDouble(),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!pending && (asking || addressed))
                        ChatRecipientNotice(
                          name: connection.settings?.name ?? 'Emme',
                          groupOnly: ask == false,
                          privateDocument: privateDocument,
                        ),
                      TextField(
                        controller: editor,
                        focusNode: focus,
                        readOnly:
                            busy || pending || topic!['state'] != 'active',
                        onChanged: edit,
                        maxLength: 12000,
                        maxLines: short ? 1 : 2,
                        minLines: 1,
                        decoration: InputDecoration(
                          labelText: uiText(context, 'Scrivi nell’argomento'),
                          counterText: '',
                        ),
                      ),
                      if (stale && !pending && topic!['state'] == 'active')
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => edit(editor.text, renew: true),
                          child: Text(
                            uiText(
                              context,
                              'Usa la versione {0} dell’argomento',
                              [topic!['version']],
                            ),
                          ),
                        ),
                      if (pending)
                        TextButton(
                          onPressed: busy ? null : submit,
                          child: Text(uiText(context, 'Verifica invio')),
                        )
                      else if (topic!['state'] == 'active')
                        Row(
                          children: [
                            Expanded(
                              child: ChatRecipientPicker(
                                connection: connection,
                                asking: asking,
                                enabled: !busy,
                                select: selectRecipient,
                                explainConnection: explainConnection,
                              ),
                            ),
                            if (privateDocument)
                              IconButton.filled(
                                tooltip: uiText(context, 'Prepara anteprima'),
                                icon: const Icon(Icons.description_outlined),
                                onPressed: busy || stale || connection.loading
                                    ? null
                                    : submit,
                              )
                            else
                              FilledButton(
                                onPressed:
                                    busy ||
                                        stale ||
                                        editor.text.trim().isEmpty ||
                                        (asking && connection.loading)
                                    ? null
                                    : submit,
                                child: Text(uiText(context, 'Invia')),
                              ),
                          ],
                        )
                      else
                        Text(
                          uiText(
                            context,
                            'Questo argomento è chiuso. La tua bozza resta sul dispositivo.',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
