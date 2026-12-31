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
  final bool overview;
  const CharacterPage(
    this.db,
    this.folder,
    this.item, {
    this.paletteIndex = 0,
    super.key,
  }) : overview = false;
  const CharacterPage.overview(
    this.db,
    this.folder,
    RowData character, {
    super.key,
  }) : item = character,
      paletteIndex = 0,
      overview = true;
  @override
  State<CharacterPage> createState() => _CharacterPageState();
}

class _CharacterPageState extends State<CharacterPage>
    with CloudSyncSurface<CharacterPage> {
  // The overview can delete linked orders; edits upload after saving.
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
  late RowData data = Map.of(
    widget.item ??
        <String, Object?>{
          'avatar': '',
          'tint': swatches[widget.paletteIndex % swatches.length],
          'name': '',
        },
  );
  List<RowData>? linked;
  Timer? retryTimer;
  bool failed = false;
  bool syncAfterRefresh = false;
  bool opening = false;

  @override
  void initState() {
    super.initState();
    if (widget.overview) loadOverview();
  }

  @override
  void dispose() {
    retryTimer?.cancel();
    super.dispose();
  }

  void refreshOverview() {
    retryTimer?.cancel();
    setState(() {
      linked = null;
      failed = false;
    });
    loadOverview();
  }

  Future<void> loadOverview([int attempt = 0]) async {
    final id = widget.item!['id'];
    final List<RowData> orders;
    try {
      final found = await widget.db.query(
        'characters',
        where: 'id=?',
        whereArgs: [id],
      );
      if (!mounted) return;
      if (found.isEmpty) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        } else {
          setState(() => failed = true);
        }
        return;
      }
      orders = await readOrders(widget.db);
      if (!mounted) return;
      final rows = orders.where((o) => characterIds(o).contains(id)).toList();
      setState(() {
        data = found.single;
        linked = rows;
      });
    } catch (_) {
      if (!mounted) return;
      const delays = [Duration(milliseconds: 300), Duration(milliseconds: 600)];
      if (attempt < delays.length) {
        retryTimer = Timer(
          delays[attempt],
          () => loadOverview(attempt + 1),
        );
      } else {
        setState(() => failed = true);
      }
      return;
    }
    if (syncAfterRefresh) {
      syncAfterRefresh = false;
      try {
        await syncEvents(await fullCalendar(widget.db, orders), orders);
      } catch (_) {
        if (mounted) message(context, tr('提醒设置失败'));
      }
    }
  }

  Future<void> editCharacter() async {
    if (opening || linked == null) return;
    opening = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => CharacterPage(widget.db, widget.folder, data),
        ),
      );
      if (mounted) refreshOverview();
    } catch (_) {
      if (mounted) message(context, tr('读取失败'));
    } finally {
      opening = false;
    }
  }

  Future<void> openOrder(RowData item) async {
    if (opening || linked == null) {
      return;
    }
    opening = true;
    FocusScope.of(context).unfocus();
    try {
      final people = await alphabetical(await widget.db.query('characters'));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Details(widget.db, widget.folder, people, item),
        ),
      );
      if (mounted) {
        syncAfterRefresh = true;
        refreshOverview();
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
    } catch (_) {
      if (mounted) {
        message(context, tr('图片无法打开'));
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
        !await _confirmRemoval(context, _ItemKind.character, widget.item!)) {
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
      if (id != null) cloudRunner.requestUpload();
      if (mounted) {
        Navigator.pop(context, added);
      }
    } catch (e) {
      if (created != null) {
        await discard(widget.folder, created);
      }
      if (mounted) {
        setState(() => busy = false);
        final duplicate =
            !remove &&
            e is DatabaseException &&
            e.isUniqueConstraintError('characters.name');
        message(context, tr(duplicate ? '角色名已存在' : '操作失败，请稍后重试'));
      }
    }
  }

  Widget orderTile(RowData order) => ListTile(
    onTap: () => openOrder(order),
    trailing: const Icon(Icons.chevron_right),
    title: Text('${order['title']}'),
    subtitle: Text(
      [
        homeArtistLine(order),
        displayOption('stage', order['stage']),
      ].where((s) => s.isNotEmpty).join(' · '),
    ),
  );

  Widget overview(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        linked == null ? tr('角色档案') : data['name'] as String,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        IconButton(
          tooltip: tr('编辑角色'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: linked == null ? null : editCharacter,
        ),
      ],
    ),
    body: overviewBody(),
  );

  Widget overviewBody() {
    final rows = linked;
    if (failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('读取失败')),
            TextButton(onPressed: refreshOverview, child: Text(tr('重试'))),
          ],
        ),
      );
    }
    if (rows == null) return const Center(child: CircularProgressIndicator());
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      itemCount: 1 + rows.length,
      itemBuilder: (context, index) {
        if (index > 0) return orderTile(rows[index - 1]);
        return Column(
          children: [
            avatar(widget.folder, data, radius: 46),
            CharacterSummary(
              rows,
              onSelect: (filter) => _showRelatedOrders(
                context,
                filter,
                'characters',
                data['id'] as int,
              ),
            ),
            if (rows.isNotEmpty) ListTile(title: Text(tr('关联约稿'))),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.overview ? overview(context) : editor();

  Widget editor() => _DraftGuard(
    values: [data, picked?.id],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? tr('添加角色') : tr('编辑角色')),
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
              if (widget.item != null)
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
          ),
        ),
      ),
    ),
  );
}
