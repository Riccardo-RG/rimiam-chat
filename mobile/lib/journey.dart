import 'ui_language.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'account_guide.dart';
import 'answer_recipients.dart';
import 'message_sources.dart';
import 'message_deletion.dart';
import 'chat_message_layout.dart';
import 'chat_viewport.dart';
import 'chat_reply.dart';
import 'diary.dart';
import 'message_diary.dart';
import 'message_search.dart';
import 'participant_profile.dart' show IdentityAvatar;
import 'workspace_handoff_review.dart';
import 'workspace_governance.dart';
import 'workspace_command_journal.dart';
import 'attachments.dart';
import 'attachment_preview.dart';
import 'studio_theme.dart';
import 'studio_appearance.dart';
import 'native_push.dart';
import 'legacy_mobile_data.dart';
import 'legacy_recovery.dart';
import 'chat_journal.dart';
import 'chat_mentions.dart';
import 'chat_recipient.dart';
import 'library_document_view.dart';
import 'chat_actions.dart';
import 'chat_sketch.dart';
import 'workspace_reading.dart';
import 'workspace_recap.dart';
import 'file_library.dart';
import 'assistant_settings.dart';
import 'assistant_settings_model.dart';
import 'workspace_assistant_connection.dart';
import 'assistant_request_feedback.dart';
import 'workspace_tasks.dart';
import 'workspace_chat_action_line.dart';
import 'workspace_people.dart';
import 'workspace_context.dart';
import 'workspace_direction.dart';
import 'workspace_activity.dart';
import 'workspace_integrations.dart';
import 'workspace_call.dart';
import 'workspace_feedback.dart';
import 'workspace_guide.dart';
import 'workspace_work.dart';
import 'workspace_presence.dart';
import 'workspace_tool_host.dart';
import 'workspace_voice.dart';
import 'agenda_commands.dart' show agendaLocalZone;

class WorkspaceJourney extends StatefulWidget {
  WorkspaceJourney({
    Key? key,
    required this.api,
    required this.workspaceId,
    required this.workspaceName,
    this.initialMessageId,
    this.continueGuide = false,
    this.vault = const DeviceDraftVault(),
  }) : super(key: key ?? ValueKey((api, api.actorId, workspaceId)));

  final RimiamApi api;
  final DraftVault vault;
  final String workspaceId;
  final String workspaceName;
  final String? initialMessageId;
  final bool continueGuide;

  @override
  State<WorkspaceJourney> createState() => _WorkspaceJourneyState();
}

class _Message {
  _Message(Map<String, dynamic> data, this.sources)
    : id = data['id'] as String,
      author = data['author_name'] as String,
      authorId = data['author_id'] as String?,
      fromEmme = data['actor_kind'] == 'miriam',
      human = data['actor_kind'] == 'human',
      deleted = data['deleted'] == true,
      quoteDeleted = data['quoteDeleted'] == true,
      quote = data['quoteMessageId'] as String?,
      reference = data['reference'] as GroupRecord?,
      operation = data['operationResult'] as GroupRecord?,
      purpose = data['purpose'] as String?,
      taskOffer = data['taskOffer'] as GroupRecord?,
      reminder = data['reminder'] as GroupRecord?,
      content = data['content'] as String,
      sequence = data['sequence'] as int,
      sentAt = DateTime.parse(data['created_at'] as String).toLocal();

  final String id, author, content;
  final bool fromEmme, human, deleted, quoteDeleted;
  final String? quote;
  final String? authorId;
  final String? purpose;
  final GroupRecord? reference, operation;
  final GroupRecord? taskOffer, reminder;
  final List<GroupRecord> sources;
  final int sequence;
  final DateTime sentAt;
}

