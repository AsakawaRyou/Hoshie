part of 'main.dart';

const documents = MethodChannel('hoshie/documents');

Uri? homepage(String input) {
  final raw = input.trim();
  if (raw.isEmpty || RegExp(r'[\s\\]').hasMatch(raw)) {
    return null;
  }
  final url = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (url == null ||
      !['http', 'https'].contains(url.scheme) ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      !url.host.contains('.')) {
    return null;
  }
  return url;
}

Future<void> openLink(BuildContext context, String url) async {
  try {
    final uri = homepage(url);
    if (uri == null) {
      throw const FormatException();
    }
    if (Platform.isWindows) {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw const FormatException();
      }
    } else {
      await documents.invokeMethod<bool>('link', {'url': uri.toString()});
    }
  } catch (e) {
    if (context.mounted) {
      message(context, tr('无法打开链接'));
    }
  }
}

Widget directoryBar(
  String hint,
  ValueChanged<String> search,
  bool grid,
  ValueChanged<bool>? layout,
) => Row(
  children: [
    Expanded(child: SearchBox(hint, search)),
    if (layout != null)
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: IconButton(
          tooltip: tr(grid ? '列表' : '双列网格'),
          onPressed: () => layout(!grid),
          icon: Icon(grid ? Icons.view_list_rounded : Icons.grid_view_rounded),
        ),
      ),
  ],
);

class ArtistsPage extends StatefulWidget {
  final Database db;
  final Directory folder;
  final VoidCallback? onChanged;
  final bool grid;
  final ValueChanged<bool>? onLayout;
  const ArtistsPage(
    this.db,
    this.folder, {
    super.key,
    this.onChanged,
    this.grid = false,
    this.onLayout,
  });
  @override
  State<ArtistsPage> createState() => _ArtistsPageState();
}

bool _matchesArtist(RowData row, String query) =>
    "${row['name']} ${row['url']} ${row['contact'] ?? ''} ${row['alias'] ?? ''}"
        .toLowerCase()
        .contains(query);

const artistSummarySql = '''
SELECT a.id,a.name,a.url,a.alias,a.contact,a.note,o.base AS base,COUNT(o.id) AS ordersCount,
       COALESCE(SUM(o.actual),0) AS spent
FROM artists a LEFT JOIN orders o ON o.artist=a.name
GROUP BY a.id,a.name,a.url,a.alias,a.contact,a.note,o.base
ORDER BY a.id,o.base
''';

List<RowData> artistSummaries(List<RowData> groups) {
  final artists = <int, RowData>{};
  final amounts = <int, List<RowData>>{};
  for (final group in groups) {
    final id = group['id'] as int;
    final row = artists.putIfAbsent(
      id,
      () => <String, Object?>{
        'id': id,
        'name': group['name'],
        'url': group['url'],
        'alias': group['alias'] ?? '',
        'contact': group['contact'] ?? '',
        'note': group['note'] ?? '',
        'count': 0,
      },
    );
    row['count'] = (row['count'] as int) + (group['ordersCount'] as int);
    if (group['base'] != null) {
      amounts.putIfAbsent(id, () => <RowData>[]).add({
        'base': group['base'],
        'actual': group['spent'],
      });
    }
  }
  return [
    for (final entry in artists.entries)
      {
        ...entry.value,
        'spent': totals(amounts[entry.key] ?? const <RowData>[]),
      },
  ];
}

