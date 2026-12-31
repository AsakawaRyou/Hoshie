part of 'main.dart';

Widget menu<T extends Object>(
  String label,
  T selected,
  Map<T, String> items,
  ValueChanged<T> onPick, {
  Map<T, int>? colors,
}) {
  Widget text(T k) {
    final tone = colors?[k];
    final label = Text(
      items[k] ?? tr('未设置'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (tone == null) {
      return label;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 5, backgroundColor: Color(tone)),
        const SizedBox(width: 8),
        Flexible(child: label),
      ],
    );
  }

  return Row(
    children: [
      Text(label),
      const SizedBox(width: 12),
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: PopupMenuButton<T>(
            onOpened: dismissEditorKeyboard,
            requestFocus: false,
            tooltip: label,
            initialValue: items.containsKey(selected) ? selected : null,
            constraints: const BoxConstraints(
              minWidth: 152,
              maxWidth: 232,
              maxHeight: 360,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            itemBuilder: (_) => [
              for (final k in items.keys)
                PopupMenuItem<T>(value: k, child: text(k)),
            ],
            onSelected: onPick,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 210, minHeight: 52),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: text(selected)),
                  const Icon(Icons.arrow_drop_down),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class Palette extends StatefulWidget {
  final int value;
  final ValueChanged<int> changed;
  const Palette(this.value, this.changed, {super.key});
  @override
  State<Palette> createState() => _PaletteState();
}

class _PaletteState extends State<Palette> {
  String hex(int n) => n.toRadixString(16).substring(2).toUpperCase();
  late final controller = TextEditingController(text: hex(widget.value));
  void select(int value) {
    controller.text = hex(value);
    context.findAncestorStateOfType<_DraftGuardState>()?.colorInput(false);
    widget.changed(value);
  }

  Future<void> pick() async {
    FocusScope.of(context).unfocus();
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _ColorPicker(Color(widget.value)),
    );
    if (mounted && value != null) select(value);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        children: [
          for (final n in [
            defaultSeed,
            0xff3ed9fd,
            0xff4278d9,
            0xff7861bb,
            0xffc877ad,
            0xffcd5548,
            0xffe3a237,
            0xff369b79,
            0xff53636a,
          ])
            IconButton(
              tooltip: '#${hex(n)}',
              onPressed: () => select(n),
              icon: CircleAvatar(
                radius: 15,
                backgroundColor: Color(n),
                child: n == widget.value
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: Color(n).computeLuminance() > .45
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
            ),
        ],
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: controller,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: InputDecoration(
          labelText: tr('自定义色值'),
          hintText: '#3ED9FD',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: tr('选择颜色'),
            onPressed: pick,
            icon: Icon(Icons.circle, color: Color(widget.value)),
          ),
        ),
        validator: (v) => valid(v!) ? null : tr('请输入六位十六进制色值'),
        onChanged: (v) {
          context.findAncestorStateOfType<_DraftGuardState>()?.colorInput(
            !valid(v),
          );
          if (valid(v)) {
            widget.changed(
              0xff000000 + int.parse(v.trim().replaceFirst('#', ''), radix: 16),
            );
          }
        },
      ),
    ],
  );
  bool valid(String v) => RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(v.trim());
}

