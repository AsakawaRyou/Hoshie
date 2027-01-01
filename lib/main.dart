import 'dart:io';
import 'dart:math' show exp;
import 'dart:async' show Timer;

import 'package:flutter/foundation.dart'
    show mapEquals, listEquals, defaultTargetPlatform;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:workmanager/workmanager.dart'
    show Workmanager, Constraints, NetworkType;

import 'cloud_transport.dart';
import 'cloud_limits.dart';

import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;
import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:lpinyin/lpinyin.dart' show PinyinHelper;
import 'package:url_launcher/url_launcher.dart';

import 'windows_storage.dart';
import 'windows_font.dart';
import 'windows_report.dart';

import 'package:local_notifier/local_notifier.dart';

import 'store.dart';
import 'strings.dart';
import 'appearance.dart';
part 'language.dart';
part 'profile.dart';
part 'updates.dart';
part 'cloud_refresh.dart';
part 'cloud_engine.dart';
part 'cloud_objects.dart';
part 'cloud_ui.dart';
part 'cloud_advanced.dart';
part 'cloud_edit.dart';
part 'draft_guard.dart';
part 'artists.dart';
part 'artist_overview.dart';
part 'ordering.dart';
part 'groups.dart';
part 'pending_fx.dart';
part 'fx_details.dart';
part 'order_tags.dart';
part 'currency_order.dart';
part 'backup.dart';
part 'report.dart';
part 'calendar.dart';
part 'reminders.dart';
part 'windows_reminders.dart';
part 'windows_layout.dart';
part 'order_alarm.dart';
part 'editor.dart';
part 'item_menu.dart';
part 'finance.dart';
part 'config.dart';
part 'character.dart';
part 'workspace.dart';
part 'journal.dart';
part 'events.dart';
part 'media.dart';
part 'exchange.dart';
part 'trend.dart';
part 'home_pending.dart';
part 'home_sections.dart';

const _localizations = GlobalMaterialLocalizations.delegates;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 500
    ..maximumSizeBytes = 32 * imageMB;
  try {
    final storage = Platform.isWindows
        ? WindowsStorageChoice(
            await getApplicationSupportDirectory(),
            Directory(
              '${File(Platform.resolvedExecutable).parent.path}\\HoshieData',
            ),
          )
        : null;
    runApp(await launchHoshie(storage));
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(child: SelectableText('${tr('无法打开本地数据')}\n$e')),
          ),
        ),
      ),
    );
  }
}

Future<Widget> launchHoshie(WindowsStorageChoice? storage) async {
  if (storage != null) {
    final root = await storage.resolve();
    storage.font = await WindowsFont.restore(storage.fontDirectory);
    if (!await storage.hasDatabase) {
      language = initialLanguage(
        WidgetsBinding.instance.platformDispatcher.locale,
      );
      return _WindowsFirstLaunch(storage);
    }
    return _openHoshie(await initializeWindowsStorage(root), storage);
  }
  return _openHoshie(await getApplicationDocumentsDirectory(), null);
}

