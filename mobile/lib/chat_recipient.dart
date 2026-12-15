import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';
import 'workspace_assistant_connection.dart';

/// Choosing a recipient never submits the draft.
class ChatRecipientPicker extends StatelessWidget {
  const ChatRecipientPicker({
    super.key,
    required this.connection,
    required this.asking,
    required this.enabled,
    required this.select,
    required this.explainConnection,
    this.requiresSource = false,
  });

  final WorkspaceAssistantConnection connection;
  final bool asking, enabled, requiresSource;
  final ValueChanged<bool> select;
  final VoidCallback explainConnection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setupColor = theme.brightness == Brightness.dark
        ? const Color(0xffffcd82)
        : const Color(0xff74470a);
    final colors = theme.colorScheme;
    final ready = connection.ready;
    final group = uiText(context, 'Gruppo');
    final agent = uiText(
      context,
      !ready
          ? connection.label
          : asking
          ? '{0} in chat'
          : 'Chiedi a {0}',
      [connection.settings?.name ?? 'Emme'],
    );
    final canTarget = enabled && !connection.loading;
    final button = TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      foregroundColor: colors.onSurface,
    );
    final selected = button.copyWith(
      backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHighest),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final iconOnly =
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(175);
        return Row(
          children: [
            Semantics(
              selected: !asking,
              child: Tooltip(
                message: group,
                child: TextButton(
                  key: const Key('workspace-target-group'),
                  onPressed: canTarget && !requiresSource
                      ? () => select(false)
                      : null,
                  style: asking ? button : selected,
                  child: iconOnly
                      ? const Icon(Icons.group_outlined, size: 19)
                      : Text(group),
                ),
              ),
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Tooltip(
                message: agent,
                child: Semantics(
                  selected: asking && ready,
                  child: TextButton(
                    key: const Key('workspace-target-assistant'),
                    style: ready
                        ? (asking ? selected : button)
                        : TextButton.styleFrom(
                            foregroundColor: setupColor,
                            backgroundColor: setupColor.withValues(alpha: .09),
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                          ),
                    onPressed: !canTarget
                        ? null
                        : !ready
                        ? explainConnection
                        : () => select(true),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (ready)
                          const _EmmeComposerMark()
                        else
                          const Icon(Icons.link_outlined, size: 18),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            agent,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class ChatRecipientNotice extends StatelessWidget {
  const ChatRecipientNotice({
    super.key,
    required this.name,
    required this.groupOnly,
    required this.privateDocument,
  });

  final String name;
  final bool groupOnly, privateDocument;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        uiText(
          context,
          groupOnly
              ? 'Il messaggio va al gruppo senza chiamare {0}.'
              : privateDocument
              ? 'Il documento si aprirà in anteprima privata. Potrai condividerlo dopo.'
              : 'La domanda e la risposta di {0} saranno visibili al gruppo.',
          [name],
        ),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _EmmeComposerMark extends StatelessWidget {
  const _EmmeComposerMark();

  @override
  Widget build(BuildContext context) {
    const mark = AssetImage('assets/brand.png');
    return SizedBox.square(
      dimension: 25,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5),
            child: const Image(
              image: mark,
              opacity: AlwaysStoppedAnimation(.65),
              excludeFromSemantics: true,
            ),
          ),
          const Image(image: mark, excludeFromSemantics: true),
        ],
      ),
    );
  }
}
