import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';

/// Read keyboard metrics outside Scaffold. The resized body receives an inset
/// of zero even when the keyboard covers most of the landscape display.
double chatVisibleHeight(BuildContext context) {
  final media = MediaQuery.of(context);
  return (media.size.height -
          media.viewInsets.vertical -
          media.padding.vertical)
      .clamp(0, media.size.height)
      .toDouble();
}

bool compactWritingSpace(BuildContext context) =>
    MediaQuery.viewInsetsOf(context).bottom > 0 &&
    chatVisibleHeight(context) < 260;

// Keep the field multiline even if only one line fits above the send bar.
// A single-line TextField suppresses line breaks and changes the keyboard.
const compactChatField = BoxConstraints(minHeight: 48, maxHeight: 52);
const compactInlineChatField = BoxConstraints(minHeight: 48, maxHeight: 84);

/// Only an explicit tap checks the receipt and, if absent, retries the
/// original request. A newer editable draft is never the retry payload.
class PendingChatSend extends StatelessWidget {
  const PendingChatSend({
    super.key,
    required this.onCheck,
    this.newerDraft = false,
  });

  final VoidCallback? onCheck;
  final bool newerDraft;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Wrap(
      spacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            uiText(
              context,
              newerDraft ? 'Invio precedente' : 'Invio da verificare.',
            ),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        TextButton(
          onPressed: onCheck,
          child: Text(uiText(context, 'Verifica e riprova')),
        ),
      ],
    ),
  );
}

/// The editor and send action stay at the bottom. When quotes, warnings or
/// large text no longer fit, they scroll independently of the message list.
class ChatViewport extends StatelessWidget {
  const ChatViewport({
    super.key,
    required this.header,
    required this.timeline,
    this.composer,
  });

  final List<Widget> header;
  final List<Widget>? composer;
  final Widget timeline;

  @override
  Widget build(BuildContext context) {
    Widget stack(List<Widget> controls, Widget body, {bool bottom = false}) {
      return LayoutBuilder(
        builder: (_, bounds) {
          final panel = controls.isEmpty
              ? const SizedBox.shrink()
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: bounds.maxHeight),
                  child: SingleChildScrollView(
                    primary: false,
                    reverse: bottom,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: controls,
                    ),
                  ),
                );
          return Column(
            children: [
              if (!bottom) panel,
              Expanded(child: body),
              if (bottom) panel,
            ],
          );
        },
      );
    }

    final messages = stack(header, timeline);
    return composer == null
        ? messages
        : stack(composer!, messages, bottom: true);
  }
}