class _ColorPicker extends StatefulWidget {
  final Color initial;
  const _ColorPicker(this.initial);
  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  @override
  Widget build(BuildContext context) {
    final color = hsv.toColor();
    final hue = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
    return AlertDialog(
      scrollable: true,
      title: Text(tr('选择颜色')),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 174,
              child: LayoutBuilder(
                builder: (_, box) {
                  void update(Offset point) => setState(() {
                    hsv = hsv
                        .withSaturation(
                          (point.dx / box.maxWidth).clamp(0.0, 1.0),
                        )
                        .withValue(
                          (1 - point.dy / box.maxHeight).clamp(0.0, 1.0),
                        );
                  });
                  return GestureDetector(
                    key: const ValueKey('color-plane'),
                    onTapDown: (d) => update(d.localPosition),
                    onPanUpdate: (d) => update(d.localPosition),
                    child: Stack(
                      clipBehavior: Clip.none,
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: LinearGradient(
                              colors: [Colors.white, hue],
                            ),
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.all(Radius.circular(10)),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black],
                            ),
                          ),
                        ),
                        Positioned(
                          left: hsv.saturation * box.maxWidth - 9,
                          top: (1 - hsv.value) * box.maxHeight - 9,
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: const [
                                BoxShadow(color: Colors.black54, blurRadius: 3),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(tr('色相')),
                Expanded(
                  child: Slider(
                    value: hsv.hue,
                    max: 360,
                    activeColor: hue,
                    onChanged: (v) => setState(() => hsv = hsv.withHue(v)),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(radius: 13, backgroundColor: color),
                const SizedBox(width: 10),
                Text(
                  '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, color.toARGB32()),
          child: Text(tr('确认')),
        ),
      ],
    );
  }
}

class CurrencyPage extends StatefulWidget {
  final Database db;
  final VoidCallback refresh;
  final VoidCallback? back;
  const CurrencyPage(this.db, this.refresh, {this.back, super.key});
  @override
  State<CurrencyPage> createState() => _CurrencyPageState();
}

class _CurrencyPageState extends State<CurrencyPage> {
  String currency = unit;
  Future<void> custom([String? code]) async {
    final added = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) => CustomUnitPage(widget.db, code: code),
      ),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      if (added != null && added.isNotEmpty && code == null) {
        currency = added;
      }
      if (!units.containsKey(currency)) {
        currency = unit;
      }
    });
  }

  void save() {
    if (initialized) return;
    unit = currency;
    widget.refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: widget.back),
      title: Text(tr('选择主要币种')),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tr('初始化完成后无法更改主要币种，请谨慎选择。')),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final e in units.entries)
                  ListTile(
                    title: Text(unitLabel(e.key)),
                    leading: SizedBox(width: 42, child: Text(e.key)),
                    selected: e.key == currency,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e.key == currency) const Icon(Icons.check),
                        if (!builtinUnits.containsKey(e.key))
                          IconButton(
                            tooltip: tr('编辑'),
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => custom(e.key),
                          ),
                      ],
                    ),
                    onTap: () => setState(() => currency = e.key),
                  ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(tr('自定义币种')),
                  onTap: () => custom(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: save, child: Text(tr('下一步'))),
            ),
          ),
        ],
      ),
    ),
  );
}

class StylePage extends StatefulWidget {
  final Database db;
  final int mode;
  final ValueChanged<int> apply;
  final VoidCallback? back;
  const StylePage(this.db, this.mode, this.apply, {this.back, super.key});
  @override
  State<StylePage> createState() => _StylePageState();
}

class _StylePageState extends State<StylePage> {
  _HoshieState? get desktop =>
      _windows ? context.findAncestorStateOfType<_HoshieState>() : null;
  void change(VoidCallback update) {
    setState(update);
    desktop?.previewStyle((selected, color, mono, font));
  }

  late WindowsFont customFont =
      desktop?.widget.storage?.font ?? WindowsFont.system;
  late bool useCustomFont = customFont.path != null;
  WindowsFont get font => useCustomFont ? customFont : WindowsFont.system;
  bool choosingFont = false;
  Future<void> pickFont() async {
    if (choosingFont || saving) return;
    setState(() => choosingFont = true);
    try {
      final chosen = await WindowsFont.pick();
      if (mounted && chosen != null) {
        change(() {
          customFont = chosen;
          useCustomFont = true;
        });
      }
    } catch (_) {
      if (mounted) message(context, tr('无法加载字体'));
    } finally {
      if (mounted) setState(() => choosingFont = false);
    }
  }

