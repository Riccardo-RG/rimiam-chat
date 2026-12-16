import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The message remains in place. Only releasing past the threshold prepares
/// a quote, and sending still requires a separate action in the composer.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.reply, required this.child});

  final VoidCallback? reply;
  final Widget child;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const _threshold = 58.0;
  late final _offset = AnimationController(
    vsync: this,
    upperBound: 78,
    duration: const Duration(milliseconds: 150),
  );

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _reset() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = 0;
    } else {
      _offset.animateTo(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.reply;
    if (reply == null) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final sign = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _offset.value = 0,
      onHorizontalDragUpdate: (event) => _offset.value += sign * event.delta.dx,
      onHorizontalDragCancel: _reset,
      onHorizontalDragEnd: (_) {
        final commit = _offset.value >= _threshold;
        _reset();
        if (commit) {
          HapticFeedback.selectionClick();
          reply();
        }
      },
      child: AnimatedBuilder(
        animation: _offset,
        child: widget.child,
        builder: (_, child) {
          final ready = _offset.value >= _threshold;
          return Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              Transform.translate(
                offset: Offset(reduced ? 0 : sign * _offset.value, 0),
                child: child,
              ),
              if (_offset.value > 0)
                IgnorePointer(
                  child: Opacity(
                    opacity: (_offset.value / _threshold).clamp(0, 1),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ready
                            ? colors.primary
                            : colors.secondaryContainer,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.reply_rounded,
                          size: 20,
                          color: ready ? colors.onPrimary : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One line of the source stays visible. The target is as tall as other
/// touch controls even when the preview fits on a single text line.
class ChatQuote extends StatelessWidget {
  const ChatQuote({super.key, required this.label, this.onOpen});
  final String label;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        alignment: AlignmentDirectional.centerStart,
        constraints: const BoxConstraints(minHeight: 44),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 10, 7),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.reply_rounded, size: 17, color: colors.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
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