Future<Hoshie> _openHoshie(
  Directory folder,
  WindowsStorageChoice? storage, {
  int? firstLanguage,
}) async {
  final db = await openStore();
  if (firstLanguage != null) {
    await db.insert('settings', {
      'key': 'language',
      'value': firstLanguage,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  exchange = ExchangeService(db);
  await _readHomeFxPreference();
  await loadConfig(db);
  final saved = await db.query(
    'settings',
    where: 'key=?',
    whereArgs: ['language'],
  );
  final chosen = saved.isEmpty ? null : saved.first['value'] as int?;
  language = chosen != null && chosen >= 0 && chosen < locales.length
      ? chosen
      : initialized
      ? 0
      : initialLanguage(WidgetsBinding.instance.platformDispatcher.locale);
  final pref = await db.query('settings', where: 'key=?', whereArgs: ['theme']);

  return Hoshie(
    db,
    folder,
    pref.isEmpty ? 0 : pref.first['value'] as int,
    storage: storage,
    languageChosen: firstLanguage != null,
  );
}

int get avatarSeed => monochrome
    ? HSLColor.fromColor(Color(seed)).withSaturation(0).toColor().toARGB32()
    : seed;

BorderRadius appCorners(double radius) =>
    BorderRadius.circular(monochrome && radius > 12 ? 12 : radius);

const _noticeDuration = Duration(seconds: 3);

void message(BuildContext context, String text) {
  if (_windows) {
    final shell = context.findAncestorStateOfType<_DesktopShellState>();
    if (shell != null) {
      shell.showNotice(text);
      return;
    }
  }
  final notice = defaultTargetPlatform == TargetPlatform.android || _windows
      ? _floatingNotice(Theme.of(context), text)
      : SnackBar(content: Text(text), duration: _noticeDuration);
  ScaffoldMessenger.of(context).showSnackBar(notice);
}

SnackBar _floatingNotice(
  ThemeData theme,
  String text, {
  IconData? icon,
  SnackBarAction? action,
  Duration duration = _noticeDuration,
}) {
  final colors = theme.colorScheme;
  final label = Text(
    text,
    style: theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurface,
      fontWeight: FontWeight.w500,
    ),
  );
  final background = theme.brightness == Brightness.dark
      ? colors.surfaceContainer
      : colors.surfaceContainerHigh;
  final side = BorderSide(color: colors.outlineVariant);
  final content = icon == null
      ? label
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: colors.primary, size: 22),
            const SizedBox(width: 10),
            Flexible(child: label),
          ],
        );
  if (_windows) {
    return SnackBar(
      duration: duration,
      dismissDirection: DismissDirection.vertical,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: background,
      shape: StadiumBorder(side: side),
      content: content,
      action: action,
    );
  }
  final swipeKey = UniqueKey();
  // A fixed host lets Scaffold lift the FAB by the measured notice height.
  // Draw the inset, rounded surface inside it to keep the floating appearance.
  return SnackBar(
    persist: false,
    duration: duration,
    dismissDirection: DismissDirection.vertical,
    behavior: SnackBarBehavior.fixed,
    elevation: 0,
    backgroundColor: Colors.transparent,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    content: Builder(
      builder: (context) => Dismissible(
        key: swipeKey,
        resizeDuration: null,
        onDismissed: (_) =>
            ScaffoldMessenger.of(context)
                .removeCurrentSnackBar(reason: SnackBarClosedReason.swipe),
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: appCorners(18),
            side: side,
          ),
          child: Padding(
            padding: EdgeInsets.only(left: 16, right: action == null ? 16 : 8),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: content,
                ),
                ?action,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

ThemeData hoshieTheme(
  Brightness brightness, {
  int? previewSeed,
  bool? previewMonochrome,
  WindowsFont? font,
}) {
  final family = _windows ? font?.family : null;
  final fallback = family == null ? null : const ['Segoe UI'];
  final mono = previewMonochrome ?? monochrome;
  final colors = appearanceColors(brightness, previewSeed ?? seed, mono);
  const compact = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );
  return ThemeData(
    fontFamily: family,
    fontFamilyFallback: fallback,
    useMaterial3: true,
    pageTransitionsTheme: _windows
        ? const PageTransitionsTheme(
            builders: {TargetPlatform.windows: _WindowsTransitions()},
          )
        : null,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        color: colors.onSurface,
        fontSize: 21,
        fontWeight: FontWeight.w600,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: mono ? colors.surface : colors.surfaceContainerLow,
      indicatorColor: mono ? Colors.transparent : colors.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontFamily: family,
          fontFamilyFallback: fallback,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected
              ? colors.onSurface
              : mono
              ? colors.outline
              : colors.onSurfaceVariant,
        );
      }),
      iconTheme: mono
          ? WidgetStateProperty.resolveWith(
              (states) => IconThemeData(
                color: states.contains(WidgetState.selected)
                    ? colors.onSurface
                    : colors.outline,
              ),
            )
          : null,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    dividerTheme: DividerThemeData(
      color: mono
          ? colors.outlineVariant
          : colors.outlineVariant.withAlpha(120),
      thickness: 1,
    ),
    listTileTheme: ListTileThemeData(
      shape: _windows
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
          : null,
      iconColor: colors.onSurfaceVariant,
      subtitleTextStyle: TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 13,
        height: 1.5,
        color: colors.onSurfaceVariant,
      ),
      titleTextStyle: TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: colors.onSurface,
      ),
    ),

    filledButtonTheme: mono
        ? FilledButtonThemeData(style: FilledButton.styleFrom(shape: compact))
        : null,
    outlinedButtonTheme: mono
        ? OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(shape: compact),
          )
        : null,
    dialogTheme: mono
        ? const DialogThemeData(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
          )
        : null,
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      foregroundColor: colors.onPrimary,
      backgroundColor: colors.primary,
      shape: const CircleBorder(),
      elevation: mono ? 0 : 2,
    ),
  );
}

