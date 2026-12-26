part of 'main.dart';

const _hoshieVersion = '0.9.1';

String displayName(String value) =>
    value.trim().isEmpty ? 'Hoshie' : value.trim();

Widget profileAvatar(
  Directory folder,
  String name,
  String image, {
  AvatarDraft? picked,
  double radius = 34,
}) => avatar(
  folder,
  {'name': displayName(name), 'avatar': image, 'tint': avatarSeed},
  picked: picked,
  radius: radius,
);

const hoshieRepository = 'https://github.com/AsakawaRyou/Hoshie';

class ProfileHeader extends StatelessWidget {
  final Directory folder;
  final String name, image;
  final VoidCallback onEdit;
  const ProfileHeader(
    this.folder,
    this.name,
    this.image,
    this.onEdit, {
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 16, 22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            profileAvatar(folder, name, image, radius: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName(name),
                    key: const ValueKey('profile-name'),
                    textAlign: TextAlign.start,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('编辑个人资料'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 56, child: Icon(Icons.chevron_right)),
          ],
        ),
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  final Database db;
  final Directory folder;
  final VoidCallback? finish;
  final VoidCallback? back;
  final int initialMode;
  const ProfilePage(
    this.db,
    this.folder, {
    this.finish,
    this.back,
    this.initialMode = 0,
    super.key,
  });
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  String name = nickname;
  String image = personalImage;
  AvatarDraft? picked;
  bool busy = false;
  bool get first => widget.finish != null;
  Future<void> pick() async {
    try {
      final file = await selectAvatar(context);
      if (mounted && file != null) {
        setState(() => picked = file);
      }
    } catch (e) {
      if (mounted) {
        message(context, tr('读取图片失败'));
      }
    }
  }

  Future<void> save({bool skip = false}) async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    final previous = personalImage;
    final nextName = skip ? '' : name.trim();
    String nextImage = skip ? '' : image;
    String? created;
    try {
      if (!skip && picked != null) {
        nextImage = 'profile_${DateTime.now().microsecondsSinceEpoch}.img';
        created = nextImage;
        await picked!.saveTo('${widget.folder.path}/$nextImage');
      }
      await widget.db.transaction((t) async {
        if (first) {
          for (final e in {
            'autoExchange': autoExchange ? 1 : 0,
            'exchangeHours': exchangeHours,
            'theme': widget.initialMode,
            'monochrome': monochrome ? 1 : 0,
          }.entries) {
            await t.insert('settings', {
              'key': e.key,
              'value': e.value,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await t.insert('prefs', {
            'id': 1,
            'unit': unit,
            'seed': seed,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await t.insert('profile', {
          'id': 1,
          'nickname': nextName,
          'avatar': nextImage,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
    } catch (e) {
      if (created != null) {
        await discard(widget.folder, created);
      }
      if (mounted) {
        setState(() => busy = false);
        message(context, tr('保存失败'));
      }
      return;
    }
    nickname = nextName;
    personalImage = nextImage;
    initialized = true;
    if (previous != nextImage &&
        RegExp(r'^profile_[0-9]+\.img$').hasMatch(previous)) {
      await discard(widget.folder, previous);
    }
    if (!mounted) {
      return;
    }
    if (first) {
      widget.finish!();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: first ? const [] : [name.trim(), image, picked?.id],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        leading: first
            ? BackButton(onPressed: busy ? null : widget.back)
            : null,
        title: Text(tr('个人资料')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(skip: first),
            child: Text(tr(first ? '跳过' : '保存')),
          ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: profileAvatar(
                    widget.folder,
                    name,
                    image,
                    picked: picked,
                    radius: 48,
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton(onPressed: pick, child: Text(tr('选择头像'))),
                    if (picked != null || image.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() {
                          picked = null;
                          image = '';
                        }),
                        child: Text(tr('移除头像')),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                TextFormField(
                  initialValue: nickname,
                  maxLength: 32,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: tr('昵称'),
                    hintText: 'Hoshie',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => name = v),
                ),
                if (first) ...[
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy ? null : () => save(),
                    child: Text(tr('下一步')),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class SettingsPage extends StatefulWidget {
  final Home home;
  const SettingsPage(this.home, {super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with CloudSyncSurface<SettingsPage> {
  @override
  void onCloudReload() => setState(() {});

  late int mode = widget.home.mode;
  Future<void> showPage(Widget child) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => child),
    );
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = widget.home;
    return Scaffold(
      appBar: AppBar(title: Text(tr('设置'))),
      body: ListView(
        children: [
          ListTile(
            title: Text(tr('个性化外观')),
            subtitle: Text(
              '${styleName(monochrome)} · ${AppearancePicker.labels[mode]}',
            ),
            leading: monochrome
                ? const Icon(Icons.contrast)
                : CircleAvatar(radius: 12, backgroundColor: Color(seed)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(
              StylePage(home.db, mode, (n) {
                mode = n;
                home.changeMode(n);
              }),
            ),
          ),
          ListTile(
            title: Text(tr('语言')),
            subtitle: Text(languageNames[language]),
            leading: const Icon(Icons.language),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(LanguagePage(home.db, home.refreshLanguage)),
          ),
          ListTile(
            title: Text(tr('约稿设置')),
            leading: const Icon(Icons.tune),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(OrderSettingsPage(home.db, home.folder)),
          ),
          cloudTile(home),
          ListTile(
            title: Text(tr('备份与恢复')),
            leading: const Icon(Icons.backup_outlined),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(BackupPage(home)),
          ),
          const Divider(),
          ListTile(
            title: const Text('GitHub'),
            subtitle: const Text('AsakawaRyou/Hoshie'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openLink(context, hoshieRepository),
          ),
          ListTile(
            title: Text(tr('官网')),
            subtitle: const Text('hoshieapp.com'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openLink(context, 'https://hoshieapp.com/'),
          ),
          ListTile(
            title: Text(_updateText('title')),
            subtitle: const Text('Hoshie v$_hoshieVersion'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(const _UpdatesPage()),
          ),
        ],
      ),
    );
  }
}

class OrderSettingsPage extends StatefulWidget {
  final Database db;
  final Directory folder;
  const OrderSettingsPage(this.db, this.folder, {super.key});
  @override
  State<OrderSettingsPage> createState() => _OrderSettingsPageState();
}

class _OrderSettingsPageState extends State<OrderSettingsPage>
    with CloudSyncSurface<OrderSettingsPage> {
  @override
  void onCloudReload() => setState(() {});

  Future<void> showPage(Widget child) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => child),
    );
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('约稿设置'))),
    body: ListView(
      children: [
        ListTile(
          title: Text(tr('币种管理')),
          subtitle: Text("${tr('主要币种')} · $unit"),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showPage(CurrencyManager(widget.db)),
        ),
        ListTile(
          title: Text(tr('汇率换算')),
          subtitle: Text(tr(autoExchange ? '自动换算' : '手动输入')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showPage(ExchangePage(widget.db)),
        ),
        ListTile(
          title: Text(tr('约稿提醒')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showPage(const ReminderPage()),
        ),
        for (final e in {
          'platform': '约稿平台',
          'stage': '进度阶段',
          'tag': '标签管理',
        }.entries)
          ListTile(
            title: Text(tr(e.value)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(Catalog(widget.db, e.key)),
          ),
      ],
    ),
  );
}
