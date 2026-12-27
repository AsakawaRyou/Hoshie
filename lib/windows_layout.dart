part of 'main.dart';

// Only the foreground page can own the native drop target. A crop page,
// confirmation dialog or busy operation temporarily releases it.
class _FileDrop extends StatefulWidget {
  final bool enabled;
  final Future<void> Function(String) onDrop;
  final Widget child;
  const _FileDrop({
    required this.enabled,
    required this.onDrop,
    required this.child,
  });
  @override
  State<_FileDrop> createState() => _FileDropState();
}

class _FileDropState extends State<_FileDrop> {
  static const channel = OptionalMethodChannel('hoshie/files');
  static _FileDropState? owner;
  bool handling = false;

  void update() {
    if (!Platform.isWindows) return;
    final active =
        widget.enabled && !handling && ModalRoute.isCurrentOf(context) == true;
    if (!active) {
      release();
    } else if (owner != this) {
      owner = this;
      channel.setMethodCallHandler(receive);
      channel.invokeMethod<void>('accept', true);
    }
  }

  void release() {
    if (owner != this) return;
    owner = null;
    channel.setMethodCallHandler(null);
    channel.invokeMethod<void>('accept', false);
  }

  Future<void> receive(MethodCall call) async {
    if (call.method != 'drop' ||
        owner != this ||
        !mounted ||
        handling ||
        !widget.enabled ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    handling = true;
    release();
    try {
      await widget.onDrop(call.arguments as String);
    } finally {
      handling = false;
      if (mounted) update();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    update();
  }

  @override
  void didUpdateWidget(_FileDrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    update();
  }

  @override
  void dispose() {
    release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _windowChannel = OptionalMethodChannel('hoshie/window');

class _WindowChrome extends StatefulWidget {
  final Widget child;
  const _WindowChrome(this.child);

  @override
  State<_WindowChrome> createState() => _WindowChromeState();
}

class _WindowChromeState extends State<_WindowChrome> {
  List<Object>? previous;
  Locale? previousLocale;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (previousLocale != locale) {
      previousLocale = locale;
      _windowChannel.invokeMethod<void>('trayLabels', [
        tr('显示主窗口'),
        tr('退出 Hoshie'),
      ]);
    }
    final c = Theme.of(context).colorScheme;
    int rgb(Color color) => color.toARGB32() & 0xffffff;
    final style = <Object>[
      c.brightness == Brightness.dark,
      MediaQuery.highContrastOf(context),
      rgb(c.surfaceContainerLow),
      rgb(c.onSurface),
      rgb(Color.lerp(c.surfaceContainerLow, c.primary, .18)!),
    ];
    if (!listEquals(previous, style)) {
      previous = style;
      _windowChannel.invokeMethod<void>('styleCaption', style);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

final _windowIcon = _windowChannel.invokeMethod<Uint8List>('appIcon');

const _destinations = [
  (Icons.home_outlined, Icons.home),
  (Icons.assignment_outlined, Icons.assignment),
  (Icons.people_outline, Icons.people),
  (Icons.brush_outlined, Icons.brush),
  (Icons.account_circle_outlined, Icons.account_circle),
];

int _directoryColumns(double width) =>
    _windows ? ((width + 12) / 210).floor().clamp(2, 6) : 2;

class _CollapsedLogo extends StatefulWidget {
  final Widget logo;
  final VoidCallback expand;
  const _CollapsedLogo(this.logo, this.expand);
  @override
  State<_CollapsedLogo> createState() => _CollapsedLogoState();
}

class _CollapsedLogoState extends State<_CollapsedLogo> {
  bool hovered = false, focused = false;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr('展开侧栏'),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('expand-sidebar'),
        onTap: widget.expand,
        onHover: (value) => setState(() => hovered = value),
        onFocusChange: (value) => setState(() => focused = value),
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: 46,
          child: hovered || focused
              ? const Icon(Icons.menu_rounded, size: 23)
              : widget.logo,
        ),
      ),
    ),
  );
}

class _DesktopSidebar extends StatelessWidget {
  static double widthFor(bool expanded) => expanded ? 212 : 84;
  final List<String> names;
  final int selected;
  final bool expanded;
  final ValueChanged<int> select;
  final VoidCallback settings;
  final VoidCallback? toggle;
  final bool mono;
  const _DesktopSidebar(
    this.names,
    this.selected,
    this.expanded,
    this.select,
    this.settings,
    this.toggle,
    this.mono,
  );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget item(
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool active = false,
    }) {
      final ink = active ? c.primary : c.onSurfaceVariant;
      final radius = BorderRadius.circular(12);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Tooltip(
          message: expanded ? '' : label,
          child: Semantics(
            selected: active,
            button: true,
            label: expanded ? null : label,
            child: Material(
              borderRadius: radius,
              color: active
                  ? (mono ? c.surfaceContainerHighest : c.secondaryContainer)
                  : Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 16 : 0,
                    vertical: 13,
                  ),
                  child: Row(
                    mainAxisAlignment: expanded
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 22, color: ink),
                      if (expanded) ...[
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: ink,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget destination(int i) => item(
      names[i],
      i == selected ? _destinations[i].$2 : _destinations[i].$1,
      () => select(i),
      active: i == selected,
    );

    final logo = SizedBox.square(
      dimension: 46,
      child: FutureBuilder<Uint8List?>(
        future: _windowIcon,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) {
            return const SizedBox.shrink();
          }
          return Image.memory(
            bytes,
            filterQuality: FilterQuality.high,
            excludeFromSemantics: true,
          );
        },
      ),
    );
    return SizedBox(
      key: const ValueKey('desktop-sidebar'),
      width: widthFor(expanded),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          expanded ? 16 : 12,
          24,
          expanded ? 16 : 12,
          20,
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.only(left: expanded ? 4 : 0, bottom: 24),
              child: Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  if (expanded || toggle == null)
                    logo
                  else
                    _CollapsedLogo(logo, toggle!),
                  if (expanded) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Hoshie',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                decoration: TextDecoration.none,
                                fontWeight: FontWeight.w700,
                                fontSize: 22,
                                letterSpacing: -.6,
                                color: c.onSurface,
                              ),
                        ),
                      ),
                    ),
                    Material(
                      color: Colors.transparent,
                      child: IconButton(
                        tooltip: tr('收起侧栏'),
                        icon: Icon(
                          Icons.menu_open_rounded,
                          size: 20,
                          color: c.onSurfaceVariant,
                        ),
                        onPressed: toggle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                primary: false,
                children: [
                  for (int i = 0; i < names.length - 1; i++) destination(i),
                ],
              ),
            ),
            destination(names.length - 1),
            item(
              tr('设置'),
              Icons.settings_outlined,
              settings,
              active: selected == 5,
            ),
          ],
        ),
      ),
    );
  }
}