AppBar sectionBar(int page, String title, {int? count, Widget? action}) =>
    AppBar(
      toolbarHeight: _windows ? 68 : null,
      actions: [?action],
      key: ValueKey<int>(page),
      titleSpacing: 20,
      notificationPredicate: (_) => false,
      title: Row(
        children: [
          Flexible(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (count != null)
            Padding(
              padding: const EdgeInsets.only(left: 9),
              child: Builder(
                builder: (context) => Semantics(
                  label: orderCount(count),
                  excludeSemantics: true,
                  child: Text(
                    '$count',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

class Hoshie extends StatefulWidget {
  final Database db;
  final Directory folder;
  final int mode;
  final WindowsStorageChoice? storage;
  final bool languageChosen;
  const Hoshie(
    this.db,
    this.folder,
    this.mode, {
    super.key,
    this.storage,
    this.languageChosen = false,
  });
  @override
  State<Hoshie> createState() => _HoshieState();
}

class _HoshieState extends State<Hoshie> {
  final homeKey = GlobalKey<_HomeState>();

  final selected = ValueNotifier<int>(0);
  @override
  void dispose() {
    selected.dispose();

    super.dispose();
  }

  (int, int, bool, WindowsFont)? preview;
  void previewStyle((int, int, bool, WindowsFont)? value) {
    if (mounted && preview != value) setState(() => preview = value);
  }

  late int mode = widget.mode;
  late bool chooseLanguage = !initialized && !widget.languageChosen;
  bool chooseCloud = false;
  bool chooseAppearance = false;
  bool chooseProfile = false, chooseExchange = false;
  bool? fxChoice;
  void refreshLanguage() {
    setState(() => chooseLanguage = false);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Hoshie',

    debugShowCheckedModeBanner: false,
    builder: (context, child) => ListenableBuilder(
      listenable: cloudRunner,
      child: _windows
          ? _WindowChrome(
              _DesktopShell(
                homeKey,

                selected,
                initialized &&
                    !chooseLanguage &&
                    !chooseAppearance &&
                    !chooseProfile &&
                    !chooseExchange &&
                    !chooseCloud,
                preview?.$3 ?? monochrome,
                child!,
              ),
            )
          : child,
      builder: (context, page) => CloudIndexProgress(
        phase: cloudRunner.blockingTransfer ? cloudRunner.indexPhase : '',
        child: page!,
      ),
    ),
    localizationsDelegates: _localizations,
    supportedLocales: locales,
    locale: locales[language],
    theme: hoshieTheme(
      Brightness.light,
      previewSeed: preview?.$2,
      previewMonochrome: preview?.$3,
      font: preview?.$4 ?? widget.storage?.font,
    ),
    darkTheme: hoshieTheme(
      Brightness.dark,
      previewSeed: preview?.$2,
      previewMonochrome: preview?.$3,
      font: preview?.$4 ?? widget.storage?.font,
    ),
    themeMode: ThemeMode.values[preview?.$1 ?? mode],
    home: _rootPage(),
  );

  Widget _rootPage() {
    final root = chooseLanguage
        ? LanguagePage(widget.db, refreshLanguage, first: true)
        : chooseCloud
        ? CloudIntro(
            widget.db,
            widget.folder,
            () => setState(() => chooseCloud = false),
          )
        : chooseAppearance
        ? StylePage(
            widget.db,
            mode,
            (value) => setState(() {
              preview = null;
              mode = value;
              chooseAppearance = false;
              chooseProfile = true;
            }),
            back: () => setState(() {
              preview = null;
              chooseAppearance = false;
              chooseExchange = true;
            }),
          )
        : chooseProfile
        ? ProfilePage(
            widget.db,
            widget.folder,
            initialMode: mode,
            finish: () => setState(() {
              chooseProfile = false;
              chooseCloud = true;
            }),
            back: () => setState(() {
              chooseProfile = false;
              chooseAppearance = true;
            }),
          )
        : chooseExchange
        ? ExchangeSetup(
            initial: fxChoice,
            back: () => setState(() => chooseExchange = false),
            next: (enabled, hours) => setState(() {
              fxChoice = enabled;
              autoExchange = enabled;
              exchangeHours = hours;
              chooseExchange = false;
              chooseAppearance = true;
            }),
          )
        : !initialized
        ? CurrencyPage(
            widget.db,
            () => setState(() => chooseExchange = true),
            back: () => setState(() => chooseLanguage = true),
          )
        : Home(
            widget.db,
            widget.folder,
            mode,
            refreshLanguage,
            (n) => setState(() => mode = n),
            key: homeKey,
            desktopPage: _windows ? selected : null,
            storage: widget.storage,
          );
    return _windows && root is! Home
        ? _DesktopSetup(
            root,
            chooseLanguage
                ? 0
                : chooseCloud
                ? 5
                : chooseProfile
                ? 4
                : chooseAppearance
                ? 3
                : chooseExchange
                ? 2
                : 1,
          )
        : root;
  }
}

class Home extends StatefulWidget {
  final Database db;
  final Directory folder;
  final int mode;
  final VoidCallback refreshLanguage;
  final ValueChanged<int> changeMode;
  final WindowsStorageChoice? storage;
  final ValueNotifier<int>? desktopPage;
  const Home(
    this.db,
    this.folder,
    this.mode,
    this.refreshLanguage,
    this.changeMode, {
    this.desktopPage,
    this.storage,
    super.key,
  });
  @override
  State<Home> createState() => _HomeState();
}

Widget directoryEmpty(BuildContext context, String text, IconData icon) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 52, horizontal: 28),
    child: Column(
      children: [
        Icon(icon, size: 36, color: theme.colorScheme.outline),
        const SizedBox(height: 14),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

const orderFilters = ['全部', '进行中', '待付款', '已完成', '已逾期', '已取消', '计划中'];

void _showRelatedOrders(
  BuildContext context,
  OrderFilter filter,
  String group,
  Object value,
) {
  final home = context.findAncestorStateOfType<_HoshieState>()?.homeKey.currentState;
  if (home == null || ModalRoute.of(context)?.isCurrent != true) return;
  final root = ModalRoute.of(home.context);
  if (root == null) return;
  final nav = Navigator.of(context);
  if (nav != root.navigator) return;
  nav.popUntil(
    (route) =>
        route == root ||
        route.isFirst ||
        route.popDisposition == RoutePopDisposition.doNotPop,
  );
  if (!home.mounted || !root.isCurrent) return;
  filter.groups[group] = {value};
  home.showFiltered(filter);
}

class _HomeState extends State<Home>
    with WidgetsBindingObserver, CloudSyncSurface<Home> {
  int _page = 0, filter = 0;
  int get page => _page;
  set page(int value) {
    _page = value;
    widget.desktopPage?.value = value;
  }

  Future<void> _selectDesktop(int index) async {
    final nav = Navigator.of(context);
    bool root = false, guarded = false;
    nav.popUntil((route) {
      if (route.isFirst) return root = true;
      if (route is! PageRoute ||
          (index == 5 && route.settings.name == '/settings')) {
        return true;
      }
      guarded = route.popDisposition == RoutePopDisposition.doNotPop;
      return guarded;
    });
    if (guarded) await nav.maybePop();
    if (!root || !mounted) return;
    FocusScope.of(context).unfocus();
    if (index != 5) {
      setState(() => page = index);
      return;
    }
    widget.desktopPage?.value = 5;
    try {
      await open(SettingsPage(widget));
    } finally {
      if (mounted && widget.desktopPage?.value == 5) {
        widget.desktopPage?.value = page;
      }
    }
  }

  bool _filterChanged = false;
  final _selectedFilter = GlobalKey();
  static const _filterKey = 'hoshie.orders.filter';
  Future<void> _restoreFilter() async {
    try {
      final saved = await _vault.read(key: _filterKey);
      final index = orderFilters.indexOf(saved ?? '');
      if (!mounted || _filterChanged || index <= 0) return;
      setState(() => filter = index);
      _revealFilter();
    } catch (_) {
      // Keep the default selection when local preferences are unavailable.
    }
  }

  void _revealFilter() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedFilter.currentContext;
      if (chip == null) return;
      final render = chip.findRenderObject();
      if (render != null && render.attached) {
        Scrollable.of(chip).position.ensureVisible(render, alignment: .5);
      }
    });
  }

  void _selectFilter(int index, {bool openOrders = false}) {
    _filterChanged = true;
    setState(() {
      if (openOrders) {
        page = 1;
        query = '';
        advanced = OrderFilter();
        listRevision++;
      }
      filter = index;
      folded.clear();
    });
    _revealFilter();
    _sectionWrites = _sectionWrites.then<void>((_) async {
      try {
        await _vault.write(key: _filterKey, value: orderFilters[index]);
      } catch (_) {
        if (mounted) message(context, tr('保存失败'));
      }
    });
  }

  GroupMode grouping = GroupMode.none;
  final folded = <Object>{};
  List<String> artistNames = [];
  bool showAllCurrencies = false;
  final _collapsedSections = <String>{};
  final _changedSections = <String>{};
  Future<void> _sectionWrites = Future<void>.value();
  Future<void> _restoreSections() async {
    for (final id in ['scheduled', 'due', 'unpaid']) {
      try {
        final stored = await _vault.read(key: 'hoshie.home.fold.$id');
        if (!mounted) {
          return;
        }
        if (stored == '1' && !_changedSections.contains(id)) {
          setState(() {
            _collapsedSections.add(id);
          });
        }
      } catch (_) {
        continue;
      }
    }
  }

  void _toggleSection(String id) {
    final close = !_collapsedSections.contains(id);
    setState(() {
      _changedSections.add(id);
      if (close) {
        _collapsedSections.add(id);
      } else {
        _collapsedSections.remove(id);
      }
    });
    _sectionWrites = _sectionWrites.then<void>((_) async {
      try {
        await _vault.write(
          key: 'hoshie.home.fold.$id',
          value: close ? '1' : '0',
        );
      } catch (_) {
        if (mounted) {
          message(context, tr('保存失败'));
        }
      }
    });
  }

  List<Widget> _section(
    String id,
    String title,
    List<RowData> rows,
    Widget Function(RowData) tile,
  ) {
    final closed = homeSectionClosed(
      rows.length,
      _collapsedSections.contains(id),
    );
    return [
      if (rows.length <= 4)
        heading(tr(title))
      else
        HomeSectionHeading(
          title: tr(title),
          count: rows.length,
          closed: closed,
          onTap: () => _toggleSection(id),
        ),
      if (!closed)
        for (final row in rows) tile(row),
    ];
  }

  DateTime selectedDay = DateTime.now();
  Map<String, List<OrderEvent>> events = {};
  int revision = 0;
  String query = '', peopleQuery = '';
  bool artistGrid = false;
  bool ordersNewest = false;
  bool sortOrdered = false, grid = false;
  OrderFilter advanced = OrderFilter();
  Future<void> changeLayout(bool value, {bool artist = false}) async {
    try {
      await widget.db.insert('settings', {
        'key': artist ? 'artistGrid' : 'characterGrid',
        'value': value ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      if (mounted) {
        setState(() {
          if (artist) {
            artistGrid = value;
          } else {
            grid = value;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('保存失败'));
      }
    }
  }

  int listRevision = 0;
  void showFiltered(OrderFilter f) {
    _filterChanged = true;
    setState(() {
      query = '';
      filter = 0;
      grouping = GroupMode.none;
      folded.clear();
      advanced = f;
      page = 1;
      listRevision++;
    });
  }

  Future<void> statistics({List<RowData>? snapshot}) async {
    final selected = await Navigator.push<OrderFilter>(
      context,
      MaterialPageRoute<OrderFilter>(
        builder: (_) => StatsPage(snapshot ?? orders),
      ),
    );
    if (mounted && selected != null) {
      showFiltered(selected);
    }
  }

  Future<void> filterPage() async {
    dismissEditorKeyboard();
    final draft = OrderFilter.copy(advanced);
    final result = await Navigator.push<OrderFilter>(
      context,
      MaterialPageRoute<OrderFilter>(
        builder: (_) => FilterPage(draft, characters, artistNames),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        advanced = result;
        final selected = orderFilters[filter];
        if ((result.groups['kind']?.isNotEmpty ?? false) &&
            (classes.contains(selected) || selected == '已逾期')) {
          filter = 0;
        }
        folded.clear();
      });
    }
  }

  Future<void> changeSort(int mode) async {
    try {
      await widget.db.transaction((t) async {
        for (final e in {
          'ordersNewest': mode % 2,
          'sortOrdered': mode ~/ 2,
        }.entries) {
          await t.insert('settings', {
            'key': e.key,
            'value': e.value,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      if (mounted) {
        setState(() {
          ordersNewest = mode.isOdd;
          sortOrdered = mode >= 2;
        });
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('保存失败'));
      }
    }
  }

  List<RowData> orders = [], characters = [];
  final _calendarKey = GlobalKey();
  final _homeScroll = ScrollController();
  bool get _hasReminderBridge =>
      defaultTargetPlatform == TargetPlatform.android;
  bool _alreadyEditing([int? orderId]) {
    if (!_EditorState.isEditing(widget.db, orderId)) return false;
    message(context, tr('请先完成当前约稿的编辑'));
    return true;
  }

  bool _blockWidgetNavigation(Map<String, dynamic> target) {
    if (target['widget'] == null ||
        !_EditorState.hasPendingChanges(widget.db)) {
      return false;
    }
    message(context, tr('请先完成当前约稿的编辑'));
    return true;
  }

  Future<void> _openReminder([Map<String, dynamic>? desktopTarget]) async {
    if ((!_hasReminderBridge && desktopTarget == null) || !ready || !mounted) {
      return;
    }
    try {
      final target =
          desktopTarget ??
          await documents.invokeMapMethod<String, dynamic>('takeReminder');
      if (!mounted || target == null || _blockWidgetNavigation(target)) return;
      if (target['widget'] == 'add') {
        if (!_alreadyEditing()) edit();
        return;
      }
      if (target['widget'] == 'stats') {
        // Details can save payments before Home gets a chance to reload.
        final latest = await readOrders(widget.db);
        if (!mounted || _blockWidgetNavigation(target)) return;
        // Acknowledge the tap immediately, without waiting for the page to pop.
        statistics(snapshot: latest);
        return;
      }
      final quickFilter = switch (target['widget']) {
        'active' => '进行中',
        'unpaid' => '待付款',
        _ => null,
      };
      final fromWidget = target['widget'] == 'home' || quickFilter != null;
      if (!fromWidget && !validDay(target['day'])) return;
      final id = target['orderId'];
      if (id is int && id > 0) {
        if (_alreadyEditing(id)) return;
        final rows = await readOrders(widget.db);
        if (!mounted || _blockWidgetNavigation(target) || _alreadyEditing(id)) {
          return;
        }
        for (final row in rows) {
          if (row['id'] == id) {
            details(row);
            return;
          }
        }
      }
      // Respect unsaved draft prompts instead of forcibly discarding routes.
      final nav = Navigator.of(context);
      nav.popUntil(
        (route) =>
            route.isFirst ||
            route.popDisposition == RoutePopDisposition.doNotPop,
      );
      if (!mounted) return;
      if (quickFilter != null) {
        FocusScope.of(context).unfocus();
        _selectFilter(orderFilters.indexOf(quickFilter), openOrders: true);
        return;
      }
      if (fromWidget) {
        setState(() => page = 0);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _homeScroll.hasClients) _homeScroll.jumpTo(0);
        });
        return;
      }
      if (_homeScroll.hasClients) _homeScroll.jumpTo(0);
      setState(() {
        page = 0;
        selectedDay = DateTime.parse(target['day'] as String);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final calendar = _calendarKey.currentContext;
        if (calendar != null) {
          Scrollable.ensureVisible(calendar, alignment: .15);
        }
      });
    } catch (_) {
      if (mounted) message(context, tr('读取失败'));
    }
  }

  bool ready = false;
  List<String> get names => _pageNames;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_windows) HardwareKeyboard.instance.addHandler(_refreshKey);
    if (_hasReminderBridge) {
      documents.setMethodCallHandler((call) async {
        if (call.method == 'reminderTap') await _openReminder();
      });
    }
    if (_windows) _desktopReminders.navigate = _openReminder;
    _restoreSections();
    _restoreFilter();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkAtStartup(context);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        cloudRunner.start(this);
      }
    });
    reload();
  }

  DateTime lastToday = DateTime.now();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      cloudRunner.tick(this, force: true);
    }
    if (state != AppLifecycleState.resumed || !mounted) {
      return;
    }
    final now = DateTime.now();
    if (!DateUtils.isSameDay(now, lastToday)) {
      setState(() {
        if (DateUtils.isSameDay(selectedDay, lastToday)) {
          selectedDay = now;
        }
        lastToday = now;
      });
    }
  }

  @override
  void dispose() {
    cloudRunner._detach(this);
    if (_hasReminderBridge) documents.setMethodCallHandler(null);
    if (_windows) {
      HardwareKeyboard.instance.removeHandler(_refreshKey);
      _desktopReminders.stop();
    }
    _homeScroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> reload({bool refreshArtists = true}) async {
    final token = ++revision;
    final data = await readOrders(widget.db);
    final names = data
        .map((o) => o['artist']?.toString().trim() ?? '')
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    final sortedArtists = await alphabetical([
      for (int i = 0; i < names.length; i++) {'name': names[i], 'id': i},
    ]);
    final people = await alphabetical(await widget.db.query('characters'));
    final prefs = {
      for (final r in await widget.db.query('settings')) r['key']: r['value'],
    };
    if (!mounted || token != revision) {
      return;
    }
    artistNames = sortedArtists.map((a) => a['name'] as String).toList();
    final combined = await fullCalendar(widget.db, data);
    if (!mounted || token != revision) {
      return;
    }
    events = combined;
    final firstLoad = !ready;
    setState(() {
      orders = data;
      characters = people;
      ready = true;
      artistGrid = prefs['artistGrid'] == 1;
      grid = prefs['characterGrid'] == 1;
      ordersNewest = prefs['ordersNewest'] == 1;
      sortOrdered = prefs['sortOrdered'] == 1;
    });
    if (firstLoad && filter > 0) _revealFilter();
    if (firstLoad) _openReminder();
    if (!firstLoad && refreshArtists) {
      await _syncArtists.currentState?.reload();
      if (!mounted || token != revision) return;
    }
    try {
      await syncEvents(events, data);
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    }
  }

  Future<void> open(Widget screen) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        settings: screen is SettingsPage
            ? const RouteSettings(name: "/settings")
            : null,
        builder: (_) => screen,
      ),
    );
    if (mounted) {
      if (screen is Editor && screen.item != null && result == true) {
        cloudRunner.requestUpload();
      }
      await loadConfig(widget.db);
      if (mounted) {
        await reload();
      }
    }
  }

  void edit([RowData? item]) =>
      open(Editor(widget.db, widget.folder, characters, item));
  void details(RowData o) =>
      open(Details(widget.db, widget.folder, characters, o));
  bool active(RowData o) => kind(o) == '进行中';
  int balance(RowData o) => unpaidAmount(o);
  ColorScheme get colors => Theme.of(context).colorScheme;
  Widget panel(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: Material(
      color: colors.surfaceContainerLow,
      borderRadius: appCorners(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  );
  Widget metric(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: colors.onSurfaceVariant),
      ),
      const SizedBox(height: 5),
      Text(
        value,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(color: colors.primary, fontWeight: FontWeight.w600),
      ),
    ],
  );
  Widget tile(RowData o) => _itemMenu(
    context,
    widget.db,
    widget.folder,
    _ItemKind.order,
    o,
    edit: () => edit(o),
    refresh: reload,
    child: OrderListRow(o, sortOrdered: sortOrdered, onTap: () => details(o)),
  );
  Widget heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600, color: colors.primary),
    ),
  );
  Widget empty(String text, IconData icon) =>
      directoryEmpty(context, text, icon);
  Widget scheduleTile(RowData o, String field) => ListTile(
    leading: SizedBox(
      width: 60,
      child: Text(
        scheduleLabel(o[field]),
        style: TextStyle(color: colors.primary, fontWeight: FontWeight.w600),
      ),
    ),
    title: Text(
      '${o['title']}',
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            homeArtistLine(o),
            if (field == 'due') displayOption('stage', o['stage']),
          ].where((v) => v.isNotEmpty).join(' · '),
        ),
        if (field == 'due' && (daysLeft(o, DateTime.now()) ?? 8) <= 7)
          DeadlineText(o, brief: true),
      ],
    ),
    onTap: () => details(o),
  );
  Widget home() {
    final upcoming = orders.where(active).toList();
    final booked = scheduledOrders(orders);
    final unpaid = orders.where((o) => balance(o) > 0).toList();
    final overview = <Widget>[
      panel(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: metric(tr('进行中'), upcoming.length.toString()),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 3,
              child: HomePendingSummary(
                orders,
                page == 0,
                unpaid,
                showAllCurrencies,
                () => setState(() => showAllCurrencies = !showAllCurrencies),
              ),
            ),
          ],
        ),
      ),
      OrderCalendar(
        selectedDay,
        events,
        (d) => setState(() => selectedDay = d),
        (row) {
          if (row.containsKey('artistId')) {
            open(
              ArtistEventEditor(widget.db, {
                'id': row['artistId'],
                'name': row['artist'],
              }, row),
            );
          } else {
            details(row);
          }
        },
        () => open(const ReminderPage()),
        key: _calendarKey,
      ),
    ];
    final agenda = <Widget>[
      if (booked.isNotEmpty)
        ..._section(
          'scheduled',
          '排单安排',
          booked,
          (o) => scheduleTile(o, 'scheduled'),
        ),
      ..._section('due', '交稿安排', upcoming, (o) => scheduleTile(o, 'due')),
      if (upcoming.isEmpty)
        empty(
          orders.isEmpty
              ? tr(_windows ? '点击 +，记录第一份约稿' : '点击右下角的 +，记录第一份约稿')
              : tr('暂无进行中的约稿'),
          Icons.event_available_outlined,
        ),
      if (unpaid.isNotEmpty)
        ..._section(
          'unpaid',
          '待付款',
          unpaid,
          (o) => HomePendingTile(
            title: '${o['title']}',
            artist: homeArtistLine(o),
            currency: '${o['currency']}',
            cents: balance(o),
            onTap: () => details(o),
          ),
        ),
    ];
    Widget singleColumn() => ListView(
      controller: _homeScroll,
      padding: const EdgeInsets.only(bottom: 100),
      children: [...overview, ...agenda],
    );
    if (!_windows) return singleColumn();
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 840) {
          return Padding(
            key: const ValueKey('desktop-dashboard'),
            padding: const EdgeInsets.fromLTRB(6, 4, 22, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 11,
                  child: ListView(controller: _homeScroll, children: overview),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 10,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Material(
                      color: colors.surfaceContainerLow,
                      borderRadius: appCorners(22),
                      clipBehavior: Clip.antiAlias,
                      child: orders.isEmpty
                          ? CustomScrollView(
                              primary: false,
                              slivers: [
                                SliverToBoxAdapter(child: heading(tr('交稿安排'))),
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.event_available_outlined,
                                          size: 44,
                                          color: colors.outline,
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          tr('暂无进行中的约稿'),
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          tr('点击 +，记录第一份约稿'),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : ListView(
                              primary: false,
                              padding: const EdgeInsets.only(bottom: 16),
                              children: agenda,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return singleColumn();
      },
    );
  }

  Widget groupBar() => Padding(
    padding: const EdgeInsets.only(left: 16, right: 8),
    child: Row(
      children: [
        Flexible(
          child: OrderGroupMenu(
            current: grouping,
            onSelected: (mode) => setState(() {
              grouping = mode;
              folded.clear();
            }),
          ),
        ),
      ],
    ),
  );
  Widget groupHeader(OrderGroup group) {
    final closed = folded.contains(group.key);
    final tint = group.tint == null ? null : Color(group.tint!);
    final surface = tint == null
        ? colors.surfaceContainerLow
        : Color.alphaBlend(
            tint.withAlpha(
              Theme.of(context).brightness == Brightness.dark ? 44 : 27,
            ),
            colors.surface,
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Material(
        color: surface,
        borderRadius: appCorners(14),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: Text(
            group.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: tint == null ? colors.primary : colors.onSurface,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface.withAlpha(210),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  child: Text(
                    group.rows.length.toString(),
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedRotation(
                turns: closed ? 0 : -.5,
                duration: const Duration(milliseconds: 180),
                child: const Icon(Icons.expand_more_rounded, size: 20),
              ),
            ],
          ),
          onTap: () => setState(() {
            if (!folded.add(group.key)) {
              folded.remove(group.key);
            }
          }),
        ),
      ),
    );
  }

  List<RowData> visibleOrders() {
    final selected = orderFilters[filter];
    final now = DateTime.now();
    return orders.where((o) {
      final matches = switch (selected) {
        '全部' => true,
        '待付款' => balance(o) > 0,
        '已逾期' => (daysLeft(o, now) ?? 0) < 0,
        _ => kind(o) == selected,
      };
      if (!matches || !advanced.accepts(o, now: now)) return false;
      return [
        o['title'],
        o['artist'],
        displayOption('platform', o['platform']),
        o['oc'],
        for (final tag in orderTags(o)) tag['name'],
      ].join(' ').toLowerCase().contains(query);
    }).toList();
  }

  List<Object?> listItems(List<RowData> sorted) {
    if (grouping == GroupMode.none) return sorted;
    // Keep references only. A null entry separates adjacent rows in one group.
    final items = <Object?>[];
    for (final group in orderGroups(
      sorted,
      grouping,
      characters,
      artists: artistNames,
    )) {
      items.add(group);
      if (folded.contains(group.key)) continue;
      for (final (index, row) in group.rows.indexed) {
        if (index != 0) items.add(null);
        items.add(row);
      }
    }
    return items;
  }

  Widget list(List<RowData> shown) {
    final items = listItems(byDate(shown, ordersNewest, ordered: sortOrdered));
    final controls = <Widget>[
      Row(
        children: [
          Expanded(
            child: SearchBox(
              tr('搜索稿件、画师、角色或标签'),
              (s) => setState(() {
                query = s;
                folded.clear();
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: tr('高级筛选'),
              onPressed: () => filterPage(),
              icon: Badge(
                isLabelVisible: advanced.count > 0,
                label: Text('${advanced.count}'),
                child: const Icon(Icons.tune),
              ),
            ),
          ),
        ],
      ),
      if (advanced.count > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: InputChip(
              label: Text(tr('已应用 {} 项筛选', advanced.count)),
              onPressed: () => filterPage(),
              onDeleted: () => setState(() {
                advanced = OrderFilter();
                folded.clear();
              }),
            ),
          ),
        ),
      Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 16),
              child: Row(
                children: [
                  for (int i = 0; i < orderFilters.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: filter == i ? _selectedFilter : null,
                        showCheckmark: false,
                        shape: monochrome
                            ? RoundedRectangleBorder(
                                borderRadius: appCorners(12),
                              )
                            : const StadiumBorder(),
                        side: BorderSide.none,
                        backgroundColor: colors.surfaceContainerLow,
                        selectedColor: colors.secondaryContainer,
                        labelStyle: TextStyle(
                          color: filter == i
                              ? colors.onSecondaryContainer
                              : colors.onSurfaceVariant,
                        ),
                        label: Text(tr(orderFilters[i])),
                        selected: filter == i,
                        onSelected: (_) => _selectFilter(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OrderSortMenu(
              current: (sortOrdered ? 2 : 0) + (ordersNewest ? 1 : 0),
              onSelected: changeSort,
            ),
          ),
        ],
      ),
      groupBar(),
      const SizedBox(height: 6),
      if (shown.isEmpty) empty(tr('没有符合条件的约稿'), Icons.search_off),
    ];
    return ListView.builder(
      key: ValueKey(listRevision),
      scrollCacheExtent: const ScrollCacheExtent.pixels(550),
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: controls.length + items.length,
      itemBuilder: (context, index) {
        if (index < controls.length) return controls[index];
        final item = items[index - controls.length];
        if (item is OrderGroup) return groupHeader(item);
        if (item == null) {
          return Divider(
            indent: 20,
            endIndent: 20,
            height: 1,
            color: colors.outlineVariant.withAlpha(100),
          );
        }
        return tile(item as RowData);
      },
    );
  }

  Widget people() {
    String count(RowData c) => orderCount(
      orders.where((o) => characterIds(o).contains(c['id'])).length,
    );
    void show(RowData c) =>
        open(CharacterPage.overview(widget.db, widget.folder, c));
    Widget menu(RowData c, Widget child) => _itemMenu(
      context,
      widget.db,
      widget.folder,
      _ItemKind.character,
      c,
      edit: () => open(CharacterPage(widget.db, widget.folder, c)),
      refresh: reload,
      child: child,
    );
    final matches = characters.where(
      (r) => r['name'].toString().toLowerCase().contains(peopleQuery),
    );
    return Column(
      children: [
        directoryBar(
          tr('搜索角色'),
          (s) => setState(() => peopleQuery = s),
          grid,
          (v) => changeLayout(v),
        ),
        Expanded(
          child: ListView(
            key: ValueKey(peopleQuery),
            padding: const EdgeInsets.only(bottom: 100),
            children: [
              if (matches.isEmpty)
                empty(
                  tr(characters.isEmpty ? '点击 + 添加角色' : '没有匹配结果'),
                  Icons.person_add_alt,
                ),
              if (grid)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LayoutBuilder(
                    builder: (_, box) => Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final c in matches)
                          SizedBox(
                            width:
                                (box.maxWidth + 12) /
                                    _directoryColumns(box.maxWidth) -
                                12,
                            child: menu(
                              c,
                              Material(
                                color: colors.surfaceContainerLow,
                                borderRadius: appCorners(18),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => show(c),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 20,
                                      horizontal: 8,
                                    ),
                                    child: Column(
                                      children: [
                                        avatar(widget.folder, c, radius: 35),
                                        const SizedBox(height: 12),
                                        Text(
                                          '${c['name']}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        Text(
                                          count(c),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else
                for (final c in matches)
                  menu(
                    c,
                    _desktopRow(
                      ListTile(
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: _windows ? 10 : 20,
                          vertical: 5,
                        ),
                        leading: avatar(widget.folder, c),
                        title: Text('${c['name']}'),
                        subtitle: Text(count(c)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => show(c),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  final _syncArtists = GlobalKey<_ArtistsPageState>();
  bool _refreshKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.f5 ||
        event is! KeyDownEvent ||
        !mounted) {
      return false;
    }
    _pullCloud(fromShortcut: true);
    return true;
  }

  Future<void> _pullCloud({bool fromShortcut = false}) async {
    if (!mounted) return;
    final silent = fromShortcut && cloudRunner.config == null;
    if (cloudRunner.busy || cloudRunner.checking || !ready) {
      if (!silent) message(context, _c('busy'));
      return;
    }
    if (_windows &&
        ModalRoute.of(context)?.isCurrent != true &&
        cloudRunner.activeSurface == null) {
      if (!silent) message(context, tr('请返回主页面刷新'));
      return;
    }
    if (cloudRunner.config == null) {
      if (!_windows) return;
      await reload();
      if (mounted && !silent) {
        message(context, '${tr("已刷新")} · ${_c("sync")} · ${_c("off")}');
      }
      return;
    }
    if (_windows) message(context, tr('正在同步…'));
    final result = await cloudRunner.tick(this, force: true, manual: true);
    if (!mounted || (!_windows && ModalRoute.of(context)?.isCurrent != true)) {
      return;
    }
    message(context, _c(result));
  }

  Widget _cloudTabs(Widget tabs) => ListenableBuilder(
    listenable: cloudRunner,
    child: tabs,
    builder: (context, child) => CloudPull(
      enabled: cloudRunner.config?['folder'] == 'hoshie-app-data',
      onRefresh: _pullCloud,
      child: child!,
    ),
  );
  Widget personalPage() {
    final now = DateTime.now();
    return ListView(
      children: [
        _desktopRow(
          ProfileHeader(
            widget.folder,
            nickname,
            personalImage,
            () => open(ProfilePage(widget.db, widget.folder)),
          ),
        ),
        OrderCounts(orders, now, onSelect: showFiltered),
        panel(PaymentSummary(orders, now)),
        _desktopRow(
          ListTile(
            contentPadding: EdgeInsets.symmetric(
              horizontal: _windows ? 10 : 20,
              vertical: 6,
            ),
            leading: const Icon(Icons.insights_outlined),
            title: Text(tr('数据统计')),
            trailing: const Icon(Icons.chevron_right),
            onTap: statistics,
          ),
        ),
        if (!_windows) ...[
          const SizedBox(height: 4),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 6,
            ),
            leading: const Icon(Icons.settings_outlined),
            title: Text(tr('设置')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(SettingsPage(widget)),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = visibleOrders();
    final desktop = _windows;
    final rail = desktop && _showSidebar(context);

    final addLabel = tr(
      page == 3
          ? '添加画师'
          : page == 2
          ? '添加角色'
          : '添加约稿',
    );
    void add() {
      if (page == 3) {
        final state = _syncArtists.currentState;
        if (state != null && !state.loading) state.addArtist();
      } else if (page == 2) {
        open(
          CharacterPage(
            widget.db,
            widget.folder,
            null,
            paletteIndex: characters.length,
          ),
        );
      } else {
        edit();
      }
    }

    void select(int i) {
      FocusScope.of(context).unfocus();
      setState(() => page = i);
    }

    final content = !ready
        ? const Center(child: CircularProgressIndicator())
        : _cloudTabs(
            IndexedStack(
              index: page,
              children: [
                home(),
                list(shown),
                people(),
                ArtistsPage(
                  widget.db,
                  widget.folder,
                  key: _syncArtists,
                  onChanged: () => reload(refreshArtists: false),
                  grid: artistGrid,
                  onLayout: (v) => changeLayout(v, artist: true),
                ),
                personalPage(),
              ],
            ),
          );
    final canAdd = ready && page < 4;
    final screen = Scaffold(
      appBar: sectionBar(
        page,
        page == 0 && !rail ? 'Hoshie' : names[page],
        count: page == 1 && ready ? shown.length : null,
        action: desktop
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListenableBuilder(
                    listenable: cloudRunner,
                    builder: (_, _) => cloudRunner.config == null
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: '${_c("now")} (F5)',
                            icon: const Icon(Icons.sync_rounded),
                            onPressed: ready ? _pullCloud : null,
                          ),
                  ),
                  if (!rail)
                    IconButton(
                      icon: const Icon(Icons.settings_outlined),
                      tooltip: tr("设置"),
                      onPressed: () => _selectDesktop(5),
                    ),
                  if (rail && canAdd)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: FilledButton.icon(
                        onPressed: add,
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: Text(addLabel),
                      ),
                    ),
                  const SizedBox(width: 18),
                ],
              )
            : null,
      ),
      body: content,
      floatingActionButton: rail || !canAdd
          ? null
          : FloatingActionButton(
              tooltip: addLabel,
              onPressed: add,
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: rail
          ? null
          : NavigationBar(
              selectedIndex: page,
              onDestinationSelected: select,
              destinations: [
                for (final (i, name) in names.indexed)
                  NavigationDestination(
                    label: name,
                    icon: Icon(_destinations[i].$1),
                    selectedIcon: Icon(_destinations[i].$2),
                  ),
              ],
            ),
    );
    return screen;
  }
}

class OrderListRow extends StatelessWidget {
  final RowData order;
  final bool sortOrdered;
  final VoidCallback onTap;
  const OrderListRow(
    this.order, {
    required this.sortOrdered,
    required this.onTap,
    super.key,
  });
  @override
  Widget build(BuildContext context) => _desktopRow(_row(context));

  Widget _row(BuildContext context) {
    final o = order;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ongoing = kind(o) == '进行中';
    final info = [
      o['artist'],
      displayOption('platform', o['platform']),
      o['oc'],
    ].where((x) => x != null && x != '').join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: _windows ? 10 : 20,
          vertical: 14,
        ),
        child: LayoutBuilder(
          builder: (_, constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${o['title']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      info,
                      maxLines: sortOrdered ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (sortOrdered)
                      Text(
                        "${tr('下单日期')}  ${o['orderedOn'] == '' ? tr('未定') : o['orderedOn']}",
                        style: theme.textTheme.bodySmall,
                      ),
                    if ((o['due'] ?? '') != '') DeadlineText(o),
                    if (orderTagIds(o).isNotEmpty) OrderTagStrip(o),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        amount(o['currency'], o['price'] as int),
                        maxLines: 1,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: ongoing
                            ? colors.secondaryContainer
                            : colors.surfaceContainer,
                        borderRadius: appCorners(14),
                      ),
                      child: Text(
                        displayOption('stage', o['stage']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: ongoing
                              ? colors.onSecondaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(payState(o)),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
