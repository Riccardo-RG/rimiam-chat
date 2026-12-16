import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle, TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';

class _Country {
  const _Country(this.iso, this.dial, this.it, this.en);
  final String iso, dial, it, en;
  static const manual = _Country(
    '',
    '',
    'Altro prefisso internazionale',
    'Other international calling code',
  );

  String label(BuildContext context) {
    final english =
        Localizations.of<UiMessages>(
          context,
          UiMessages,
        )?.locale.languageCode ==
        'en';
    final name = english ? en : it;
    return dial.isEmpty ? name : '$name (+$dial)';
  }
}

List<_Country>? _catalog;
Future<List<_Country>> _loadCountries() async {
  final cached = _catalog;
  if (cached != null) return cached;
  final source = await rootBundle.loadString('assets/phone-countries.json');
  return _catalog = [
    for (final row in jsonDecode(source) as List)
      _Country(row['iso'], row['dial'], row['it'], row['en']),
  ];
}

final _allowed = RegExp(r'^\+?[0-9 ()./\-]*$');

class ProfilePhoneEditor extends StatefulWidget {
  const ProfilePhoneEditor({
    super.key,
    required this.saved,
    required this.version,
    required this.busy,
    required this.save,
  });
  final String? saved;
  final int version;
  final bool busy;
  final ValueChanged<String?> save;

  @override
  State<ProfilePhoneEditor> createState() => _ProfilePhoneEditorState();
}

class _ProfilePhoneEditorState extends State<ProfilePhoneEditor> {
  final controller = TextEditingController();
  List<_Country>? countries;
  _Country country = _Country.manual;
  String? initial;
  String? rejected;
  bool catalogFailed = false;

  @override
  void initState() {
    super.initState();
    loadCountries();
  }

  Future<void> loadCountries() async {
    try {
      final loaded = await _loadCountries();
      if (mounted)
        setState(() {
          countries = loaded;
          reset();
        });
    } catch (_) {
      if (mounted)
        setState(() {
          countries = [];
          catalogFailed = true;
          reset();
        });
    }
  }

