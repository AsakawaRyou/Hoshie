part of 'main.dart';

Widget avatar(
  Directory folder,
  RowData row, {
  AvatarDraft? picked,
  double radius = 23,
}) {
  final tint = Color(row['tint'] as int);
  final name = (row['name'] as String).trim();
  final icon = Text(
    name.isEmpty ? '＋' : name.characters.first,
    style: TextStyle(
      fontWeight: FontWeight.w500,
      fontSize: radius * .87,
      color: Color.lerp(tint, Colors.black, .56),
    ),
    textScaler: TextScaler.noScaling,
  );
  final surface = Color.lerp(tint, Colors.white, .74)!;
  if (picked != null) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: surface,
      child: ClipOval(
        child: Image.memory(
          picked.bytes,
          width: radius * 2 - 5,
          height: radius * 2 - 5,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
  final file = (row['avatar'] == '' ? null : '${folder.path}/${row['avatar']}');
  return CircleAvatar(
    radius: radius,
    backgroundColor: surface,
    child: file == null
        ? icon
        : ClipOval(
            child: Image.file(
              File(file),
              cacheWidth: 320,
              width: radius * 2 - 5,
              height: radius * 2 - 5,
              fit: BoxFit.cover,
              errorBuilder: (_, e, st) => icon,
            ),
          ),
  );
}

class CharacterPage extends StatefulWidget {
  final Database db;
  final Directory folder;
  final RowData? item;
  final int paletteIndex;
  const CharacterPage(
    this.db,
    this.folder,
    this.item, {
    this.paletteIndex = 0,
    super.key,
  });
  @override
  State<CharacterPage> createState() => _CharacterPageState();
}

class _CharacterPageState extends State<CharacterPage>
    with CloudSyncSurface<CharacterPage> {
  // A linked order can be deleted while the character draft is still open.
  @override
  bool get allowsCloudPull => false;
  @override
  bool get allowsCloudUpload => widget.item != null && !busy;

  static const swatches = [
    0xff526f8b,
    0xffa4777c,
    0xff6e8d7d,
    0xff77789d,
    0xff488da2,
    0xffa45c57,
  ];
  late final RowData data = Map.of(
    widget.item ??
        <String, Object?>{
          'avatar': '',
          'tint': swatches[widget.paletteIndex % swatches.length],
          'name': '',
        },
  );
  late Future<List<RowData>> orders = readOrders(widget.db);
  bool opening = false;
  Future<void> openOrder(RowData item) async {
    if (opening || busy) {
      return;
    }
    opening = true;
    FocusScope.of(context).unfocus();
    try {
      final people = await alphabetical(await widget.db.query('characters'));
      if (!mounted) {
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Details(widget.db, widget.folder, people, item),
        ),
      );
      if (!mounted) {
        return;
      }
      final updated = await readOrders(widget.db);
      if (!mounted) {
        return;
      }
      setState(() => orders = Future.value(updated));
      try {
        await syncEvents(await fullCalendar(widget.db, updated));
      } catch (_) {
        if (mounted) {
          message(context, tr('提醒设置失败'));
        }
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    } finally {
      opening = false;
    }
  }

  final form = GlobalKey<FormState>();
  AvatarDraft? picked;
  bool busy = false;
  bool picking = false;
  Future<void> pick([String? path]) async {
    if (busy || picking) return;
    picking = true;
    try {
      final f = await selectAvatar(context, droppedPath: path);
      if (mounted && f != null) {
        setState(() => picked = f);
      }
    } catch (e) {
      if (mounted) {
        message(context, '${tr('图片无法打开')} $e');
      }
    } finally {
      picking = false;
    }
  }

  Future<void> save({bool remove = false}) async {
    if (busy || (!remove && !form.currentState!.validate())) {
      return;
    }
    if (remove &&
        !await confirm(
          context,
          tr('删除角色“{}”？', widget.item!['name']),
          tr('头像和角色档案将被删除。已有约稿会解除角色关联，稿件、图片和金额都会保留。'),
        )) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = true);
    String? created;
    try {
      RowData? added;
      final id = data['id'];
      final old = widget.item?['avatar'];
      if (remove) {
        await widget.db.transaction((t) async {
          await t.delete('characters', where: 'id=?', whereArgs: [id]);
        });
      } else {
        if (picked != null) {
          created = 'avatar_${DateTime.now().microsecondsSinceEpoch}.img';
          await picked!.saveTo('${widget.folder.path}/$created');
          data['avatar'] = created;
        }
        if (id == null) {
          final newId = await widget.db.insert('characters', data);
          added = {...data, 'id': newId};
        } else {
          await widget.db.update(
            'characters',
            data,
            where: 'id=?',
            whereArgs: [id],
          );
        }
      }
      if (old != null && old != '' && (remove || old != data['avatar'])) {
        await discard(widget.folder, old);
      }
      if (mounted) {
        Navigator.pop(context, added);
      }
    } catch (e) {
      if (created != null) {
        await discard(widget.folder, created);
      }
      if (mounted) {
        setState(() => busy = false);
        message(context, '${tr('操作失败，请检查角色名是否重复。')} $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [data, picked?.id],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? tr('添加角色') : tr('角色档案')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(),
            child: Text(tr('保存')),
          ),
        ],
      ),
      body: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              avatar(widget.folder, data, picked: picked, radius: 46),
              if (widget.item != null)
                FutureBuilder<List<RowData>>(
                  future: orders,
                  builder: (_, s) {
                    if (!s.hasData) {
                      return const SizedBox.shrink();
                    }
                    return CharacterSummary(
                      s.data!
                          .where((o) => characterIds(o).contains(data['id']))
                          .toList(),
                    );
                  },
                ),
              Wrap(
                children: [
                  _avatarButton(busy, pick),
                  if (picked != null || data['avatar'] != '')
                    TextButton(
                      onPressed: () => setState(() {
                        picked = null;
                        data['avatar'] = '';
                      }),
                      child: Text(tr('移除头像')),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: data['name'] as String,
                onChanged: (s) => setState(() => data['name'] = s.trim()),
                validator: (v) => v!.trim().isEmpty ? tr('请输入角色名称') : null,
                maxLength: 60,
                decoration: InputDecoration(
                  labelText: tr('角色名称'),
                  border: OutlineInputBorder(),
                ),
              ),
              Align(alignment: Alignment.centerLeft, child: Text(tr('角色主题色'))),
              Palette(
                data['tint'] as int,
                (v) => setState(() => data['tint'] = v),
              ),
              if (widget.item != null) ...[
                FutureBuilder<List<RowData>>(
                  future: orders,
                  builder: (_, s) {
                    final rows = (s.data ?? []).where(
                      (o) => characterIds(o).contains(data['id']),
                    );
                    if (s.hasError) {
                      return Text(tr('读取失败'));
                    }
                    if (!s.hasData) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        if (rows.isNotEmpty) ListTile(title: Text(tr('关联约稿'))),
                        for (final o in rows)
                          ListTile(
                            onTap: () => openOrder(o),
                            trailing: const Icon(Icons.chevron_right),
                            title: Text('${o['title']}'),
                            subtitle: Text(
                              [
                                homeArtistLine(o),
                                displayOption('stage', o['stage']),
                              ].where((s) => s.isNotEmpty).join(' · '),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                TextButton(
                  onPressed: busy ? null : () => save(remove: true),
                  child: Text(
                    tr('删除角色'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