  Widget fontPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('字体')),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr('跟随系统'))),
            ButtonSegment(value: true, label: Text(tr('自定义字体'))),
          ],
          selected: {useCustomFont},
          onSelectionChanged: saving || choosingFont
              ? null
              : (values) {
                  if (values.single && customFont.path == null) {
                    pickFont();
                  } else {
                    change(() => useCustomFont = values.single);
                  }
                },
        ),
        if (useCustomFont || choosingFont)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.font_download_outlined),
            title: Text(font.path ?? tr('选择字体文件'), softWrap: true),
            subtitle: Text(tr('若选择的自定义字体文件被更改路径、被移除或因其他情况导致无法访问时将使用系统默认字体')),
            trailing: IconButton(
              tooltip: tr('选择字体文件'),
              onPressed: saving || choosingFont ? null : pickFont,
              icon: const Icon(Icons.folder_open_outlined),
            ),
            onTap: saving || choosingFont ? null : pickFont,
          ),
      ],
    );
  }

  late int selected = widget.mode;
  bool mono = monochrome;
  bool get first => widget.back != null;
  int color = seed;
  final form = GlobalKey<FormState>();
  bool saving = false;
  Future<void> save() async {
    if (saving || choosingFont || !form.currentState!.validate()) return;
    final storage = desktop?.widget.storage;
    final fontChanged =
        storage != null &&
        (font.path != storage.font.path || font.family != storage.font.family);
    final styleChanged =
        selected != widget.mode ||
        mono != monochrome ||
        (!mono && color != seed);
    setState(() => saving = true);
    try {
      // Font-only edits must not write to the synchronized settings tables.
      if (!first && (!fontChanged || styleChanged)) {
        await widget.db.transaction((t) async {
          if (!mono && color != seed) {
            await t.update('prefs', {'seed': color}, where: 'id=1');
          }
          if (mono != monochrome) {
            if (mono) {
              await t.insert('settings', {
                'key': 'monochrome',
                'value': 1,
              }, conflictAlgorithm: ConflictAlgorithm.replace);
            } else {
              await t.delete(
                'settings',
                where: 'key=?',
                whereArgs: ['monochrome'],
              );
            }
          }
          await t.insert('settings', {
            'key': 'theme',
            'value': selected,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        });
      }
      if (fontChanged) {
        await font.save(storage.fontDirectory);
        storage.font = font;
      }
      monochrome = mono;
      if (!mono) seed = color;
      if (!mounted) {
        return;
      }
      widget.apply(selected);
      if (!first) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        message(context, tr('无法保存'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = selected == 0
        ? MediaQuery.platformBrightnessOf(context)
        : selected == 1
        ? Brightness.light
        : Brightness.dark;
    return PopScope<Object?>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) desktop?.previewStyle(null);
      },
      child: Theme(
        data: hoshieTheme(
          brightness,
          previewSeed: color,
          previewMonochrome: mono,
          font: font,
        ),
        child: _DraftGuard(
          values: first
              ? const []
              : [
                  selected,
                  mono,
                  if (!mono) color,
                  if (_windows) font.path,
                  if (_windows) font.family,
                ],
          busy: saving,
          child: Scaffold(
            appBar: AppBar(
              title: Text(tr('个性化外观')),
              leading: first ? BackButton(onPressed: widget.back) : null,
              actions: [
                if (!first)
                  TextButton(
                    onPressed: saving ? null : save,
                    child: Text(tr('保存')),
                  ),
              ],
            ),
            bottomNavigationBar: first
                ? SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton(
                        onPressed: save,
                        child: Text(tr('下一步')),
                      ),
                    ),
                  )
                : null,
            body: AbsorbPointer(
              absorbing: saving,
              child: Form(
                key: form,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('主题风格')),
                      const SizedBox(height: 12),
                      ThemeStylePicker(
                        mono: mono,
                        seed: color,
                        onChange: (value) {
                          FocusScope.of(context).unfocus();
                          form.currentContext
                              ?.findAncestorStateOfType<_DraftGuardState>()
                              ?.colorInput(false);
                          change(() => mono = value);
                        },
                      ),
                      const SizedBox(height: 28),
                      Text(tr('显示模式')),
                      const SizedBox(height: 12),
                      AppearancePicker(
                        mode: selected,
                        onChange: (v) => change(() => selected = v),
                      ),
                      if (_windows) ...[
                        const SizedBox(height: 28),
                        fontPicker(),
                      ],
                      if (!mono) ...[
                        const SizedBox(height: 28),
                        Text(tr('应用主题色')),
                        const SizedBox(height: 10),
                        Palette(color, (v) => change(() => color = v)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Map<String, String> get unitNames => {
  for (final e in units.entries) e.key: '${e.key}  ${unitLabel(e.key)}',
};

Future<bool> _confirmOptionRemoval(BuildContext context, RowData row) => confirm(
  context,
  tr('删除“{}”？', choiceName(row)),
  tr(
    row['category'] == 'tag' ? '此标签会从所有约稿中移除，约稿将保留。' : '已关联约稿的选项需要先解除关联。',
  ),
);

class _OptionRemovalBlocked implements Exception {
  final String reason;
  const _OptionRemovalBlocked(this.reason);
}

String _optionFailure(Object error, {required bool remove}) {
  if (error is _OptionRemovalBlocked) return tr(error.reason);
  if (!remove &&
      error is DatabaseException &&
      error.isUniqueConstraintError('options.category, options.name')) {
    return tr('名称已存在');
  }
  return tr('操作失败，请稍后重试');
}

Future<void> _deleteOption(Transaction t, RowData row) async {
  final group = row['category'] as String;
  if (group == 'stage' && options(group).length == 1) {
    throw const _OptionRemovalBlocked('至少保留一个阶段');
  }
  if (group != 'tag' &&
      (await t.query(
        'orders',
        where: group == 'stage' ? 'stage=?' : 'platform=?',
        whereArgs: [row['name']],
        limit: 1,
      )).isNotEmpty) {
    throw const _OptionRemovalBlocked('请先修改使用该选项的约稿');
  }
  await t.delete('options', where: 'id=?', whereArgs: [row['id']]);
}

class Catalog extends StatefulWidget {
  final Database db;
  final Directory folder;
  final String group;
  const Catalog(this.db, this.folder, this.group, {super.key});
  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> with CloudSyncSurface<Catalog> {
  @override
  bool get allowsCloudPull => false;
  @override
  bool get allowsCloudUpload => !saving;

  Future<void> related(RowData row) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _LinkedOrders(widget.db, widget.folder, row),
      ),
    );
    // An order editor can create new tags.
    if (mounted) setState(() {});
  }

  Future<void> remove(RowData row) async {
    if (saving || !await _confirmOptionRemoval(context, row) || !mounted) return;
    setState(() => saving = true);
    try {
      await widget.db.transaction((t) => _deleteOption(t, row));
      choices = choices.where((o) => o['id'] != row['id']).toList();
      cloudRunner.requestUpload();
    } catch (e) {
      if (mounted) message(context, _optionFailure(e, remove: true));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> edit([RowData? row]) async {
    await Navigator.push(
      context,
      MaterialPageRoute<int>(
        builder: (_) => OptionEditor(widget.db, widget.group, row),
      ),
    );
    await loadConfig(widget.db);
    if (mounted) {
      setState(() {});
    }
  }

  bool saving = false;
  Future<void> move(int from, int to) async {
    if (saving) {
      return;
    }
    final category = widget.group;
    final before = choices;
    final rows = options(category);
    final target = to;
    if (from == target) {
      return;
    }
    rows.insert(target, rows.removeAt(from));
    final ranked = <RowData>[
      for (int i = 0; i < rows.length; i++) {...rows[i], 'rank': i},
    ];
    setState(() {
      saving = true;
      choices = [
        ...before.where((row) => row['category'] != category),
        ...ranked,
      ];
    });
    try {
      await widget.db.transaction((t) async {
        for (final row in ranked) {
          final count = await t.update(
            'options',
            {'rank': row['rank']},
            where: 'id=? AND category=?',
            whereArgs: [row['id'], category],
          );
          if (count != 1) {
            throw StateError('Missing option');
          }
        }
      });
      cloudRunner.requestUpload();
    } catch (_) {
      choices = before;
      if (mounted) {
        message(context, tr('保存失败'));
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = options(widget.group);
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            tr(
              widget.group == 'tag'
                  ? '标签管理'
                  : widget.group == 'stage'
                  ? '进度阶段'
                  : '约稿平台',
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: saving ? null : () => edit(),
          child: const Icon(Icons.add),
        ),
        body: widget.group == 'tag' && rows.isEmpty
            ? Center(child: Text(tr('暂无标签')))
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                onReorderItem: move,
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final o = rows[i];
                  final key = ValueKey(o['id']);
                  final tile = ListTile(
                    leading: widget.group == 'tag' || o['tint'] == null
                        ? null
                        : CircleAvatar(
                            radius: 5,
                            backgroundColor: Color(o['tint'] as int),
                          ),
                    minLeadingWidth: 10,
                    title: widget.group == 'tag'
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: OrderTagChip(o),
                          )
                        : Text(choiceName(o)),
                    subtitle: o['kind'] == null
                        ? null
                        : Text(tr(o['kind'] as String)),
                    onTap: saving ? null : () => edit(o),
                    trailing: ReorderableDragStartListener(
                      index: i,
                      enabled: !saving,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  );
                  if (saving || widget.group == 'stage') {
                    return KeyedSubtree(key: key, child: tile);
                  }
                  return _rowMenu(
                    context,
                    key: key,
                    related: () => related(o),
                    edit: () => edit(o),
                    remove: () => remove(o),
                    child: tile,
                  );
                },
              ),
      ),
    );
  }
}

class OptionEditor extends StatefulWidget {
  final Database db;
  final String group;
  final RowData? row;
  const OptionEditor(this.db, this.group, this.row, {super.key});
  @override
  State<OptionEditor> createState() => _OptionEditorState();
}

class _OptionEditorState extends State<OptionEditor> {
  late String name = widget.row == null ? '' : choiceName(widget.row!);
  late String type = widget.row?['kind'] as String? ?? '进行中';
  late int tint = widget.row?['tint'] as int? ?? seed;
  bool get stage => widget.group == 'stage';
  final form = GlobalKey<FormState>();
  bool busy = false;
  Future<void> save({bool remove = false}) async {
    if (busy || (!remove && !form.currentState!.validate())) {
      return;
    }
    if (remove && !await _confirmOptionRemoval(context, widget.row!)) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      int? newId;
      final g = widget.group;
      final old = widget.row;
      final stored = old != null && name.trim() == choiceName(old)
          ? old['name'] as String
          : name.trim();
      final fields = {
        'category': g,
        'name': stored,
        'kind': stage ? type : null,
        'tint': stage ? null : tint,
        'rank':
            old?['rank'] ??
            (options(g).isEmpty ? 0 : (options(g).last['rank'] as int) + 1),
      };
      await widget.db.transaction((t) async {
        if (old == null) {
          newId = await t.insert('options', fields);
          return;
        }
        if (remove) {
          await _deleteOption(t, old);
        } else {
          await t.update(
            'options',
            fields,
            where: 'id=?',
            whereArgs: [old['id']],
          );
          if (g != 'tag') {
            await t.update(
              'orders',
              {g: stored},
              where: '$g=?',
              whereArgs: [old['name']],
            );
          }
        }
      });
      cloudRunner.requestUpload();
      if (mounted) {
        Navigator.pop(context, newId);
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        message(context, _optionFailure(e, remove: remove));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [name, type, tint],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.group == 'tag'
              ? tr(widget.row == null ? '新建标签' : '编辑标签')
              : stage
              ? tr('进度阶段')
              : tr('约稿平台'),
        ),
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
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              TextFormField(
                initialValue: name,
                maxLength: 28,
                onChanged: (s) => setState(() => name = s),
                validator: (v) => v!.trim().isEmpty ? tr('请输入名称') : null,
                decoration: InputDecoration(
                  labelText: tr('名称'),
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.group == 'tag')
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: OrderTagChip({
                    'name': name.trim().isEmpty ? tr('标签') : name.trim(),
                    'tint': tint,
                  }),
                ),
              if (stage) ...[
                menu(tr('统计归类'), type, {
                  for (final s in classes) s: tr(s),
                }, (s) => setState(() => type = s)),
                Text(tr('修改归类会同步影响历史约稿的首页统计。')),
              ] else
                Palette(tint, (v) => setState(() => tint = v)),
              if (widget.row != null)
                TextButton(
                  onPressed: busy ? null : () => save(remove: true),
                  child: Text(tr('删除')),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('删除')),
          ),
        ],
      ),
    ) ??
    false;