class _ArtistsPageState extends State<ArtistsPage> {
  String query = '';
  List<RowData> rows = [];
  bool loading = true, failed = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final token = ++revision;
    try {
      final groups = await widget.db.rawQuery(artistSummarySql);
      final updated = await alphabetical(artistSummaries(groups));
      if (!mounted || token != revision) {
        return;
      }
      setState(() {
        rows = updated;
        loading = false;
        failed = false;
      });
    } catch (e) {
      if (mounted && token == revision) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  Future<void> showArtist(RowData row) async {
    FocusScope.of(context).unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ArtistOverview(widget.db, widget.folder, row),
      ),
    );
    if (mounted) {
      widget.onChanged?.call();
      await reload();
    }
  }

  Future<void> _refreshAfterMenu() async {
    widget.onChanged?.call();
    await reload();
  }

  Future<void> _editArtist(RowData row) async {
    final saved = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(builder: (_) => ArtistEditor(widget.db, row)),
    );
    if (!mounted || saved == null) return;
    cloudRunner.requestUpload();
    await _refreshAfterMenu();
  }

  Widget _menu(RowData row, Widget child) => _itemMenu(
    context,
    widget.db,
    widget.folder,
    _ItemKind.artist,
    row,
    edit: () => _editArtist(row),
    refresh: _refreshAfterMenu,
    child: child,
  );

  Future<void> addArtist() async {
    FocusScope.of(context).unfocus();
    final saved = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(builder: (_) => ArtistEditor(widget.db, null)),
    );
    if (!mounted || saved == null) {
      return;
    }
    widget.onChanged?.call();
    await reload();
    if (mounted && !failed && saved.isNotEmpty) {
      message(context, tr('已保存画师 {}', saved));
    }
  }

  Widget portrait(RowData r, double radius) => avatar(widget.folder, {
    'avatar': '',
    'tint': avatarSeed,
    'name': r['name'],
  }, radius: radius);
  Widget card(RowData r) => Material(
    key: ValueKey<int>(r['id'] as int),
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: appCorners(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => showArtist(r),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        child: Column(
          children: [
            portrait(r, 35),
            const SizedBox(height: 12),
            Text(
              r['name'] as String,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              orderCount(r['count'] as int),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final value in (r['spent'] as String).split('  ·  '))
              FittedBox(fit: BoxFit.scaleDown, child: Text(value)),
          ],
        ),
      ),
    ),
  );
  Widget tile(RowData row) {
    final spent = (row['spent'] as String).split('  ·  ');
    return ListTile(
      key: ValueKey<int>(row['id'] as int),
      leading: portrait(row, 23),
      contentPadding: EdgeInsets.symmetric(
        horizontal: _windows ? 10 : 20,
        vertical: 5,
      ),

      title: Text(
        row['name'] as String,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: spent.length == 1
          ? Text(
              "${orderCount(row['count'] as int)}  ·  ${tr('累计实付')} ${spent.first}",
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("${orderCount(row['count'] as int)}  ·  ${tr('累计实付')}"),
                for (final value in spent)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(value, maxLines: 1),
                  ),
              ],
            ),
      onTap: () => showArtist(row),
      trailing: const Icon(Icons.chevron_right),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = rows.where((r) => _matchesArtist(r, query)).toList();
    return Scaffold(
      appBar: widget.onLayout == null ? AppBar(title: Text(tr('画师管理'))) : null,
      floatingActionButton: widget.onLayout != null
          ? null
          : FloatingActionButton(
              heroTag: 'artist-add',
              tooltip: tr('添加画师'),
              onPressed: loading ? null : addArtist,
              child: const Icon(Icons.add),
            ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? Center(
              child: TextButton.icon(
                onPressed: () => reload(),
                icon: const Icon(Icons.refresh),
                label: Text(tr('读取失败')),
              ),
            )
          : Column(
              children: [
                directoryBar(
                  tr('搜索画师'),
                  (s) => setState(() => query = s),
                  widget.grid,
                  widget.onLayout,
                ),
                Expanded(
                  key: const ValueKey('artists-body'),
                  child: list.isEmpty
                      ? ListView(
                          children: [
                            directoryEmpty(
                              context,
                              tr(rows.isEmpty ? '点击 + 添加画师' : '没有匹配结果'),
                              Icons.person_add_alt,
                            ),
                          ],
                        )
                      : widget.grid
                      ? LayoutBuilder(
                          builder: (_, box) {
                            final columns = _directoryColumns(
                              box.maxWidth - 32,
                            );
                            return ListView.builder(
                              key: ValueKey(query),
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                              itemCount: (list.length + columns - 1) ~/ columns,
                              itemBuilder: (_, row) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (int col = 0; col < columns; col++) ...[
                                      if (col > 0) const SizedBox(width: 12),
                                      Expanded(
                                        child: row * columns + col < list.length
                                            ? _menu(
                                                list[row * columns + col],
                                                card(list[row * columns + col]),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        )
                      : ListView.builder(
                          key: ValueKey(query),
                          padding: const EdgeInsets.only(bottom: 96),
                          itemCount: list.length,
                          itemBuilder: (_, i) =>
                              _menu(list[i], _desktopRow(tile(list[i]))),
                        ),
                ),
              ],
            ),
    );
  }
}

class ArtistEditor extends StatefulWidget {
  final Database db;
  final RowData? item;
  const ArtistEditor(this.db, this.item, {super.key});
  @override
  State<ArtistEditor> createState() => _ArtistEditorState();
}

class _ArtistEditorState extends State<ArtistEditor> {
  late String name = widget.item?['name'] as String? ?? '';
  late String link = widget.item?['url'] as String? ?? '';
  late String alias = widget.item?['alias'] as String? ?? '';
  late String contact = widget.item?['contact'] as String? ?? '';
  late String note = widget.item?['note'] as String? ?? '';
  bool busy = false;
  Future<void> save({bool remove = false}) async {
    if (busy) {
      return;
    }
    final old = widget.item;
    final uri = homepage(link);
    if (!remove && name.isEmpty) {
      message(context, tr('请输入名称'));
      return;
    }
    if (!remove && link.isNotEmpty && uri == null) {
      message(context, tr('请填写有效的主页链接'));
      return;
    }
    if (remove && !await _confirmRemoval(context, _ItemKind.artist, old!)) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.db.transaction((t) async {
        final values = {
          'name': name,
          'url': uri?.toString() ?? '',
          'alias': alias,
          'contact': contact,
          'note': note,
        };
        if (old == null) {
          await t.insert('artists', values);
        } else if (remove) {
          await t.delete('artists', where: 'id=?', whereArgs: [old['id']]);
        } else {
          await t.update(
            'artists',
            values,
            where: 'id=?',
            whereArgs: [old['id']],
          );
          if (name != old['name']) {
            await t.update(
              'orders',
              {'artist': name},
              where: 'artist=?',
              whereArgs: [old['name']],
            );
          }
        }
      });
      if (old != null) {
        try {
          await reschedule(widget.db);
        } catch (_) {
          if (mounted) {
            message(context, tr('提醒设置失败'));
          }
        }
      }
      if (mounted) {
        Navigator.pop(context, remove ? '' : name);
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        final duplicate =
            !remove &&
            e is DatabaseException &&
            e.isUniqueConstraintError('artists.name');
        message(context, tr(duplicate ? '画师名已存在' : '操作失败，请稍后重试'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [name, link, alias, contact, note],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr(widget.item == null ? '添加画师' : '编辑画师')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(),
            child: Text(tr('保存')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            initialValue: name,
            decoration: InputDecoration(
              labelText: tr('画师'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) => setState(() => name = s.trim()),
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: link,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('主页链接（选填）'),
              hintText: 'https://',
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) => setState(() => link = s.trim()),
          ),
          if (link.isNotEmpty)
            TextButton(
              onPressed: () => openLink(context, link),
              child: Text(tr('打开主页')),
            ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: alias,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('画师别名（选填）'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) => setState(() => alias = s.trim()),
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: contact,
            minLines: 1,
            maxLines: 3,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('联系方式（选填）'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) => setState(() => contact = s.trim()),
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: note,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: tr('备注（选填）'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) => setState(() => note = s.trim()),
          ),
          if (widget.item != null)
            TextButton(
              onPressed: busy ? null : () => save(remove: true),
              child: Text(
                tr('删除'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
  );
}

class ArtistPicker extends StatefulWidget {
  final List<RowData> rows;
  const ArtistPicker(this.rows, {super.key});
  @override
  State<ArtistPicker> createState() => _ArtistPickerState();
}

class _ArtistPickerState extends State<ArtistPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.rows.where((r) => _matchesArtist(r, query)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('选择画师'))),
      body: Column(
        children: [
          SearchBox(tr('搜索画师'), (s) => setState(() => query = s)),
          Expanded(
            child: matches.isEmpty
                ? Center(child: Text(tr('暂无画师')))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(matches[i]['name'] as String),
                      onTap: () =>
                          Navigator.pop(context, matches[i]['name'] as String),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
