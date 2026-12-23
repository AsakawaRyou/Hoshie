part of 'main.dart';

class LanguagePage extends StatefulWidget {
  final Database db;
  final VoidCallback refresh;
  final bool first;
  const LanguagePage(this.db, this.refresh, {super.key, this.first = false});
  @override
  State<LanguagePage> createState() => _LanguagePageState();
}

class _LanguagePageState extends State<LanguagePage> {
  int choice = language;
  bool saving = false;
  Future<void> save() async {
    if (saving) {
      return;
    }
    setState(() => saving = true);
    try {
      await widget.db.insert('settings', {
        'key': 'language',
        'value': choice,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      if (!mounted) {
        return;
      }
      language = choice;
      widget.refresh();
      if (!widget.first) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        message(context, tr('无法保存'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String preview(String key) => translations[key]![choice];
    return Scaffold(
      appBar: AppBar(title: Text(widget.first ? 'Hoshie' : preview('语言'))),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.first)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    preview('选择语言'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (int i = 0; i < languageNames.length; i++)
                    ListTile(
                      title: Text(languageNames[i]),
                      selected: choice == i,
                      trailing: choice == i ? const Icon(Icons.check) : null,
                      onTap: saving ? null : () => setState(() => choice = i),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(preview(widget.first ? '下一步' : '保存')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Only translate original built-ins. User-defined names are displayed verbatim.
String choiceName(RowData o) {
  final name = o['name'] as String;
  final id = o['id'] as int;
  if (o['category'] == 'stage' &&
      id >= 1 &&
      id <= stages.length &&
      stages[id - 1] == name) {
    return tr(name);
  }
  if (o['category'] == 'platform' && (id == 15 || id == 19) && name == '私下约稿') {
    return tr(name);
  }
  return name;
}

String displayOption(String category, Object? value) {
  for (final o in options(category)) {
    if (o['name'] == value) {
      return choiceName(o);
    }
  }
  return value?.toString() ?? '';
}