List<String> get _pageNames => [
  tr('首页'),
  tr('约稿'),
  tr('角色'),
  tr('画师'),
  tr('我的'),
];

Widget _desktopRow(Widget child) => !_windows
    ? child
    : Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );

void _syncMessage(BuildContext context, String text) =>
    message(context, text, desktopPill: true);

bool _showSidebar(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 760 && size.height >= 490;
}

// Keep the navigator window-sized. Only page routes get a sidebar, so
// dialogs and their barriers share the full window and menus stay anchored.
class _DesktopShell extends StatefulWidget {
  final GlobalKey<_HomeState> home;
  final ValueNotifier<int> selected;
  final bool enabled, mono;
  final Widget child;
  const _DesktopShell(
    this.home,
    this.selected,
    this.enabled,
    this.mono,
    this.child,
  );
  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell> {
  bool expanded = true;
  final _notice = ValueNotifier<String?>(null);
  Timer? _dismiss;
  void showNotice(String text) {
    _dismiss?.cancel();
    _notice.value = text;
    _dismiss = Timer(_noticeDuration, () => _notice.value = null);
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    _notice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rail = widget.enabled && _showSidebar(context);
    final wide = expanded && MediaQuery.sizeOf(context).width >= 1020;
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return _DesktopScope(
      shell: widget,
      expanded: expanded,
      toggle: () => setState(() => expanded = !expanded),
      // One notice host outside the navigator avoids Scaffold snack bar flights.
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          IgnorePointer(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                rail ? _DesktopSidebar.widthFor(wide) + 16 : 16,
                0,
                rail ? 30 : 16,
                rail ? 32 : 100,
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ValueListenableBuilder<String?>(
                  valueListenable: _notice,
                  builder: (context, text, _) => AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    child: text == null
                        ? const SizedBox.shrink()
                        : ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 540),
                            child: Material(
                              key: const ValueKey('desktop-notice'),
                              elevation: 5,
                              shape: StadiumBorder(
                                side: dark
                                    ? BorderSide(color: colors.outlineVariant)
                                    : BorderSide.none,
                              ),
                              color: dark
                                  ? colors.surfaceContainer
                                  : colors.inverseSurface,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 13,
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    text,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: dark
                                              ? colors.onSurface
                                              : colors.onInverseSurface,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopScope extends InheritedWidget {
  final _DesktopShell shell;
  final bool expanded;
  final VoidCallback toggle;
  const _DesktopScope({
    required this.shell,
    required this.expanded,
    required this.toggle,
    required super.child,
  });
  @override
  bool updateShouldNotify(_DesktopScope oldWidget) =>
      shell != oldWidget.shell || expanded != oldWidget.expanded;

  Widget frame(BuildContext context, Widget page) {
    final rail = shell.enabled && _showSidebar(context);
    final compact = MediaQuery.sizeOf(context).width < 1020;
    void select(int index) => shell.home.currentState?._selectDesktop(index);
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1560),
          child: Row(
            children: [
              if (rail)
                ValueListenableBuilder(
                  valueListenable: shell.selected,
                  builder: (_, index, _) => _DesktopSidebar(
                    _pageNames,
                    index,
                    expanded && !compact,
                    select,
                    () => select(5),
                    compact ? null : toggle,
                    shell.mono,
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: rail
                      ? const EdgeInsets.fromLTRB(0, 14, 14, 14)
                      : EdgeInsets.zero,
                  child: ClipRRect(
                    borderRadius: rail ? appCorners(22) : BorderRadius.zero,
                    child: page,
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

class _DesktopSetup extends StatelessWidget {
  final Widget child;
  final int step;
  const _DesktopSetup(this.child, this.step);
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final labels = [
      tr('语言'),
      tr('主要币种'),
      tr('汇率换算'),
      tr('个性化外观'),
      tr('个人资料'),
      _c('sync'),
    ];
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 850 && size.height >= 540;
    return ColoredBox(
      key: const ValueKey('setup-background'),
      color: c.surfaceContainerLow,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? 960 : 650,
            maxHeight: 760,
          ),
          child: Padding(
            padding: EdgeInsets.all(wide ? 24 : 0),
            child: Material(
              color: c.surfaceContainer,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(wide ? 22 : 0),
              child: Row(
                children: [
                  if (wide)
                    SizedBox(
                      width: 246,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 24,
                        ),
                        children: [
                          Row(
                            children: [
                              FutureBuilder(
                                future: _windowIcon,
                                builder: (_, snap) =>
                                    snap.hasData && snap.data!.isNotEmpty
                                    ? Image.memory(
                                        snap.data!,
                                        width: 56,
                                        height: 56,
                                      )
                                    : const SizedBox.square(dimension: 56),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Hoshie',
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          for (final (i, label) in labels.indexed)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: ListTile(
                                key: i == step
                                    ? const ValueKey('setup-active-step')
                                    : null,
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                tileColor: i == step
                                    ? Color.alphaBlend(
                                        c.primary.withAlpha(26),
                                        c.surfaceContainer,
                                      )
                                    : null,
                                leading: Icon(
                                  i < step
                                      ? Icons.check_circle
                                      : i == step
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 20,
                                  color: i <= step ? c.primary : c.outline,
                                ),
                                title: Text(
                                  label,
                                  style: TextStyle(
                                    color: c.onSurface,
                                    fontWeight: i == step
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        if (!wide)
                          LinearProgressIndicator(
                            value: (step + 1) / labels.length,
                          ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) => MediaQuery(
                              data: MediaQuery.of(context)
                                  .copyWith(size: box.biggest),
                              child: child,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowsTransitions extends PageTransitionsBuilder {
  const _WindowsTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final shell = context.dependOnInheritedWidgetOfExactType<_DesktopScope>();
    final page = route.isFirst || route.settings.name == '/settings'
        ? child
        : LayoutBuilder(
            builder: (context, box) => MediaQuery(
              data: MediaQuery.of(context).copyWith(size: box.biggest),
              child: child,
            ),
          );
    final frame = shell?.frame(context, page) ?? page;
    if (route.isFirst) return frame;
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
      child: frame,
    );
  }
}

class _StorageOptions extends StatelessWidget {
  final WindowsStorageChoice storage;
  final bool program;
  final int locale;
  final ValueChanged<bool>? change;
  const _StorageOptions(this.storage, this.program, this.locale, this.change);
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final exe in [false, true])
        ListTile(
          selected: program == exe,
          leading: Icon(
            program == exe
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
          ),
          title: Text(translations[exe ? '程序所在目录' : 'Appdata 目录']![locale]),
          subtitle: Text((exe ? storage.portable : storage.roaming).path),
          onTap: change == null ? null : () => change!(exe),
        ),
    ],
  );
}

class _WindowsFirstLaunch extends StatefulWidget {
  final WindowsStorageChoice storage;
  const _WindowsFirstLaunch(this.storage);
  @override
  State<_WindowsFirstLaunch> createState() => _WindowsFirstLaunchState();
}

class _WindowsFirstLaunchState extends State<_WindowsFirstLaunch> {
  Hoshie? ready;
  Future<void> start(int lang, bool program) async {
    final folder = await widget.storage.firstDirectory(program);
    final app = await _openHoshie(folder, widget.storage, firstLanguage: lang);
    await widget.storage.select(program);
    if (!mounted) {
      await app.db.close();
      return;
    }
    setState(() => ready = app);
  }

  @override
  Widget build(BuildContext context) =>
      ready ??
      MaterialApp(
        title: 'Hoshie',
        debugShowCheckedModeBanner: false,
        localizationsDelegates: _localizations,
        supportedLocales: locales,
        locale: locales[language],
        theme: hoshieTheme(Brightness.light, font: widget.storage.font),
        darkTheme: hoshieTheme(Brightness.dark, font: widget.storage.font),
        home: _WindowChrome(
          _DesktopSetup(LanguagePage.firstLaunch(widget.storage, start), 0),
        ),
      );
}

class _StartupSettings extends StatefulWidget {
  const _StartupSettings();
  @override
  State<_StartupSettings> createState() => _StartupSettingsState();
}

class _StartupSettingsState extends State<_StartupSettings> {
  List<bool>? options;
  bool saving = false;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final values = await _windowChannel.invokeListMethod<bool>(
        'desktopOptions',
      );
      if (values == null || values.length != 3) {
        throw StateError('Missing desktop preferences');
      }
      if (mounted) setState(() => options = values.toList());
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> change(int index, bool value) async {
    if (saving || options![index] == value) return;
    setState(() => saving = true);
    try {
      final ok = await _windowChannel.invokeMethod<bool>('setDesktopOption', [
        index,
        value,
      ]);
      if (ok != true) throw StateError('Failed to update desktop preferences');
      options![index] = value;
    } catch (_) {
      if (mounted) _syncMessage(context, tr('保存失败'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = options;
    return Scaffold(
      appBar: AppBar(title: Text(tr('启动与关闭'))),
      body: failed
          ? Center(child: Text(tr('读取失败')))
          : values == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                SwitchListTile(
                  title: Text(tr('开机自启动')),
                  value: values[0],
                  onChanged: saving ? null : (v) => change(0, v),
                ),
                SwitchListTile(
                  title: Text(tr('自启动时隐藏到托盘')),
                  value: values[0] && values[1],
                  onChanged: saving || !values[0] ? null : (v) => change(1, v),
                ),
                const Divider(height: 32),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Text(
                    tr('关闭窗口时'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                RadioGroup<bool>(
                  groupValue: values[2],
                  onChanged: (v) {
                    if (v != null) change(2, v);
                  },
                  child: Column(
                    children: [
                      for (final tray in [false, true])
                        RadioListTile<bool>(
                          enabled: !saving,
                          value: tray,
                          title: Text(tr(tray ? '隐藏到系统托盘' : '直接退出')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