class _WorkspaceJourneyState extends State<WorkspaceJourney>
    with WidgetsBindingObserver {
  late final String _actor;
  ChatJournal? _journal;
  late final _answerJournal = WorkspaceCommandJournal(
    widget.api,
    widget.vault,
    namespace: 'message-answer',
    collection: widget.workspaceId,
  );
  bool _answerBusy = false;
  Future<void>? _answerRecovery;
  final _editor = TextEditingController();
  final _focus = FocusNode();
  final _timeline = GlobalKey<WorkspaceReadingTimelineState>();
  final _tools = GlobalKey<WorkspaceToolHostState>();
  Map<String, dynamic>? _attention;
  List<String> _messageIds = const [];
  late final Timer _poll;
  Timer? _diaryConfirmation;
  bool? _savedInSpace;
  List<_Message> _messages = const [];
  Map<String, _Message> _byId = {};
  final _deleting = <String>{}, _removed = <String>{};
  bool _personal = false;
  List<MentionPerson> _people = const [];
  List<MentionPerson> _recipients = const [];
  Map<String, List<Map<String, dynamic>>> _filesByMessage = {};
  Set<String> _availableSources = {};
  Map<String, AssistantFailure> _failedRequests = {};
  Set<String> _voiceMessages = {};
  Map<String, List<GroupRecord>> _milestones = {};
  Map<String, List<GroupRecord>> _handoffs = {};
  String? _expandedStepsMessage;
  bool _milestonesFailed = false;
  int _milestoneRequest = 0;
  int? _revision;
  int _accessEpoch = 0;
  bool _canPost = false, _reading = false, _queued = false;
  bool _active = true;
  bool _searchOpen = false;
  final _chatSearch = GlobalKey();
  bool _canInvite = false, _openingActions = false;
  bool get _sending => _journal?.sending == true;
  String _loadProblem = '';
  var _connection = const WorkspaceAssistantConnection(null);
  int _settingsRead = 0;
  int? _settingsSnapshotRevision;
  String get _assistantName => _connection.settings?.name ?? 'Emme';
  var _assistantAddress = AssistantAddress('Emme');
  bool get _typedAssistant =>
      _assistantAddress.matches(_journal?.text ?? '', _recipients);
  bool get _asking =>
      _journal?.groupOnly == false &&
      (_journal!.askAssistant || _typedAssistant);
  String? get _documentPrompt {
    final journal = _journal;
    if (journal == null ||
        _personal ||
        !_asking ||
        journal.pending != null ||
        journal.quoteId != null ||
        journal.fileReference != null ||
        journal.files.isNotEmpty) {
      return null;
    }
    return _assistantAddress.documentPrompt(journal.text);
  }

  Set<String> _readingStates = {};
  String? _timeZone;
  bool _continuedGuide = false;
  GuideProgress? _chatGuide;
  Completer<GuideMove?>? _chatGuideResult;

  Future<GuideMove?> _guideChat(GuideProgress progress) {
    final result = Completer<GuideMove?>();
    setState(() {
      _chatGuide = progress;
      _chatGuideResult = result;
    });
    return result.future;
  }

  void _leaveGuideChat([GuideMove? move]) {
    final result = _chatGuideResult;
    if (result == null) return;
    setState(() {
      _chatGuide = null;
      _chatGuideResult = null;
    });
    result.complete(move);
  }

  late String _name;
  String? _requestedMessage;
  String get _path =>
      '/api/v1/workspaces/${Uri.encodeComponent(widget.workspaceId)}';

  @override
  void initState() {
    super.initState();
    _actor = widget.api.actorId;
    _name = widget.workspaceName;
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_active &&
          (_searchOpen ||
              ModalRoute.of(context)?.isCurrent == true ||
              _tools.currentState?.isShowing == true))
        unawaited(_refresh());
    });
    unawaited(_refresh(force: true));
    unawaited(_readConnection());
    unawaited(_readTimeZone());
  }

  Future<void> _readTimeZone() async {
    try {
      final zone = await agendaLocalZone();
      if (mounted) _timeZone = zone;
    } catch (_) {
      // The backend accepts ordinary messages without a known device zone.
    }
  }

  Future<void> _readConnection() async {
    final read = ++_settingsRead, epoch = _accessEpoch;
    bool current() =>
        mounted &&
        _active &&
        epoch == _accessEpoch &&
        read == _settingsRead &&
        widget.api.actorId == _actor;
    try {
      final settings = await AssistantSettingsRepository(widget.api)
          .read(widget.workspaceId);
      if (current()) {
        setState(() {
          _connection = WorkspaceAssistantConnection(settings);
          _assistantAddress = AssistantAddress(settings.name);
        });
      }
    } on Object {
      if (current())
        setState(
          () => _connection = const WorkspaceAssistantConnection(
            null,
            readFailed: true,
          ),
        );
    }
  }

  Future<void> _explainConnection() async {
    final epoch = _accessEpoch;
    if (!_sameVisit(epoch) || _connection.loading) return;
    final action = await _connection.explain(
      context,
      asking: _asking && _journal?.requiresSource == false,
    );
    if (!_sameVisit(epoch)) return;
    if (action == AssistantSetupAction.settings) await _openTool('assistant');
    if (action == AssistantSetupAction.group && _canPost) {
      _journal?.selectGroup();
      _focus.requestFocus();
    }
  }

  // Adding a quote would disable a private document preview and change the
  // next tap into a public send. Check both the menu and the swipe on release.
  bool get _canReply =>
      _active &&
      _canPost &&
      _journal?.ready == true &&
      _journal?.pending == null &&
      !_sending &&
      widget.api.actorId == _actor &&
      _documentPrompt == null;

  void _swipeReply(String id) {
    final message = _byId[id];
    if (!_canReply || message == null || _isDeleted(message)) return;
    if (_journal!.quoteFromSwipe(id)) _focus.requestFocus();
  }

  void _prepareReply(_Message message, bool ask) {
    if (!_canReply || _isDeleted(message)) return;
    if (ask && !_connection.ready) {
      unawaited(_explainConnection());
      return;
    }
    _journal!.quote(message.id, ask: ask, source: ask && message.human);
    _focus.requestFocus();
  }

  Future<void> _restoreAnswer() async {
    try {
      await _answerJournal.load();
      if (mounted && _answerJournal.pending != null) setState(() {});
    } catch (_) {
      _answerRecovery = null;
      rethrow;
    }
  }

  Future<void> _answer({String? messageId, bool acknowledge = false}) async {
    if (_answerBusy || _revision == null || !_active) return;
    final epoch = _accessEpoch;
    bool allowed() =>
        mounted &&
        _active &&
        _revision != null &&
        epoch == _accessEpoch &&
        widget.api.actorId == _actor;
    setState(() => _answerBusy = true);
    try {
      await (_answerRecovery ??= _restoreAnswer());
      if (!allowed()) return;
      final pending =
          _answerJournal.pending?['command'] as Map<String, dynamic>?;
      Map<String, dynamic> command;
      if (pending != null) {
        // A new selection never silently submits a different unfinished request.
        if (messageId != null) return;
        command = pending;
      } else if (messageId != null && _byId.containsKey(messageId)) {
        if (acknowledge) {
          if (!(_attention?['requestIds'] as List? ?? []).contains(messageId))
            return;
          command = {'type': 'conversation.answered', 'messageId': messageId};
        } else {
          if (!_canPost) return;
          final recipients = await chooseAnswerRecipients(context, _recipients);
          if (recipients == null || !allowed() || !_canPost) return;
          command = {
            'type': 'conversation.requestAnswer',
            'messageId': messageId,
            'recipients': recipients,
          };
        }
      } else {
        return;
      }
      await _answerJournal.send(
        widget.workspaceId,
        command,
        allowed: () =>
            allowed() &&
            (_canPost || command['type'] == 'conversation.answered'),
      );
      if (!allowed()) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(uiText(context, 'Registrato'))));
      await _refresh(force: true);
    } catch (_) {
      if (allowed()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(context, 'Verifica la richiesta prima di riprovare.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _answerBusy = false);
    }
  }

  void _editText(String next) {
    final journal = _journal!;
    final previous = journal.text;
    _updateDraft(next);
    if (previous.isEmpty &&
        next.startsWith('/') &&
        !RegExp(r'\s').hasMatch(next)) {
      unawaited(_openActions(typed: next));
    }
  }

  void _updateDraft(String text, {Map<String, String>? selected}) {
    final journal = _journal!;
    final wasAddressed = _typedAssistant;
    final wasDocument = _documentPrompt != null;
    journal.edit(
      text,
      selected: selected ?? retainedMentions(text, journal.mentions, _people),
    );
    if (wasAddressed != _typedAssistant ||
        wasDocument != (_documentPrompt != null)) {
      setState(() {});
    }
  }

  void _writeDraft(String text) {
    _editor.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _updateDraft(text);
  }

  bool _permittedAction(ComposerAction a) =>
      (a.needs != 'canInvite' || _canInvite) &&
      (a.needs != 'canContribute' || _canPost);

  Future<void> _openComposerMenu() async {
    final epoch = _accessEpoch;
    final journal = _journal!;
    final choice = await showAttachmentPicker(
      context,
      staging: journal.staging,
      files: journal.files,
      onChanged: _updateAttachments,
      workspaceActions: true,
    );
    if (!_sameVisit(epoch) || !_canPost || _journal != journal) return;
    if (choice == ComposerSheetAction.commands) await _openActions();
    if (choice == ComposerSheetAction.voice) await _openTool('voice');
  }

  Future<GuideMove?> _openActions({String? typed, GuideProgress? guide}) async {
    final journal = _journal;
    bool allowed() =>
        mounted &&
        widget.api.actorId == _actor &&
        _canPost &&
        journal != null &&
        identical(journal, _journal) &&
        journal.pending == null;
    if (_openingActions || !allowed()) return null;
    _openingActions = true;
    try {
      final all = await composerCatalog;
      if (!allowed()) return null;
      final actions = all.where(_permittedAction).toList();
      final invocation = typed == null ? null : _editor.text;
      if (invocation != null &&
          (invocation != '/' &&
              !actions.any(
                (a) => a.aliases.contains(invocation.toLowerCase()),
              )))
        return null;
      _focus.unfocus();
      final choice = await showComposerActions(
        context,
        actions: actions,
        assistant: _assistantName,
        typed: invocation?.substring(1),
        guide: guide,
      );
      if (!allowed()) return null;
      if (choice is GuideMove) return choice;
      if (choice is! ActionChoice) return null;
      final selected = choice;
      if (selected.literal case final text?) {
        _writeDraft(text);
        _focus.requestFocus();
        return null;
      }
      final id = selected.action!;
      if ((id == 'ask-emme' || id == 'analyze') && !_connection.ready) {
        await _explainConnection();
        return null;
      }
      if (invocation != null && _editor.text == invocation) _writeDraft('');
      if (id == 'ask-emme' || id == 'analyze') {
        if (journal!.fileReference == null)
          journal.quote(
            journal.quoteId,
            ask: true,
            source: journal.quoteSource,
          );
        if (id == 'analyze' &&
            !RegExp(
              r'^@Emme\b[\s,:]*(?:analizza|analyze)\s*:',
              caseSensitive: false,
            ).hasMatch(_editor.text)) {
          final prompt = _editor.text.replaceFirst(
            RegExp(r'^@Emme(?:\s*[:,]\s*|\s+|$)', caseSensitive: false),
            '',
          );
          _writeDraft('@Emme analizza: $prompt');
        }
        _focus.requestFocus();
      } else if (id == 'sketch') {
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => ChatSketchPage(journal: journal!, allowed: allowed),
          ),
        );
      } else {
        await _openTool(id == 'work' ? 'tasks' : id);
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(context, 'Impossibile aprire questa azione. Riprova.'),
            ),
          ),
        );
    } finally {
      _openingActions = false;
    }
    return null;
  }

  void _chooseMention(MentionPerson person) {
    final journal = _journal;
    final current = _editor.value;
    final token = mentionQuery(current);
    final next = insertMention(current, person.name);
    if (!_canPost ||
        journal == null ||
        journal.pending != null ||
        next == null ||
        token == null)
      return;
    final otherText = current.text.replaceRange(
      token.start,
      current.selection.end,
      ' ',
    );
    final selected = retainedMentions(otherText, journal.mentions, _people)
      ..[person.id] = person.name;
    if (selected.length > 40) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            uiText(context, 'Puoi scegliere fino a 40 persone per messaggio.'),
          ),
        ),
      );
      return;
    }
    _editor.value = next;
    _updateDraft(next.text, selected: selected);
    _focus.requestFocus();
  }

  Future<void> _guide() async {
    final epoch = _accessEpoch;
    if (_canPost && _journal?.ready != true) await _openJournal();
    if (!_sameVisit(epoch)) return;
    final stops = workspaceGuideStops(
      fromHome: widget.continueGuide,
      commands:
          _canPost && _journal?.ready == true && _journal?.pending == null,
    );
    var index = stops.indexOf(GuideStop.chat);
    while (_sameVisit(epoch)) {
      final progress = (stops: stops, index: index);
      final result = switch (stops[index]) {
        GuideStop.chat => await _guideChat(progress),
        GuideStop.commands => await _openActions(guide: progress),
        GuideStop.tools => await _openTool('goal', guide: progress),
        GuideStop.shared => await _openTool('documents', guide: progress),
        GuideStop.model => await _openTool('assistant', guide: progress),
        _ => null,
      };
      if (!_sameVisit(epoch) || result is! GuideMove) return;
      index += result == GuideMove.next ? 1 : -1;
      if (index >= 0 && stops[index] == GuideStop.home) {
        Navigator.of(context).pop(GuideMove.previous);
        return;
      }
    }
  }

  Future<void> _openCollection() => _openTool('documents');

  bool _sameVisit(int epoch) =>
      mounted &&
      _active &&
      epoch == _accessEpoch &&
      _revision != null &&
      _actor == widget.api.actorId;

  Future<void> _readMessageHandoffs(String messageId) async {
    final epoch = _accessEpoch, revision = _revision;
    try {
      final response = await widget.api.get(
        '$_path/handoffs?sourceId=${Uri.encodeQueryComponent(messageId)}',
      );
      if (!_sameVisit(epoch) || revision != _revision) return;
      final items = groupRows(response['handoffs'])
          .where((row) => row['sourceMessageId'] == messageId)
          .toList();
      setState(() {
        _handoffs[messageId] = items;
        if (items.length > 1) _expandedStepsMessage = messageId;
      });
      if (items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(context, 'Nessun passo proposto per questo messaggio.'),
            ),
          ),
        );
      } else if (items.length == 1) {
        await _reviewHandoff(items.single);
      } else {
        _timeline.currentState?.showMessage(messageId);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(context, 'Passi disponibili sotto il messaggio.'),
            ),
          ),
        );
      }
    } catch (error) {
      if (!_sameVisit(epoch)) return;
      if (groupDenied(error)) {
        await _refresh(force: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(
                context,
                'Impossibile caricare i passi proposti. Riprova.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _reviewHandoff(GroupRecord handoff) async {
    final epoch = _accessEpoch;
    if (!_sameVisit(epoch)) return;
    _focus.unfocus();
    final next = await Navigator.push<GroupRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkspaceHandoffReview(
          api: widget.api,
          vault: widget.vault,
          workspaceId: widget.workspaceId,
          workspaceName: _name,
          handoff: handoff,
        ),
      ),
    );
    if (!_sameVisit(epoch)) return;
    if (next?['kind'] is String && next?['id'] is String) {
      await _showReference(next!);
    } else if (next?['destination'] case final String target) {
      await _openTool(
        target == 'direction' ? 'goal' : target,
        proposalId: next?['preparedId'] as String?,
        taskId: next?['taskId'] as String?,
      );
    } else {
      await _refresh(force: true);
    }
  }

  Future<void> _showReference(GroupRecord ref) async {
    if (!_active || _revision == null || widget.api.actorId != _actor) return;
    if (ref['kind'] == 'source' && _byId.containsKey(ref['id'])) {
      _timeline.currentState?.showMessage(ref['id'] as String);
      return;
    }
    final group = GroupGovernance(
      widget.api,
      widget.workspaceId,
      direction: false,
      referencesOnly: true,
    );
    _focus.unfocus();
    final target = await openGroupReference(context, group, ref);
    if (!mounted || !_active || widget.api.actorId != _actor) return;
    if (target != null) _requestedMessage = target;
    await _refresh(force: true);
  }

  Future<Object?> _openTool(
    String name, {
    String? messageId,
    String? workId,
    int? completion,
    String? proposalId,
    String? taskId,
    String? topicId,
    GuideProgress? guide,
  }) async {
    _focus.unfocus();
    final api = widget.api,
        workspace = widget.workspaceId,
        vault = widget.vault;
    final guideActions = name == 'guide'
        ? (await composerCatalog).where(_permittedAction).toList()
        : null;
    if (!mounted || api.actorId != _actor) return null;
    final page = switch (name) {
      'diary' => DiaryPage(api: api, workspaceId: workspace),
      'research' => ResearchScreen(
        api: api,
        workspaceId: workspace,
        workspaceName: _name,
        vault: vault,
      ),
      'analyses' => WorkspaceWorkScreen(
        api: api,
        workspaceId: workspace,
        workspaceName: _name,
        vault: vault,
        initialWorkId: workId,
        completion: completion,
      ),
      'recap' => WorkspaceRecapScreen(
        api: api,
        vault: vault,
        workspaceId: workspace,
        anchorId: messageId!,
      ),
      'feedback' => WorkspaceFeedbackPage(
        api: api,
        workspaceId: workspace,
        vault: vault,
        messageId: messageId,
      ),
      'guide' => WorkspaceGuide(
        actions: guideActions!,
        assistant: _assistantName,
      ),
      'documents' || 'upload' => FileLibrary(
        api: api,
        vault: vault,
        workspaceId: workspace,
        workspaceName: _name,
        openUpload: name == 'upload',
      ),
      'context' => WorkspaceContextScreen(
        api: api,
        vault: vault,
        workspaceId: workspace,
        workspaceName: _name,
      ),
      'goal' => WorkspaceDirectionScreen(
        api: api,
        vault: vault,
        workspaceId: workspace,
        workspaceName: _name,
        proposalId: proposalId,
      ),
      'people' || 'invite' => WorkspacePeoplePage(
        api: api,
        vault: vault,
        workspace: workspace,
        inviteOnOpen: name == 'invite',
      ),
      'tasks' || 'new-task' => WorkspaceTasksPage(
        api: api,
        vault: vault,
        workspace: workspace,
        canWrite: _canPost,
        createOnOpen: name == 'new-task',
        initialTaskId: taskId,
        proposalId: proposalId,
      ),
      'assistant' => AssistantSettingsScreen(
        api: api,
        workspaceId: workspace,
        workspaceName: _name,
      ),
      'notifications' => NativePushSettings(api: api, workspaceId: workspace),
      'voice' => WorkspaceVoicePage(
        api: api,
        workspace: workspace,
        vault: vault,
        canWrite: _canPost,
        messageId: messageId,
      ),
      'call' => WorkspaceCallPage(
        api: api,
        workspace: workspace,
        vault: vault,
        canWrite: _canPost,
      ),
      'activity' || 'questions' => WorkspaceActivityScreen(
        api: api,
        vault: vault,
        workspaceId: workspace,
        workspaceName: _name,
        questions: name == 'questions',
        initialQuestionSourceId: name == 'questions' ? messageId : null,
        initialTopicId: name == 'activity' ? topicId : null,
      ),
      'calendar' => WorkspaceCalendarScreen(
        api: api,
        workspaceId: workspace,
        workspaceName: _name,
        vault: vault,
      ),
      'email' => WorkspaceEmailScreen(
        api: api,
        workspaceId: workspace,
        workspaceName: _name,
        vault: vault,
      ),
      _ => throw ArgumentError.value(name),
    };
    final result = await _tools.currentState?.open(
      guide == null ? page : GuidedPage(progress: guide, child: page),
    );
    if (!mounted || api.actorId != _actor) return null;
    if ((name == 'people' || name == 'invite') && result == true) {
      Navigator.pop(context);
      return null;
    }
    if (name == 'assistant') await _readConnection();
    if (result is GuideMove) return result;
    if (result is String) {
      if (_byId.containsKey(result)) {
        _timeline.currentState?.showMessage(result);
      } else {
        _requestedMessage = result;
      }
    }
    await _refresh(force: true);
    if (result case (
      sourceId: final String sourceId,
      filename: final String filename,
    )) {
      _prepareFileQuestion(sourceId, filename);
    }
    return null;
  }

  void _prepareFileQuestion(String sourceId, String filename) {
    if (!_sameVisit(_accessEpoch) || !_canPost || _journal?.ready != true)
      return;
    if (!_connection.ready) {
      unawaited(_explainConnection());
      return;
    }
    final journal = _journal!;
    if (!_availableSources.contains(sourceId) || journal.pending != null) {
      final reason = journal.pending != null
          ? 'Verifica prima l’invio precedente.'
          : 'Questo file non è più disponibile.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(uiText(context, reason))));
      return;
    }
    journal.askAboutFile((sourceId: sourceId, filename: filename));
    _focus.requestFocus();
  }

  Future<void> _openMember(String id) async {
    _focus.unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => MemberProfilePage(
          api: widget.api,
          workspace: widget.workspaceId,
          member: id,
        ),
      ),
    );
    if (mounted && widget.api.actorId == _actor) await _refresh(force: true);
  }

  void _unobserveJournal() {
    _journal?.removeListener(_journalChanged);
    _journal = null;
    _editor.clear();
    _people = const [];
    _recipients = const [];
  }

  Future<void> _openJournal() async {
    if (!mounted || !_canPost || widget.api.actorId != _actor) return;
    if (_journal == null) {
      _journal = ChatJournal.forSession(
        widget.api,
        actor: _actor,
        workspace: widget.workspaceId,
        vault: widget.vault,
      );
      _journal!.addListener(_journalChanged);
    }
    try {
      await _journal!.open();
    } catch (_) {
      /* The secure storage alert offers a retry. */
    }
    _journalChanged();
  }

  void _journalChanged() {
    final journal = _journal;
    if (!mounted ||
        !_canPost ||
        widget.api.actorId != _actor ||
        journal == null)
      return;
    if (journal.ready && _editor.text != journal.text) {
      _editor.value = TextEditingValue(
        text: journal.text,
        selection: TextSelection.collapsed(offset: journal.text.length),
      );
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      unawaited(_readTimeZone());
      unawaited(_readConnection());
      unawaited(_refresh(force: true));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _accessEpoch++;
      _leaveGuideChat();
      setState(() {
        _canPost = false;
        _connection = const WorkspaceAssistantConnection(null);
        _revision = null;
        _messages = const [];
        _byId = {};
        _unobserveJournal();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _chatGuideResult?.complete(null);
    _poll.cancel();
    _diaryConfirmation?.cancel();
    _journal?.removeListener(_journalChanged);
    _editor.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool force = false}) async {
    if (!_active) return;
    if (_reading) {
      if (force) _queued = true;
      return;
    }
    _reading = true;
    final epoch = _accessEpoch;
    try {
      if (widget.api.actorId != _actor)
        throw const ApiError(401, 'SESSION_CHANGED');
      if (!force && _revision != null) {
        final change = await widget.api.get(
          '$_path/changes?after=$_revision&limit=1',
        );
        if (!mounted) return;
        if (change['headRevision'] == _revision) {
          if (_loadProblem.isNotEmpty) setState(() => _loadProblem = '');
          return;
        }
      }
      final state = await widget.api.get('$_path/workspace');
      if (!mounted || epoch != _accessEpoch) return;
      final workspace = state['workspace'] as Map<String, dynamic>;
      if (workspace['id'] != widget.workspaceId)
        throw const FormatException('Spazio inatteso');
      final members = (state['members'] as List).cast<Map<String, dynamic>>();
      if (widget.api.actorId != _actor ||
          !members.any((m) => m['user_id'] == _actor && m['active'] == true))
        throw const ApiError(403, 'WORKSPACE_ACCESS_REQUIRED');
      final rawMessages = (state['messages'] as List)
          .cast<Map<String, dynamic>>();
      final fileRows = <String, List<Map<String, dynamic>>>{};
      final availableSources = <String>{};
      final sources = (state['sources'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      final sourceIndex = {for (final f in sources) f['id'] as String: f};
      final messageIndex = {for (final m in rawMessages) m['id'] as String: m};
      final messages = [
        for (final m in rawMessages)
          _Message(m, messageSources(m, messageIndex, sourceIndex)),
      ]..sort((a, b) => a.sequence.compareTo(b.sequence));
      final voiceMessages = <String>{};
      for (final f in sources) {
        final id = f['shared_message_id'];
        final voiceId = f['voice_message_id'];
        if (f['withdrawn'] != true && voiceId is String) {
          voiceMessages.add(voiceId);
        }
        if (f['withdrawn'] != true && f['id'] is String)
          availableSources.add(f['id'] as String);
        if (id is String) (fileRows[id] ??= []).add(f);
      }
      for (final entries in fileRows.values) {
        entries.sort(
          (a, b) => (a['attachment_position'] as int).compareTo(
            b['attachment_position'] as int,
          ),
        );
      }
      final milestonesChanged = _revision != workspace['revision'];
      final settingsRevision = workspace['assistant_settings_revision'] as int?;
      if (_settingsSnapshotRevision != null &&
          settingsRevision != _settingsSnapshotRevision &&
          settingsRevision != _connection.settings?.revision) {
        unawaited(_readConnection());
      }
      _settingsSnapshotRevision = settingsRevision;
      final handoffs = <String, List<GroupRecord>>{};
      for (final item in groupRows(state['handoffs'])) {
        final anchor = item['sourceMessageId'];
        if (anchor is String) (handoffs[anchor] ??= []).add(item);
      }
      setState(() {
        _handoffs = handoffs;
        _filesByMessage = fileRows;
        _availableSources = availableSources;
        _voiceMessages = voiceMessages;
        _canInvite = (state['access'] as List? ?? []).any(
          (r) =>
              r['active'] == true &&
              r['holder_id'] == _actor &&
              r['invitations'] == true,
        );
        final interpretations = (state['interpretations'] as List? ?? const [])
            .cast<Map<String, dynamic>>();
        _readingStates = interpretations
            .map((r) => r['status'])
            .whereType<String>()
            .toSet();
        _failedRequests = explicitFailures(rawMessages, interpretations);
        _recipients = [
          for (final m in members)
            if (m['active'] == true &&
                m['user_id'] != _actor &&
                m['name'] is String &&
                (m['name'] as String).trim().isNotEmpty)
              (id: m['user_id'] as String, name: (m['name'] as String).trim()),
        ];
        _people = _recipients
            .where((p) => p.name.toLowerCase() != 'emme')
            .toList();
        _name = workspace['name'] as String;
        _personal = workspace['personal'] == true;
        _revision = workspace['revision'] as int;
        _canPost = members.any(
          (m) =>
              m['user_id'] == widget.api.actorId &&
              m['active'] == true &&
              m['contributes'] == true,
        );
        _messages = messages;
        _byId = {for (final m in messages) m.id: m};
        _messageIds = messages.map((m) => m.id).toList();
        _attention = state['reading'] as Map<String, dynamic>?;
        _loadProblem = '';
      });
      if (milestonesChanged) unawaited(_readMilestones());
      // Older installations only expose voice associations in the dedicated view.
      if (sources.isNotEmpty &&
          !sources.first.containsKey('voice_message_id') &&
          rawMessages.any(
            (m) =>
                m['content'] == 'Messaggio vocale' ||
                m['content'] == 'Messaggio vocale a Emme',
          )) {
        unawaited(_readVoiceMessages(epoch, workspace['revision'] as int));
      }
      if (_answerRecovery == null &&
          (_canPost || (_attention?['requestIds'] as List? ?? []).isNotEmpty)) {
        final recovery = _answerRecovery = _restoreAnswer();
        unawaited(recovery.catchError((Object _) {}));
      }
      final target = _requestedMessage;
      if (target != null) {
        _requestedMessage = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.api.actorId != _actor) return;
          if (_byId.containsKey(target)) {
            _timeline.currentState?.showMessage(target);
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  uiText(context, 'Il messaggio originale non è disponibile.'),
                ),
              ),
            );
          }
        });
      }
      if (_canPost) {
        await _openJournal();
      } else {
        _unobserveJournal();
      }
    } catch (error) {
      if (!mounted) return;
      final denied =
          error is ApiError && (error.status == 401 || error.status == 403);
      if (denied) _leaveGuideChat();
      setState(() {
        _loadProblem = denied
            ? 'Accedi di nuovo o verifica l’accesso allo spazio.'
            : 'Impossibile aggiornare la conversazione.';
        if (denied) {
          _unobserveJournal();
          _messages = const [];
          _byId = {};
          _name = widget.workspaceName;
          _canPost = false;
          _revision = null;
        }
      });
    } finally {
      _reading = false;
      if (mounted && _queued) {
        _queued = false;
        unawaited(_refresh(force: true));
      }
    }
  }

  Future<void> _updateAttachments(List<StagedAttachment> next) async {
    final api = widget.api;
    final fresh = await api.get('$_path/workspace');
    if (!mounted ||
        api.actorId != _actor ||
        fresh['workspace']['id'] != widget.workspaceId ||
        !(fresh['members'] as List).any(
          (m) =>
              m['user_id'] == _actor &&
              m['active'] == true &&
              m['contributes'] == true,
        ))
      throw const AttachmentProblem('Accesso allo spazio da verificare.');
    final j = _journal ?? ChatJournal.cached(api, _actor, widget.workspaceId);
    if (j == null)
      throw const AttachmentProblem('Riapri lo spazio per allegare.');
    await j.replaceFiles(next);
  }

  Future<void> _send() async {
    final journal = _journal;
    if (!_canPost || journal == null || journal.sending) return;
    if (journal.pending == null && _quotedDeleted(journal.quoteId)) return;
    if (journal.pending == null && _asking && !_connection.ready) {
      await _explainConnection();
      return;
    }
    final documentPrompt = _documentPrompt;
    if (documentPrompt != null) {
      final epoch = _accessEpoch;
      if (!_sameVisit(epoch) || ModalRoute.of(context)?.isCurrent != true)
        return;
      final original = journal.text;
      _focus.unfocus();
      final generated = await prepareChatDocument(
        context,
        api: widget.api,
        vault: widget.vault,
        workspace: widget.workspaceId,
        question: documentPrompt,
      );
      if (!_sameVisit(epoch)) return;
      if (generated &&
          _canPost &&
          identical(journal, _journal) &&
          journal.text == original &&
          _documentPrompt == documentPrompt) {
        _writeDraft('');
        journal.quote(null);
      }
      await _refresh(force: true);
      return;
    }
    try {
      final feedback = RegExp(
        r'^/feedback(?:\s+|$)',
        caseSensitive: false,
      ).firstMatch(journal.text.trimLeft());
      if (feedback != null &&
          !_asking &&
          !journal.groupOnly &&
          journal.fileReference == null &&
          journal.files.isEmpty &&
          journal.pending == null) {
        final original = journal.text;
        final quote = journal.quoteId;
        final initial = original.trimLeft().substring(feedback.end).trim();
        if (initial.length > 6000) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                uiText(
                  context,
                  'Il feedback può contenere fino a 6000 caratteri.',
                ),
              ),
            ),
          );
          return;
        }
        final result = await Navigator.push<Object?>(
          context,
          MaterialPageRoute(
            builder: (_) => WorkspaceFeedbackPage(
              api: widget.api,
              workspaceId: widget.workspaceId,
              vault: widget.vault,
              initialText: initial,
              messageId: quote,
              fromComposer: true,
            ),
          ),
        );
        if (mounted &&
            widget.api.actorId == _actor &&
            identical(_journal, journal) &&
            result == true &&
            journal.text == original &&
            journal.quoteId == quote) {
          _writeDraft('');
          journal.quote(null);
        }
        if (result is String && mounted && widget.api.actorId == _actor) {
          if (_byId.containsKey(result)) {
            _timeline.currentState?.showMessage(result);
          } else {
            _requestedMessage = result;
            await _refresh(force: true);
          }
        }
        return;
      }
      await journal.submit(
        widget.api,
        timeZone: _timeZone,
        assistantAddressed: _typedAssistant,
        mayPost: () =>
            mounted &&
            _canPost &&
            widget.api.actorId == _actor &&
            identical(_journal, journal),
      );
      if (!mounted || !_canPost || journal.pending != null) return;
      await _refresh(force: true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _timeline.currentState?.showLatest(),
      );
    } catch (error) {
      if (!mounted) return;
      if (error is ApiError && (error.status == 401 || error.status == 403)) {
        _leaveGuideChat();
        setState(() {
          _canPost = false;
          _revision = null;
          _messages = const [];
          _loadProblem = 'Accedi di nuovo o verifica l’accesso allo spazio.';
          _unobserveJournal();
        });
        unawaited(_refresh(force: true));
      }
      // The durable command remains available through the explicit retry action.
    }
  }

  Future<void> _readMilestones() async {
    final request = ++_milestoneRequest,
        epoch = _accessEpoch,
        revision = _revision;
    bool current() =>
        mounted &&
        _active &&
        _accessEpoch == epoch &&
        _revision == revision &&
        widget.api.actorId == _actor &&
        request == _milestoneRequest;
    if (revision == null || _messages.isEmpty) {
      if (current())
        setState(() {
          _milestones = {};
          _milestonesFailed = false;
        });
      return;
    }
    final bounds = Uri(
      queryParameters: {'first': _messages.first.id, 'last': _messages.last.id},
    );
    try {
      final response = await widget.api.get(
        '$_path/milestones?${bounds.query}',
      );
      if (!current()) return;
      final items = <String, List<GroupRecord>>{};
      for (final item in groupRows(response['items'])) {
        final anchor = item['anchor'];
        if (anchor is String && _byId.containsKey(anchor)) {
          (items[anchor] ??= []).add(item);
        }
      }
      setState(() {
        _milestones = items;
        _milestonesFailed = false;
      });
    } catch (_) {
      if (current())
        setState(() {
          _milestones = {};
          _milestonesFailed = true;
        });
    }
  }

  Widget _signature(_Message item, bool compact, Map<String, dynamic> photos) {
    final colors = Theme.of(context).colorScheme;
    final authorId = item.authorId;
    final onProfile = item.human && authorId != null
        ? () => _openMember(authorId)
        : null;
    return Row(
      children: [
        if (item.fromEmme)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Image.asset(
              'assets/brand.png',
              width: 18,
              height: 18,
              excludeFromSemantics: true,
            ),
          ),
        Expanded(
          child: ChatAuthor(
            name: item.author,
            color: item.fromEmme ? colors.secondary : colors.onSurface,
            onProfile: onProfile,
            avatar: !compact && onProfile != null
                ? IdentityAvatar(
                    api: widget.api,
                    workspace: widget.workspaceId,
                    person: authorId,
                    name: item.author,
                    photo: photos[authorId] as GroupRecord?,
                    radius: 14,
                  )
                : null,
          ),
        ),
        if (!compact)
          Text(
            MaterialLocalizations.of(context)
                .formatTimeOfDay(TimeOfDay.fromDateTime(item.sentAt)),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
  }

  bool _isDeleted(_Message m) => m.deleted || _removed.contains(m.id);
  bool _quotedDeleted(String? id) {
    final target = _byId[id];
    return target != null && _isDeleted(target);
  }

  bool _mayDelete(_Message m) =>
      !_personal &&
      m.human &&
      m.authorId == _actor &&
      m.purpose == 'conversation' &&
      !_isDeleted(m);

  Future<void> _deleteMessage(_Message item) async {
    final epoch = _accessEpoch;
    if (!_sameVisit(epoch) || !_mayDelete(item) || !_deleting.add(item.id))
      return;
    try {
      final confirm = await confirmMessageDeletion(
        context,
        conversation: _name,
        direct: false,
        hasAttachments: (_filesByMessage[item.id] ?? []).any(
          (f) => f['withdrawn'] != true,
        ),
      );
      final current = _byId[item.id];
      if (!confirm ||
          !_sameVisit(epoch) ||
          current == null ||
          !_mayDelete(current))
        return;
      final commandId = widget.api.newId();
      final receipt = await widget.api.post('$_path/commands', {
        'expectedActorId': _actor,
        'commandId': commandId,
        'command': {
          'type': 'message.delete',
          'messageId': item.id,
          'confirmed': true,
        },
      });
      if (receipt['status'] != 'committed' ||
          receipt['commandId'] != commandId) {
        throw const FormatException('Ricevuta non riconosciuta');
      }
      if (_sameVisit(epoch)) setState(() => _removed.add(item.id));
    } catch (_) {
      if (_sameVisit(epoch)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(
                context,
                'Impossibile verificare l’eliminazione. Controlla la chat e riprova.',
              ),
            ),
          ),
        );
      }
    } finally {
      _deleting.remove(item.id);
    }
    if (_sameVisit(epoch)) await _refresh(force: true);
  }

  Future<void> _saveMessage(_Message item) async {
    final visit = _accessEpoch;
    if (!_sameVisit(visit) || _personal || _isDeleted(item)) return;
    final result = await _tools.currentState?.open(
      MessageDiaryPage(
        api: widget.api,
        workspace: widget.workspaceId,
        name: _name,
        message: item.id,
        canContribute: _canPost,
      ),
    );
    if (!_sameVisit(visit) || result is! bool) return;
    // A bottom snackbar would intercept the next tap on Send or Attach.
    _diaryConfirmation?.cancel();
    setState(() => _savedInSpace = result);
    _diaryConfirmation = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _savedInSpace = null);
    });
  }

  Widget _messageMenu(_Message item) => IconButton(
    key: ValueKey('message-actions-${item.id}'),
    tooltip: uiText(context, 'Azioni sul messaggio di {0}', [item.author]),
    icon: const Icon(Icons.more_horiz, size: 20),
    onPressed: () => _messageActions(item),
  );

  Future<void> _messageActions(_Message item) async {
    final epoch = _accessEpoch;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        Widget option(
          String value,
          String label,
          IconData icon, {
          bool enabled = true,
          bool destructive = false,
          bool assistant = false,
        }) => ListTile(
          enabled: enabled,
          minTileHeight: 48,
          textColor: destructive ? colors.error : null,
          iconColor: destructive ? colors.error : colors.onSurfaceVariant,
          onTap: () => Navigator.pop(context, value),
          leading: assistant
              ? Image.asset(
                  'assets/brand.png',
                  width: 23,
                  height: 23,
                  excludeFromSemantics: true,
                )
              : Icon(icon, size: 22),
          title: Text(label),
        );
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_canPost) ...[
                  option(
                    'reply',
                    uiText(context, 'Rispondi'),
                    Icons.reply_rounded,
                    enabled: _canReply,
                  ),
                  option(
                    'ask',
                    uiText(
                      context,
                      _connection.ready ? 'Coinvolgi {0}' : _connection.label,
                      [_assistantName],
                    ),
                    Icons.auto_awesome_outlined,
                    assistant: _connection.ready,
                    enabled: !_connection.loading && _canReply,
                  ),
                  const Divider(indent: 16, endIndent: 16),
                ],
                if (!_personal && !_isDeleted(item))
                  option(
                    'save-diary',
                    uiText(context, 'Salva nel Diario'),
                    Icons.menu_book_outlined,
                  ),
                if (_canPost && _recipients.isNotEmpty)
                  option(
                    'request',
                    uiText(context, 'Richiedi una risposta'),
                    Icons.mark_chat_unread_outlined,
                    enabled: !_answerBusy && _answerJournal.pending == null,
                  ),
                if ((_attention?['requestIds'] as List? ?? []).contains(
                  item.id,
                ))
                  option(
                    'answered',
                    uiText(context, 'Già risposto'),
                    Icons.done_rounded,
                    enabled: !_answerBusy && _answerJournal.pending == null,
                  ),
                if (_canPost)
                  option(
                    'question',
                    uiText(context, 'Apri una domanda'),
                    Icons.help_outline,
                  ),
                option(
                  'handoffs',
                  uiText(context, 'Passi proposti'),
                  Icons.format_list_bulleted,
                ),
                if (_canPost)
                  option(
                    'feedback',
                    uiText(context, 'Feedback'),
                    Icons.feedback_outlined,
                  ),
                if (_mayDelete(item)) ...[
                  const Divider(indent: 16, endIndent: 16),
                  option(
                    'delete',
                    uiText(context, 'Elimina per tutti'),
                    Icons.delete_outline_rounded,
                    enabled: !_deleting.contains(item.id),
                    destructive: true,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    final latest = _byId[item.id];
    if (action == null ||
        !_sameVisit(epoch) ||
        latest == null ||
        _isDeleted(latest))
      return;
    if (action == 'save-diary') {
      await _saveMessage(latest);
    } else if (action == 'delete') {
      if (_mayDelete(latest)) await _deleteMessage(latest);
    } else if (action == 'question') {
      await _openTool('questions', messageId: latest.id);
    } else if (action == 'handoffs') {
      await _readMessageHandoffs(latest.id);
    } else if (action == 'feedback') {
      await _openTool('feedback', messageId: latest.id);
    } else if (action == 'ask' || action == 'reply') {
      _prepareReply(latest, action == 'ask');
    } else {
      await _answer(messageId: latest.id, acknowledge: action == 'answered');
    }
  }

  void _openMilestone(GroupRecord item) {
    final id = item['objectId'] as String;
    if (item['kind'] == 'decision') {
      _showReference({'kind': 'commitment', 'id': id, 'version': 1});
    } else if (item['kind'] == 'completed') {
      _openTool(
        'analyses',
        workId: id,
        completion: item['completionRevision'] as int?,
      );
    }
  }

  Future<void> _readVoiceMessages(int epoch, int revision) async {
    try {
      final index = await widget.api.get('$_path/voice');
      if (!mounted ||
          _accessEpoch != epoch ||
          _revision != revision ||
          widget.api.actorId != _actor)
        return;
      final ids = {
        for (final voice in index['messages'] as List)
          if (voice['messageId'] is String) voice['messageId'] as String,
      };
      setState(() => _voiceMessages = ids);
    } catch (_) {
      if (mounted &&
          _accessEpoch == epoch &&
          _revision == revision &&
          _voiceMessages.isNotEmpty) {
        setState(() => _voiceMessages = {});
      }
    }
  }

  void _selectRecipient(bool assistant) {
    final journal = _journal!;
    if (!assistant) {
      journal.selectGroup();
    } else if (!journal.askAssistant) {
      journal.quote(journal.quoteId, ask: true, source: journal.quoteSource);
    }
    _focus.requestFocus();
  }

  Widget _composerActions({
    required ChatJournal journal,
    required double visibleHeight,
    required bool asking,
    required bool privateDocument,
    required bool referencesAvailable,
  }) {
    final enabled = !_sending && journal.pending == null;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _editor,
      builder: (context, value, child) {
        if (!_sending && journal.pending != null) {
          return PendingChatSend(
            onCheck: _send,
            newerDraft: journal.hasNewerDraft,
          );
        }
        final empty = value.text.trim().isEmpty;
        final canSend =
            enabled &&
            referencesAvailable &&
            journal.mentionProblem == null &&
            (!empty || (journal.files.isNotEmpty && !asking)) &&
            (!asking ||
                (!_connection.loading &&
                    journal
                            .outgoingContent(
                              value.text,
                              assistantAddressed: _typedAssistant,
                            )
                            .length <=
                        12000));
        return Row(
          children: [
            IconButton(
              tooltip: uiText(context, 'Allegati e azioni'),
              onPressed: enabled ? _openComposerMenu : null,
              icon: Badge.count(
                count: journal.files.length,
                isLabelVisible: journal.files.isNotEmpty,
                child: const Icon(Icons.add_rounded),
              ),
            ),
            if (empty && journal.files.isEmpty && !asking && enabled)
              IconButton(
                tooltip: uiText(context, 'Messaggio vocale'),
                onPressed: () => _openTool('voice'),
                icon: const Icon(Icons.mic_none_rounded),
              ),
            Expanded(
              child: ChatSendButton(
                visibleHeight: visibleHeight,
                editorFocus: _focus,
                asking: asking,
                connection: _connection,
                enabled: enabled,
                requiresSource: journal.requiresSource,
                select: _selectRecipient,
                explainConnection: _explainConnection,
                privateDocument: privateDocument,
                sending: _sending,
                onSend: canSend ? _send : null,
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.continueGuide && !_continuedGuide && _revision != null) {
      _continuedGuide = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            widget.api.actorId == _actor)
          unawaited(_guide());
      });
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final availableHeight = chatVisibleHeight(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final short =
        availableHeight < 300 * textScale ||
        MediaQuery.sizeOf(context).width < 240 * textScale;
    final quotedId = _journal?.quoteId;
    final quoted = _byId[quotedId];
    final fileReference = _journal?.fileReference;
    final missingSource =
        fileReference != null &&
        !_availableSources.contains(fileReference.sourceId);
    final asking = _asking;
    final literalAddress = _journal?.groupOnly == true && _typedAssistant;
    final privateDocument = _documentPrompt != null;
    final swipeReply = _canReply && !_journal!.hasReplyTarget;
    final compact = MediaQuery.sizeOf(context).width < 400 * textScale;
    final search = MessageSearchButton(
      key: _chatSearch,
      onOpenChanged: (open) => _searchOpen = open,
      rows: () => _messages.reversed
          .where((m) => !_isDeleted(m))
          .map(
            (m) =>
                (id: m.id, author: m.author, text: m.content, date: m.sentAt),
          ),
      jump: (id) => _timeline.currentState?.showMessage(id),
    );
    final writing = compactWritingSpace(context) && !_searchOpen;
    final chat = Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: writing
          ? null
          : AppBar(
              titleSpacing: Navigator.canPop(context) && compact ? 4 : 16,
              leadingWidth: compact ? 48 : null,
              title: Tooltip(
                message: uiText(context, 'Persone e accesso'),
                child: InkWell(
                  onTap: _sameVisit(_accessEpoch) && !_personal
                      ? () => _openTool('people')
                      : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: compact ? 20 : 22,
                              letterSpacing: -.55,
                              fontWeight: FontWeight.w700,
                              color: workspaceTitleAccent(context),
                            ),
                          ),
                        ),
                        if (_sameVisit(_accessEpoch) && !_personal)
                          const Icon(Icons.expand_more, size: 17),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                if (short && _sameVisit(_accessEpoch)) search,
                if (_active &&
                    _revision != null &&
                    widget.api.actorId == _actor)
                  WorkspacePresence(
                    api: widget.api,
                    workspace: widget.workspaceId,
                    revision: _revision!,
                    assistant: _assistantName,
                    openWork: (id) => _openTool('analyses', workId: id),
                    readingStates: _readingStates,
                    unconfigured:
                        _connection.settings != null && !_connection.ready,
                    openContext: () => _openTool('context'),
                  ),
                if (short && !compact)
                  IconButton(
                    onPressed: _openCollection,
                    tooltip: uiText(context, 'Condivisi'),
                    icon: const Icon(Icons.folder_outlined),
                  ),
                StudioToolsMenu(
                  tooltip: uiText(context, 'Strumenti dello spazio'),

                  onSelected: (name) => name == 'reload-milestones'
                      ? _readMilestones()
                      : _openTool(name),
                  tools: [
                    if (short && compact)
                      StudioTool(
                        'documents',
                        uiText(context, 'Condivisi'),
                        Icons.folder_outlined,
                      ),
                    if (_milestonesFailed)
                      StudioTool(
                        'reload-milestones',
                        uiText(context, 'Ricarica attività'),
                        Icons.refresh_rounded,
                      ),
                    StudioTool(
                      'tasks',
                      uiText(context, 'In programma'),
                      Icons.event_available_outlined,
                    ),
                    StudioTool(
                      'context',
                      uiText(context, 'Contesto condiviso'),
                      Icons.layers_outlined,
                    ),
                    StudioTool(
                      'diary',
                      uiText(context, 'Diario dello spazio'),
                      Icons.menu_book_outlined,
                    ),
                    StudioTool(
                      'goal',
                      uiText(context, 'Direzione'),
                      Icons.explore_outlined,
                    ),
                    StudioTool(
                      'questions',
                      uiText(context, 'Domande aperte'),
                      Icons.help_outline_rounded,
                    ),
                    StudioTool(
                      'activity',
                      uiText(context, 'Attività e argomenti'),
                      Icons.checklist_rounded,
                    ),
                    null,
                    StudioTool(
                      'analyses',
                      uiText(context, 'Analisi di Emme'),
                      Icons.insights_rounded,
                    ),
                    StudioTool(
                      'research',
                      uiText(context, 'Ricerca sul web'),
                      Icons.travel_explore_outlined,
                    ),
                    StudioTool(
                      'calendar',
                      uiText(context, 'Calendario'),
                      Icons.calendar_today_outlined,
                    ),
                    StudioTool(
                      'email',
                      uiText(context, 'Posta'),
                      Icons.mail_outline_rounded,
                    ),
                    null,
                    StudioTool(
                      'people',
                      uiText(context, 'Persone e accesso'),
                      Icons.group_outlined,
                    ),
                    StudioTool(
                      'assistant',
                      uiText(context, 'Configura Emme'),
                      Icons.tune_rounded,
                    ),
                    StudioTool(
                      'notifications',
                      uiText(context, 'Notifiche'),
                      Icons.notifications_none_rounded,
                    ),
                    StudioTool(
                      'voice',
                      uiText(context, 'Messaggi vocali'),
                      Icons.mic_none_rounded,
                    ),
                    StudioTool(
                      'call',
                      uiText(context, 'Chiamata audio'),
                      Icons.phone_outlined,
                    ),
                    null,
                    StudioTool(
                      'guide',
                      uiText(context, 'Guida dello spazio'),
                      Icons.map_outlined,
                    ),
                    StudioTool(
                      'feedback',
                      uiText(context, 'Feedback beta'),
                      Icons.feedback_outlined,
                    ),
                  ],
                ),
              ],
              bottom: short
                  ? null
                  : PreferredSize(
                      preferredSize: const Size.fromHeight(48),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: colors.outlineVariant),
                          ),
                        ),
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Semantics(
                                selected: true,
                                child: Row(
                                  children: [
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const SizedBox.square(
                                        dimension: 5,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      uiText(context, 'Chat'),
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: colors.primary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton.icon(
                                  onPressed: _openCollection,
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.folder_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    uiText(context, 'Condivisi'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            if (_sameVisit(_accessEpoch)) search,
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                    ),
            ),
      body: SafeArea(
        top: writing,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ChatTimelineLayout.wideWidth,
            ),
            child: ChatViewport(
              header: [
                if (_revision != null && _savedInSpace != null && !short)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 12,
                      ),
                      child: Text(
                        uiText(
                          context,
                          _savedInSpace!
                              ? 'Nota salvata nel diario dello spazio.'
                              : 'Nota salvata nel diario personale.',
                        ),
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  )
                else if (_revision != null &&
                    !short &&
                    MediaQuery.viewInsetsOf(context).bottom == 0)
                  GuideInvitation(api: widget.api, start: () => _guide()),
                if (_revision != null && _answerJournal.pending != null)
                  _Notice(
                    text: 'La conferma dell’operazione non è arrivata.',
                    action: 'Verifica richiesta',
                    onTap: _answerBusy ? null : () => _answer(),
                  ),
                if (_loadProblem.isNotEmpty)
                  _Notice(
                    text: _loadProblem,
                    action: 'Aggiorna',
                    onTap: () => _refresh(force: true),
                  ),
              ],
              timeline: ClipRect(
                child: _revision == null && _loadProblem.isEmpty
                    ? Center(
                        child: StudioLoading(
                          label: uiText(context, 'Caricamento conversazione'),
                        ),
                      )
                    : _messages.isEmpty
                    ? Center(
                        child: StudioEmpty(
                          icon: _loadProblem.isEmpty
                              ? Icons.forum_outlined
                              : Icons.cloud_off_outlined,
                          label: _loadProblem.isEmpty
                              ? uiText(
                                  context,
                                  'Nessun messaggio nello spazio.',
                                )
                              : uiText(
                                  context,
                                  'Conversazione non disponibile.',
                                ),
                        ),
                      )
                    : ChatTimelineLayout(
                        api: widget.api,
                        workspace: widget.workspaceId,
                        revision: _revision,
                        builder: (compact, photos) => WorkspaceReadingTimeline(
                          key: _timeline,
                          api: widget.api,
                          actor: _actor,
                          workspaceId: widget.workspaceId,
                          ids: _messageIds,
                          reading: _attention,
                          onRecap: (anchor) =>
                              _openTool('recap', messageId: anchor),
                          initialMessageId: widget.initialMessageId,
                          onRefresh: () => _refresh(force: true),
                          row: (context, index) {
                            final item = _messages[index];
                            final files = _filesByMessage[item.id] ?? const [];
                            final filenamesOnly =
                                files.isNotEmpty &&
                                files.every(
                                  (file) => file['filename'] is String,
                                ) &&
                                item.content ==
                                    files
                                        .map((file) => file['filename'])
                                        .join(', ');
                            final steps =
                                _handoffs[item.id] ?? const <GroupRecord>[];
                            final stepsExpanded =
                                _expandedStepsMessage == item.id;
                            final prev = index == 0
                                ? null
                                : _messages[index - 1];
                            final startOfDay =
                                prev == null ||
                                !DateUtils.isSameDay(item.sentAt, prev.sentAt);
                            final interval =
                                prev != null &&
                                !startOfDay &&
                                item.sentAt.difference(prev.sentAt) >=
                                    const Duration(hours: 2);
                            final continuation =
                                prev != null &&
                                !startOfDay &&
                                !interval &&
                                item.purpose != 'followup_reminder' &&
                                prev.purpose != 'followup_reminder' &&
                                (item.fromEmme &&
                                        prev.fromEmme &&
                                        prev.author == item.author ||
                                    item.human &&
                                        prev.human &&
                                        item.authorId != null &&
                                        prev.authorId == item.authorId);
                            final local = MaterialLocalizations.of(context);
                            final padding = EdgeInsetsDirectional.fromSTEB(
                              16,
                              continuation ? 0 : 11,
                              16,
                              2,
                            );
                            final heading = <Widget>[
                              if (startOfDay || compact && interval)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: 10,
                                    top: 6,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      const Divider(height: 1),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                        color: colors.surface,
                                        child: Text(
                                          compact
                                              ? [
                                                  if (startOfDay)
                                                    chatDayLabel(
                                                      context,
                                                      item.sentAt,
                                                      DateTime.now(),
                                                    ),
                                                  local.formatTimeOfDay(
                                                    TimeOfDay.fromDateTime(
                                                      item.sentAt,
                                                    ),
                                                  ),
                                                ].join(' · ')
                                              : local.formatMediumDate(
                                                  item.sentAt,
                                                ),
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ];
                            if (_isDeleted(item)) {
                              return Padding(
                                padding: padding,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ...heading,
                                    if (!continuation)
                                      _signature(item, compact, photos),
                                    const DeletedMessage(),
                                  ],
                                ),
                              );
                            }
                            return Padding(
                              padding: padding,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ...heading,
                                  SwipeToReply(
                                    key: ValueKey('reply-${item.id}'),
                                    reply: swipeReply
                                        ? () => _swipeReply(item.id)
                                        : null,
                                    child: Stack(
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 44,
                                          ),
                                          child: Padding(
                                            padding:
                                                const EdgeInsetsDirectional.only(
                                                  end: 44,
                                                ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                if (!continuation)
                                                  _signature(
                                                    item,
                                                    compact,
                                                    photos,
                                                  ),
                                                if (_byId[item.quote]
                                                    case final original?)
                                                  ChatQuote(
                                                    onOpen: () => _timeline
                                                        .currentState
                                                        ?.showMessage(
                                                          original.id,
                                                        ),
                                                    label:
                                                        '${original.author} · ${item.quoteDeleted || _isDeleted(original) ? uiText(context, 'Messaggio eliminato') : original.content}',
                                                  )
                                                else if (item.quoteDeleted)
                                                  const DeletedMessage(),
                                                const SizedBox(height: 2),
                                                if (item.reference != null &&
                                                    (item.purpose ==
                                                            'goal_event' ||
                                                        item.purpose ==
                                                            'workstream_event'))
                                                  TextButton.icon(
                                                    icon: Icon(
                                                      item.purpose ==
                                                              'goal_event'
                                                          ? Icons.flag_outlined
                                                          : Icons.tag,
                                                    ),
                                                    onPressed: () =>
                                                        _showReference(
                                                          item.reference!,
                                                        ),
                                                    label: Text(item.content),
                                                  )
                                                else if (item
                                                        .content
                                                        .isNotEmpty &&
                                                    !filenamesOnly &&
                                                    item.taskOffer == null)
                                                  Text(
                                                    item.content,
                                                    style: theme
                                                        .textTheme
                                                        .bodyLarge
                                                        ?.copyWith(
                                                          color: item.fromEmme
                                                              ? colors.secondary
                                                              : colors
                                                                    .onSurface,
                                                        ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        PositionedDirectional(
                                          top: 0,
                                          end: 0,
                                          child: SizedBox.square(
                                            dimension: 44,
                                            child: _messageMenu(item),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item.taskOffer != null ||
                                      item.reminder != null)
                                    WorkspaceChatActionLine(
                                      api: widget.api,
                                      workspace: widget.workspaceId,
                                      messageId: item.id,
                                      authorId: item.authorId,
                                      canWrite: _canPost,
                                      taskOffer: item.taskOffer,
                                      reminder: item.reminder,
                                      vault: widget.vault,
                                      refresh: () => _refresh(force: true),
                                    ),
                                  if (item.reference != null &&
                                      item.purpose != 'goal_event' &&
                                      item.purpose != 'workstream_event')
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: TextButton.icon(
                                        onPressed: () =>
                                            _showReference(item.reference!),
                                        icon: const Icon(Icons.link, size: 17),
                                        label: Text(
                                          uiText(context, 'Vedi riferimento'),
                                        ),
                                      ),
                                    ),
                                  if (item.operation?['workstreamId']
                                      case final String id)
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: TextButton.icon(
                                        onPressed: () =>
                                            _openTool('activity', topicId: id),
                                        icon: const Icon(Icons.tag, size: 17),
                                        label: Text(
                                          uiText(
                                            context,
                                            'Apri argomento · {0}',
                                            [item.operation!['title']],
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (item.sources.isNotEmpty)
                                    MessageSources(
                                      entries: item.sources,
                                      open: _showReference,
                                    ),
                                  if (steps.length > 1)
                                    TextButton.icon(
                                      icon: Icon(
                                        stepsExpanded
                                            ? Icons.expand_less
                                            : Icons.expand_more,
                                        size: 18,
                                      ),
                                      label: Text(
                                        '${uiText(context, 'Passi proposti')} · ${steps.length}',
                                      ),
                                      onPressed: () => setState(
                                        () => _expandedStepsMessage =
                                            stepsExpanded ? null : item.id,
                                      ),
                                    ),
                                  if (steps.length == 1 || stepsExpanded)
                                    for (final handoff in steps)
                                      TextButton.icon(
                                        icon: const Icon(
                                          Icons.arrow_forward,
                                          size: 16,
                                        ),
                                        label: Text(
                                          handoff['summary'] as String,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onPressed: () =>
                                            _reviewHandoff(handoff),
                                      ),
                                  for (final event
                                      in _milestones[item.id] ??
                                          const <GroupRecord>[])
                                    TextButton.icon(
                                      icon: Icon(
                                        event['kind'] == 'decision'
                                            ? Icons.check
                                            : Icons.fact_check_outlined,
                                        size: 17,
                                      ),
                                      label: Text(
                                        "${uiText(context, event['kind'] == 'decision' ? 'Decisione adottata' : 'Leggi il confronto completo')} · ${event['conclusion'] ?? event['label']}",
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onPressed: () => _openMilestone(event),
                                    ),
                                  if (_voiceMessages.contains(item.id))
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.headphones_outlined,
                                      ),
                                      label: Text(
                                        uiText(context, 'Apri il vocale'),
                                      ),
                                      onPressed: () => _openTool(
                                        'voice',
                                        messageId: item.id,
                                      ),
                                    ),
                                  if (_failedRequests[item.id]
                                      case final failure?)
                                    AssistantRequestFeedback(
                                      key: ValueKey((
                                        _actor,
                                        widget.workspaceId,
                                        failure.id,
                                      )),
                                      api: widget.api,
                                      workspace: widget.workspaceId,
                                      vault: widget.vault,
                                      failure: failure,
                                      canWrite: _canPost,
                                      refresh: () => _refresh(force: true),
                                    ),
                                  for (final f in files)
                                    ReceivedAttachment(
                                      api: widget.api,
                                      mediaType: f['media_type'] as String?,
                                      path:
                                          '$_path/source-file?id=${Uri.encodeQueryComponent(f['id'] as String)}',
                                      filename:
                                          f['filename'] as String? ??
                                          uiText(context, 'Allegato'),
                                      onAsk: !_canPost || f['withdrawn'] == true
                                          ? null
                                          : () => _prepareFileQuestion(
                                              f['id'] as String,
                                              f['filename'] as String? ??
                                                  uiText(context, 'Allegato'),
                                            ),
                                      onMessage: () => _timeline.currentState
                                          ?.showMessage(item.id),
                                      withdrawn: f['withdrawn'] == true,
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
              ),
              composer: [
                if (_revision != null && _canPost && _journal?.ready == true)
                  LegacyRecoveryPanel(
                    api: widget.api,
                    scope: LegacyScope.workspace(widget.workspaceId),
                    vault: widget.vault,
                    journal: _journal,
                    allowed: () =>
                        mounted && _canPost && _actor == widget.api.actorId,
                  ),
                if (_revision != null && !_canPost)
                  Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      uiText(context, 'Puoi leggere questa conversazione.'),
                    ),
                  ),
                if (_canPost && _journal?.storageError == true)
                  _Notice(
                    text: 'Salvataggio protetto della bozza non disponibile.',
                    action: 'Riprova salvataggio',
                    onTap: () async {
                      try {
                        await _journal?.saveAgain();
                      } catch (_) {}
                    },
                  ),
                if (_canPost && _journal?.ready == true)
                  Padding(
                    padding: writing
                        ? const EdgeInsets.symmetric(horizontal: 4)
                        : const EdgeInsets.fromLTRB(4, 4, 4, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (fileReference != null)
                          Row(
                            children: [
                              const Icon(Icons.attach_file, size: 16),
                              Expanded(
                                child: Text(
                                  missingSource
                                      ? uiText(
                                          context,
                                          'File non disponibile · {0}',
                                          [fileReference.filename],
                                        )
                                      : fileReference.filename,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                tooltip: uiText(
                                  context,
                                  'Rimuovi riferimento al file',
                                ),
                                onPressed: () =>
                                    _journal!.quote(null, ask: true),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                            ],
                          ),
                        if (quotedId != null)
                          Row(
                            children: [
                              Expanded(
                                child: ChatQuote(
                                  label: _quotedDeleted(quotedId)
                                      ? uiText(context, 'Messaggio eliminato')
                                      : quoted == null
                                      ? uiText(
                                          context,
                                          'Messaggio citato non disponibile',
                                        )
                                      : '${quoted.author} · ${quoted.content}',
                                ),
                              ),
                              IconButton(
                                tooltip: uiText(context, 'Rimuovi citazione'),
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () =>
                                    _journal!.quote(null, ask: asking),
                              ),
                            ],
                          ),
                        if (_journal?.attachmentProblem != null)
                          Text(uiText(context, _journal!.attachmentProblem!)),
                        if (_journal?.mentionProblem != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              uiText(context, _journal!.mentionProblem!),
                            ),
                          ),
                        if (!_sending && _journal!.pending == null)
                          MentionSuggestions(
                            api: widget.api,
                            workspace: widget.workspaceId,
                            people: _people,
                            editor: _editor,
                            focus: _focus,
                            choose: _chooseMention,
                          ),
                        ChatComposerSurface(
                          focus: _focus,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (privateDocument || literalAddress)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    6,
                                    14,
                                    0,
                                  ),
                                  child: ChatRecipientNotice(
                                    name: _assistantName,
                                    groupOnly: literalAddress,
                                  ),
                                ),
                              TextField(
                                key: const Key('workspace-composer'),
                                controller: _editor,
                                focusNode: _focus,
                                onChanged: _editText,
                                minLines: 1,
                                maxLines: short ? 2 : 4,
                                maxLength: 12000,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                decoration: InputDecoration(
                                  isDense: writing,
                                  constraints: writing
                                      ? compactChatField
                                      : null,
                                  hintText: asking && _connection.ready
                                      ? uiText(context, 'Chiedi a {0}…', [
                                          _assistantName,
                                        ])
                                      : uiText(context, 'Scrivi un messaggio'),
                                  counterText: '',
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: writing
                                        ? 2
                                        : short
                                        ? 5
                                        : 12,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  4,
                                  0,
                                  7,
                                  writing ? 0 : 6,
                                ),
                                child: _composerActions(
                                  visibleHeight: availableHeight,
                                  journal: _journal!,
                                  asking: asking,
                                  privateDocument: privateDocument,
                                  referencesAvailable:
                                      !missingSource &&
                                      (quotedId == null ||
                                          (quoted != null &&
                                              !_isDeleted(quoted))),
                                ),
                              ),
                            ],
                          ),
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
    return Column(
      children: [
        Expanded(
          child: WorkspaceToolHost(
            key: _tools,
            authorized:
                _active && _revision != null && widget.api.actorId == _actor,
            revoked:
                widget.api.actorId != _actor ||
                (_revision == null &&
                    _loadProblem ==
                        'Accedi di nuovo o verifica l’accesso allo spazio.'),
            child: chat,
          ),
        ),
        if (_chatGuide case final progress?)
          GuideControls(
            progress: progress,
            onMove: _leaveGuideChat,
            onClose: _leaveGuideChat,
          ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String text, action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(uiText(context, text)),
          ),
        ),
        TextButton(onPressed: onTap, child: Text(uiText(context, action))),
      ],
    ),
  );
}