  @override
  void didUpdateWidget(ProfilePhoneEditor old) {
    super.didUpdateWidget(old);
    if (countries != null &&
        (widget.version != old.version || widget.saved != old.saved)) {
      reset();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  String get raw => controller.text.trim();
  String get digits => raw.replaceAll(RegExp(r'\D'), '');
  bool get international => raw.startsWith('+');

  String? get value {
    if (raw.isEmpty) return null;
    if (international) return '+$digits';
    return '+${country.dial}$digits';
  }

  String? get error {
    if (rejected != null) return rejected;
    if (raw.isEmpty) return null;
    if (!_allowed.hasMatch(raw)) return 'Controlla i caratteri del numero.';
    if (country == _Country.manual && !international)
      return 'Inserisci il prefisso internazionale con +.';
    if (country != _Country.manual && international && digits.length >= 6) {
      return 'Inserisci il numero nazionale per il paese scelto.';
    }
    final number = value!.substring(1);
    if (digits.isEmpty ||
        number.length < 6 ||
        number.length > 15 ||
        (international && number.startsWith('0'))) {
      return 'Inserisci da 6 a 15 cifre, prefisso compreso.';
    }
    return null;
  }

  void reset() {
    final selection = country;
    country =
        countries!.where((c) => c.iso == 'IT').firstOrNull ?? _Country.manual;
    controller.text = widget.saved ?? '';
    // Legacy national numbers keep their stored value until explicitly edited.
    if (international)
      splitInternational(
        preferred: selection == _Country.manual ? country : selection,
      );
    initial = value;
    rejected = null;
  }

  void splitInternational({_Country? preferred}) {
    if (!international || !_allowed.hasMatch(raw) || digits.length < 6) return;
    final complete = digits;
    final matches = countries!
        .where((c) => complete.startsWith(c.dial))
        .toList();
    final longest = matches.fold<int>(
      0,
      (n, c) => c.dial.length > n ? c.dial.length : n,
    );
    final possible = matches.where((c) => c.dial.length == longest).toList();
    final current = preferred ?? country;
    final next = possible.contains(current)
        ? current
        : possible.where((c) => c.iso == 'IT').firstOrNull ??
              (possible.length == 1 ? possible.single : _Country.manual);
    country = next;
    if (next == _Country.manual) return;
    final national = complete.substring(next.dial.length);
    controller.value = TextEditingValue(
      text: national,
      selection: TextSelection.collapsed(offset: national.length),
    );
  }

  Future<void> choose() async {
    final result = await showSearch<_Country?>(
      context: context,
      delegate: _CountrySearch(
        countries!,
        country,
        uiText(context, 'Cerca paese o prefisso'),
      ),
    );
    if (!mounted || widget.busy || result == null || result == country) return;
    setState(() {
      if (result == _Country.manual) {
        if (raw.isNotEmpty && !international) controller.text = value!;
      } else if (international) {
        // Keep an explicitly entered international number intact. Its old code
        // must not silently become part of another country's national number.
        final full = digits;
        final previous =
            countries!.where((c) => full.startsWith(c.dial)).toList()
              ..sort((a, b) => b.dial.length.compareTo(a.dial.length));
        if (previous.isNotEmpty)
          controller.text = full.substring(previous.first.dial.length);
      }
      country = result;
    });
  }

  @override
  Widget build(BuildContext c) {
    if (countries == null) return const LinearProgressIndicator();
    final issue = error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!catalogFailed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.public_outlined, size: 21),
            title: Text(
              uiText(c, 'Paese e prefisso'),
              style: Theme.of(c).textTheme.labelMedium
                  ?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant),
            ),
            subtitle: Text(
              country.label(c),
              style: Theme.of(c).textTheme.bodyLarge,
            ),
            trailing: const Icon(Icons.expand_more),
            onTap: widget.busy ? null : choose,
          ),
        const SizedBox(height: 12),
        TextField(
          controller: controller,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          enabled: !widget.busy,
          decoration: InputDecoration(
            labelText: uiText(c, 'Telefono facoltativo'),
            hintText: country == _Country.manual ? '+…' : null,
            errorText: issue == null ? null : uiText(c, issue),
            errorMaxLines: 3,
          ),
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, next) {
              final text = next.text.trim();
              if (!_allowed.hasMatch(text) || next.text.length > 32) {
                final message = next.text.length > 32
                    ? 'Massimo 32 caratteri, inclusi gli spazi.'
                    : 'Usa cifre e separatori. Il testo inserito è stato rifiutato.';
                if (rejected != message) setState(() => rejected = message);
                return oldValue;
              }
              // Convert a newly entered international prefix before its
              // following digits can be interpreted as a national number.
              if (text.startsWith('00')) {
                final replacing = oldValue.selection.isValid
                    ? oldValue.selection.end - oldValue.selection.start
                    : 0;
                final bulk =
                    next.text.length - oldValue.text.length + replacing > 1 ||
                    (!oldValue.text.trim().startsWith('00') && text.length > 3);
                final selectingAll = replacing == oldValue.text.length;
                final enteringPrefix =
                    oldValue.text.trim() == '0' ||
                    (bulk &&
                        (selectingAll ||
                            !oldValue.text.trim().startsWith('00')));
                if (enteringPrefix || country == _Country.manual) {
                  final normalized = '+${text.substring(2)}';
                  return TextEditingValue(
                    text: normalized,
                    selection: TextSelection.collapsed(
                      offset: normalized.length,
                    ),
                  );
                }
              }
              return next;
            }),
          ],
          onChanged: (_) => setState(() {
            rejected = null;
            splitInternational();
          }),
        ),
        if (rejected != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => rejected = null),
              child: Text(uiText(c, 'Mantieni il numero visualizzato')),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          uiText(c, 'Visibile alle persone che condividono uno spazio con te.'),
          style: Theme.of(c).textTheme.bodySmall
              ?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            onPressed: widget.busy || issue != null || value == initial
                ? null
                : () => widget.save(value),
            child: Text(uiText(c, 'Salva numero')),
          ),
        ),
      ],
    );
  }
}

class _CountrySearch extends SearchDelegate<_Country?> {
  _CountrySearch(this.countries, this.selected, String label)
    : super(searchFieldLabel: label);
  final List<_Country> countries;
  final _Country selected;
  @override
  List<Widget> buildActions(BuildContext context) => query.isEmpty
      ? []
      : [
          IconButton(
            tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
            onPressed: () => query = '',
            icon: const Icon(Icons.clear),
          ),
        ];
  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);
  @override
  Widget buildSuggestions(BuildContext context) {
    final search = query.trim().toLowerCase();
    final matches = [...countries]
      ..sort((a, b) => a.label(context).compareTo(b.label(context)));
    final filtered = [
      for (final country in [_Country.manual, ...matches])
        if (country.label(context).toLowerCase().contains(search) ||
            country.iso.toLowerCase() == search)
          country,
    ];
    if (filtered.isEmpty)
      return Center(child: Text(uiText(context, 'Nessun paese trovato.')));
    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (c, i) {
        final country = filtered[i];
        return ListTile(
          title: Text(country.label(c)),
          selected: country == selected,
          trailing: country == selected ? const Icon(Icons.check) : null,
          onTap: () => close(context, country),
        );
      },
    );
  }
}
