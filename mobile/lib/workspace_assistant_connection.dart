import 'package:material_ui/material_ui.dart';

import 'assistant_settings_model.dart';
import 'ui_language.dart';

enum AssistantSetupAction { settings, group }

class WorkspaceAssistantConnection {
  const WorkspaceAssistantConnection(this.settings, {this.readFailed = false});
  final AssistantConfiguration? settings;
  final bool readFailed;

  bool get ready =>
      settings != null &&
      !settings!.reconfirm &&
      settings!.connection(settings!.connectionId)?.configured == true;
  bool get loading => settings == null && !readFailed;
  bool get _canChoose =>
      settings?.canManage == true &&
      settings!.connections.any((entry) => entry.configured);
  String get label => readFailed || loading
      ? 'Verifica connessione AI'
      : settings!.reconfirm
      ? 'AI da confermare'
      : 'AI da collegare';

  Future<AssistantSetupAction?> explain(
    BuildContext context, {
    required bool asking,
  }) {
    final s = settings;
    final reason = s == null
        ? 'Puoi scrivere al gruppo. Apri le impostazioni per verificare la connessione AI.'
        : s.reconfirm
        ? 'La destinazione dell’AI è cambiata. Chi ha creato lo spazio deve confermarla. Nel frattempo puoi scrivere al gruppo.'
        : !s.canManage
        ? 'La chat funziona anche senza AI. Solo chi ha creato lo spazio può collegare un modello o un agente.'
        : _canChoose
        ? 'La chat funziona anche senza AI. Per usarla, scegli un modello o un agente per questo spazio.'
        : 'Puoi già scrivere al gruppo. Per attivare l’AI, chi gestisce RIMIAM deve prima abilitare un modello o un agente.';
    return showDialog<AssistantSetupAction>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(uiText(context, label)),
        content: Text(uiText(context, reason)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(uiText(context, 'Chiudi')),
          ),
          if (asking)
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, AssistantSetupAction.group),
              child: Text(uiText(context, 'Scrivi al gruppo')),
            ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, AssistantSetupAction.settings),
            child: Text(
              uiText(
                context,
                _canChoose && s?.reconfirm == false
                    ? 'Scegli modello o agente'
                    : 'Apri impostazioni dello spazio',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
