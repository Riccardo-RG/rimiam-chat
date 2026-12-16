import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';
import 'workspace_assistant_connection.dart';

Color _surface(ColorScheme colors) => colors.brightness == Brightness.dark
    ? const Color(0xff2c2d29)
    : Colors.white;

Color _outline(BuildContext context, ColorScheme colors) =>
    MediaQuery.highContrastOf(context)
    ? colors.onSurface
    : colors.brightness == Brightness.dark
    ? const Color(0xff484a43)
    : const Color(0xffd5d7cf);

class ChatComposerSurface extends StatelessWidget {
  const ChatComposerSurface({
    super.key,
    required this.focus,
    required this.child,
  });
  final FocusNode focus;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final outline = _outline(context, colors);
    return ListenableBuilder(
      listenable: focus,
      child: child,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: _surface(colors),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: focus.hasFocus && !MediaQuery.highContrastOf(context)
                ? Color.lerp(outline, colors.onSurfaceVariant, .65)!
                : outline,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Both modes post to the same conversation. Only the primary action submits.
class ChatSendButton extends StatelessWidget {
  const ChatSendButton({
    super.key,
    required this.connection,
    required this.editorFocus,
    required this.asking,
    required this.enabled,
    required this.select,
    required this.explainConnection,
    required this.onSend,
    required this.sending,
    required this.privateDocument,
    required this.visibleHeight,
    this.requiresSource = false,
  });

  final WorkspaceAssistantConnection connection;
  final FocusNode editorFocus;
  final double visibleHeight;
  final bool asking, enabled, sending, privateDocument, requiresSource;
  final ValueChanged<bool> select;
  final VoidCallback explainConnection;
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    if (!connection.ready) return _disconnected(context);
    final name = connection.settings?.name ?? 'Emme';
    final send = uiText(context, 'Invia');
    final involve = uiText(context, 'Coinvolgi {0}', [name]);
    final preview = uiText(context, 'Prepara anteprima');
    final label = privateDocument
        ? preview
        : asking
        ? involve
        : send;
    final description = privateDocument
        ? preview
        : asking
        ? uiText(context, 'Invia domanda a {0} nella chat del gruppo', [name])
        : uiText(context, 'Invia messaggio al gruppo');
    final title = Text(
      label,
      maxLines: visibleHeight < 140 ? 1 : 2,
      overflow: TextOverflow.ellipsis,
    );
    return Align(
      alignment: Alignment.centerRight,
      child: TextFieldTapRegion(
        child: _SendSurface(
          active: asking,
          duration: duration,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Tooltip(
                  message: description,
                  child: TextButton(
                    key: const Key('workspace-send'),
                    onPressed: onSend,
                    style: TextButton.styleFrom(
                      shape: const RoundedRectangleBorder(),
                      minimumSize: const Size.square(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      foregroundColor: colors.onSurface,
                      disabledForegroundColor: colors.onSurface.withValues(
                        alpha: .55,
                      ),
                      textStyle: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -.24,
                            height: 1.15,
                          ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (sending)
                          const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          _EmmeComposerMark(active: asking, duration: duration),
                        const SizedBox(width: 6),
                        Flexible(
                          child: duration == Duration.zero
                              ? title
                              : AnimatedSize(
                                  alignment: Alignment.centerLeft,
                                  curve: Curves.easeOutCubic,
                                  duration: duration,
                                  child: title,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 22,
                color: colors.onSurface.withValues(
                  alpha: MediaQuery.highContrastOf(context) ? .7 : .15,
                ),
              ),
              ListenableBuilder(
                listenable: editorFocus,
                builder: (context, _) =>
                    _choices(context, send, involve, duration),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choices(
    BuildContext context,
    String send,
    String involve,
    Duration duration,
  ) {
    final colors = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    // The resized Scaffold strips the keyboard inset before building its
    // children. Bound the menu to the actual visible height so it can scroll.
    final compact = visibleHeight < 180;
    final width = MediaQuery.textScalerOf(context)
        .scale(218)
        .clamp(0, (size.width - 32).clamp(0, compact ? 460 : 320))
        .toDouble();
    return MenuAnchor(
      // Keep the keyboard in place during touch selection without changing
      // keyboard traversal when the user has focused the menu button.
      childFocusNode: editorFocus.hasFocus ? editorFocus : null,
      consumeOutsideTap: true,
      crossAxisUnconstrained: false,
      alignmentOffset: Offset(-width, 6),
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomEnd,
        backgroundColor: WidgetStatePropertyAll(_surface(colors)),
        side: WidgetStatePropertyAll(
          BorderSide(color: _outline(context, colors)),
        ),
        minimumSize: WidgetStatePropertyAll(Size(width, 0)),
        maximumSize: WidgetStatePropertyAll(Size(width, visibleHeight)),
        padding: WidgetStatePropertyAll(
          compact
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
              : const EdgeInsets.all(6),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
        ),
      ),
      menuChildren: [
        for (final assistant in [false, true])
          Semantics(
            selected: assistant == asking,
            child: MenuItemButton(
              style: MenuItemButton.styleFrom(
                backgroundColor: assistant == asking
                    ? colors.surfaceContainer
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              key: Key(
                assistant
                    ? 'workspace-target-assistant'
                    : 'workspace-target-group',
              ),
              onPressed: enabled && (assistant || !requiresSource)
                  ? () => select(assistant)
                  : null,
              leadingIcon: assistant
                  ? const Image(
                      image: AssetImage('assets/brand.png'),
                      width: 22,
                      excludeFromSemantics: true,
                    )
                  : const Icon(Icons.arrow_upward_rounded, size: 22),
              trailingIcon: assistant == asking
                  ? const Icon(Icons.check_rounded, size: 20)
                  : null,
              child: Text(
                assistant ? involve : send,
                maxLines: compact ? 1 : 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => Semantics(
        expanded: controller.isOpen,
        child: IconButton(
          key: const Key('workspace-send-menu'),
          tooltip: uiText(context, 'Scegli come inviare'),
          onPressed: enabled
              ? (controller.isOpen ? controller.close : controller.open)
              : null,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            shape: const RoundedRectangleBorder(),
          ),
          icon: AnimatedRotation(
            turns: controller.isOpen ? .5 : 0,
            duration: duration,
            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 21),
          ),
        ),
      ),
    );
  }

  // An unavailable assistant never silently falls back to a normal post.
  Widget _disconnected(BuildContext context) {
    final setupColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffffcd82)
        : const Color(0xff74470a);
    final setup = TextButton.icon(
      key: asking ? const Key('workspace-send') : null,
      style: TextButton.styleFrom(
        minimumSize: const Size.square(48),
        foregroundColor: setupColor,
        backgroundColor: setupColor.withValues(alpha: .09),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: enabled && !connection.loading ? explainConnection : null,
      icon: const Icon(Icons.link_outlined, size: 18),
      label: Text(
        uiText(context, connection.label),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    if (asking) return Align(alignment: Alignment.centerRight, child: setup);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(child: setup),
        const SizedBox(width: 6),
        IconButton.filled(
          key: const Key('workspace-send'),
          tooltip: uiText(context, 'Invia messaggio al gruppo'),
          style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          onPressed: onSend,
          icon: sending
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.arrow_upward_rounded),
        ),
      ],
    );
  }
}

class _SendSurface extends StatelessWidget {
  const _SendSurface({
    required this.active,
    required this.duration,
    required this.child,
  });
  final bool active;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final glow = active && !highContrast;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xff40413d), Color(0xff383935)]
              : const [Color(0xfffdfdfa), Color(0xfff4f4f1)],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: highContrast
              ? colors.onSurface
              : dark
              ? const Color(0xff53544f)
              : const Color(0xffdbdcd6),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 66,
              child: AnimatedOpacity(
                opacity: glow ? 1 : 0,
                duration: duration,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-.25, -1.3),
                      radius: .7,
                      colors: [
                        dark
                            ? const Color(0x6036f6a4)
                            : const Color(0x3018ab6a),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, 1.4),
                        radius: .83,
                        colors: [
                          dark
                              ? const Color(0x66c8a9ff)
                              : const Color(0x306848c1),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Material(type: MaterialType.transparency, child: child),
          ],
        ),
      ),
    );
  }
}

class ChatRecipientNotice extends StatelessWidget {
  const ChatRecipientNotice({
    super.key,
    required this.name,
    required this.groupOnly,
  });

  final String name;
  final bool groupOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        uiText(
          context,
          groupOnly ? 'Il messaggio va al gruppo senza chiamare {0}.' : 'Il documento si aprirà in anteprima privata. Potrai condividerlo dopo.',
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
  const _EmmeComposerMark({required this.active, required this.duration});
  final bool active;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    const mark = AssetImage('assets/brand.png');
    return AnimatedScale(
      scale: active ? 1 : .84,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: SizedBox.square(
        dimension: 26,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (active)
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
      ),
    );
  }
}
