import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';

typedef SearchRow = ({String id, String author, String text, DateTime date});
typedef SearchRows = Iterable<SearchRow> Function();

String foldChatSearch(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[àáâä]'), 'a')
    .replaceAll(RegExp('[èéêë]'), 'e')
    .replaceAll(RegExp('[ìíîï]'), 'i')
    .replaceAll(RegExp('[òóôö]'), 'o')
    .replaceAll(RegExp('[ùúûü]'), 'u')
    .replaceAll(RegExp(r'[\u0300-\u036f]'), '');

/// Rows are read from the authorized view, newest first. An open search
/// refreshes with the parent chat and cannot outlive its session.
class MessageSearchButton extends StatefulWidget {
  const MessageSearchButton({
    super.key,
    required this.rows,
    required this.jump,
    this.onOpenChanged,
  });
  final SearchRows rows;
  final ValueChanged<bool>? onOpenChanged;
  final ValueChanged<String> jump;

  @override
  State<MessageSearchButton> createState() => _ButtonState();
}

class _ButtonState extends State<MessageSearchButton>
    with WidgetsBindingObserver {
  final _changes = ValueNotifier<int>(0);
  bool _open = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(MessageSearchButton old) {
    super.didUpdateWidget(old);
    if (_open)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) _changes.value++;
      });
  }

  void _dismiss() {
    if (!_open) return;
    _open = false;
    widget.onOpenChanged?.call(false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _changes.value++;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused)
      _dismiss();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dismiss();
    super.dispose();
  }

  Future<void> _search() async {
    if (_open) return;
    _open = true;
    widget.onOpenChanged?.call(true);
    String query = '';
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: FractionallySizedBox(
          heightFactor: .88,
          child: StatefulBuilder(
            builder: (ctx, edit) => ListenableBuilder(
              listenable: _changes,
              builder: (ctx, _) {
                if (!mounted || !_open) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true)
                      Navigator.pop(ctx);
                  });
                  return const SizedBox.shrink();
                }
                final term = foldChatSearch(query.trim());
                final matches = term.isEmpty
                    ? <SearchRow>[]
                    : widget
                          .rows()
                          .where(
                            (row) =>
                                foldChatSearch(row.text).contains(term) ||
                                foldChatSearch(row.author).contains(term),
                          )
                          .toList();
                final local = MaterialLocalizations.of(ctx);
                // Let the whole sheet scroll when a landscape keyboard and
                // large system text leave less room than the search controls.
                return SafeArea(
                  top: false,
                  child: CustomScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  autofocus: true,
                                  maxLength: 200,
                                  textInputAction: TextInputAction.search,
                                  decoration: InputDecoration(
                                    labelText: uiText(ctx, 'Testo o autore'),
                                    counterText: '',
                                    prefixIcon: const Icon(Icons.search),
                                  ),
                                  onChanged: (v) => edit(() => query = v),
                                  onSubmitted: (_) {
                                    if (matches.isNotEmpty)
                                      Navigator.pop(ctx, matches.first.id);
                                  },
                                ),
                              ),
                              const CloseButton(),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Text(
                              uiText(
                                ctx,
                                term.isEmpty
                                    ? 'Cerca tra i messaggi di questa conversazione.'
                                    : matches.isEmpty
                                    ? 'Nessun messaggio trovato.'
                                    : 'Risultati · {0}',
                                [matches.length],
                              ),
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ),
                      SliverList.builder(
                        key: ValueKey(term),
                        itemCount: matches.length,
                        itemBuilder: (ctx, i) {
                          final row = matches[i];
                          final at = foldChatSearch(row.text).indexOf(term);
                          var start = at > 38 ? at - 38 : 0;
                          if (start > 0 &&
                              (row.text.codeUnitAt(start) & 0xfc00) == 0xdc00)
                            start--;
                          return ListTile(
                            title: Text(
                              '${row.author} · ${local.formatShortDate(row.date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(row.date))}',
                              style: Theme.of(ctx).textTheme.labelMedium,
                            ),
                            subtitle: Text(
                              '${start > 0 ? "…" : ""}${row.text.substring(start)}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(ctx, row.id),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (!mounted || !_open) return;
    _open = false;
    widget.onOpenChanged?.call(false);
    if (id != null && widget.rows().any((r) => r.id == id)) widget.jump(id);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.search),
    tooltip: uiText(context, 'Cerca nella chat'),
    onPressed: _search,
  );
}
