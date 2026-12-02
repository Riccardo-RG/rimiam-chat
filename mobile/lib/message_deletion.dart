import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';

Future<bool> confirmMessageDeletion(
  BuildContext context, {
  required String conversation,
  required bool direct,
  required bool hasAttachments,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialog) {
          final colors = Theme.of(dialog).colorScheme;
          return AlertDialog(
            title: Text(uiText(dialog, 'Eliminare questo messaggio?')),
            content: Text(
              [
                uiText(
                  dialog,
                  direct
                      ? 'Il messaggio verrà eliminato per entrambi nella chat con {0}.'
                      : 'Il messaggio verrà eliminato per tutti nello spazio «{0}».',
                  [conversation],
                ),
                uiText(
                  dialog,
                  'Al suo posto comparirà “Messaggio eliminato”, anche nelle citazioni.',
                ),
                if (hasAttachments)
                  uiText(
                    dialog,
                    'Gli allegati condivisi da questo messaggio verranno ritirati.',
                  ),
              ].join(' '),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(uiText(dialog, 'Annulla')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(uiText(dialog, 'Elimina per tutti')),
              ),
            ],
          );
        },
      ) ??
      false;
}

class DeletedMessage extends StatelessWidget {
  const DeletedMessage({super.key});

  @override
  Widget build(BuildContext context) => Text(
    uiText(context, 'Messaggio eliminato'),
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontStyle: FontStyle.italic,
    ),
  );
}
