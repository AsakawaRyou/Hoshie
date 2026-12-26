import 'dart:io';
import 'dart:async' show Timer;

import 'package:flutter/foundation.dart' show mapEquals, defaultTargetPlatform;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:workmanager/workmanager.dart'
    show Workmanager, Constraints, NetworkType;

import 'cloud_transport.dart';
import 'cloud_limits.dart';

import 'dart:typed_data' show Uint8List;
import 'dart:ui' as ui;
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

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
part 'order_alarm.dart';
part 'editor.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final db = await openStore();
    exchange = ExchangeService(db);
    await _readHomeFxPreference();
    await loadConfig(db);
    final folder = await getApplicationDocumentsDirectory();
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
    final pref = await db.query(
      'settings',
      where: 'key=?',
      whereArgs: ['theme'],
    );
    runApp(Hoshie(db, folder, pref.isEmpty ? 0 : pref.first['value'] as int));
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

int get avatarSeed => monochrome
    ? HSLColor.fromColor(Color(seed)).withSaturation(0).toColor().toARGB32()
    : seed;

BorderRadius appCorners(double radius) =>
    BorderRadius.circular(monochrome && radius > 12 ? 12 : radius);

ThemeData hoshieTheme(
  Brightness brightness, {
  int? previewSeed,
  bool? previewMonochrome,
}) {
  final mono = previewMonochrome ?? monochrome;
  final colors = appearanceColors(brightness, previewSeed ?? seed, mono);
  const compact = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );
  return ThemeData(
    useMaterial3: true,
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
      iconColor: colors.onSurfaceVariant,
      subtitleTextStyle: TextStyle(
        fontSize: 13,
        height: 1.5,
        color: colors.onSurfaceVariant,
      ),
      titleTextStyle: TextStyle(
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

AppBar sectionBar(int page, String title, {int? count}) => AppBar(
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
  const Hoshie(this.db, this.folder, this.mode, {super.key});
  @override
  State<Hoshie> createState() => _HoshieState();
}

class _HoshieState extends State<Hoshie> {
  late int mode = widget.mode;
  bool chooseLanguage = !initialized;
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
      child: child,
      builder: (context, page) =>
          CloudIndexProgress(phase: cloudRunner.indexPhase, child: page!),
    ),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: locales,
    locale: locales[language],
    theme: hoshieTheme(Brightness.light),
    darkTheme: hoshieTheme(Brightness.dark),
    themeMode: ThemeMode.values[mode],
    home: chooseLanguage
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
              mode = value;
              chooseAppearance = false;
              chooseProfile = true;
            }),
            back: () => setState(() {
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
          ),
  );
}

class Home extends StatefulWidget {
  final Database db;
  final Directory folder;
  final int mode;
  final VoidCallback refreshLanguage;
  final ValueChanged<int> changeMode;
  const Home(
    this.db,
    this.folder,
    this.mode,
    this.refreshLanguage,
    this.changeMode, {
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

const orderFilters = ['全部', '进行中', '待付款', '已完成', '已取消', '计划中'];

class _HomeState extends State<Home>
    with WidgetsBindingObserver, CloudSyncSurface<Home> {
  int page = 0, filter = 0;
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

  void _selectFilter(int index) {
    _filterChanged = true;
    setState(() {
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

  Future<void> statistics() async {
    final selected = await Navigator.push<OrderFilter>(
      context,
      MaterialPageRoute<OrderFilter>(builder: (_) => StatsPage(orders)),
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
        if ((result.groups['kind']?.isNotEmpty ?? false) &&
            [1, 3, 4, 5].contains(filter)) {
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
  Future<void> _openReminder() async {
    if (!_hasReminderBridge || !ready || !mounted) return;
    try {
      final target = await documents.invokeMapMethod<String, dynamic>(
        'takeReminder',
      );
      if (!mounted || target == null || !validDay(target['day'])) return;
      final id = target['orderId'];
      if (id is int && id > 0) {
        final rows = await readOrders(widget.db);
        if (!mounted) return;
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
  List<String> get names => [tr('首页'), tr('约稿'), tr('角色'), tr('画师'), tr('我的')];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_hasReminderBridge) {
      documents.setMethodCallHandler((call) async {
        if (call.method == 'reminderTap') await _openReminder();
      });
    }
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
    _homeScroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> reload() async {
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
    try {
      await syncEvents(events);
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    }
  }

  Future<void> open(Widget screen) async {
    await Navigator.of(context)
        .push<Object?>(MaterialPageRoute<Object?>(builder: (_) => screen));
    if (mounted) {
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
  Widget tile(RowData o) =>
      OrderListRow(o, sortOrdered: sortOrdered, onTap: () => details(o));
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
    return ListView(
      controller: _homeScroll,
      padding: const EdgeInsets.only(bottom: 100),
      children: [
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
            orders.isEmpty ? tr('点击右下角的 +，记录第一份约稿') : tr('暂无进行中的约稿'),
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
      ],
    );
  }

  Widget groupBar() => Padding(
    padding: const EdgeInsets.only(left: 16, right: 8),
    child: Row(
      children: [
        Flexible(
          child: PopupMenuButton<GroupMode>(
            initialValue: grouping,
            tooltip: groupLabel(grouping),
            onSelected: (mode) => setState(() {
              grouping = mode;
              folded.clear();
            }),
            itemBuilder: (_) => [
              for (final m in GroupMode.values)
                CheckedPopupMenuItem(
                  value: m,
                  checked: m == grouping,
                  child: Text(groupLabel(m)),
                ),
            ],
            child: SizedBox(
              height: 48,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.view_agenda_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      groupLabel(grouping),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: colors.primary),
                    ),
                  ),
                  Icon(Icons.expand_more, size: 18, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
  Iterable<Widget> groupedRows(List<RowData> sorted) sync* {
    if (grouping == GroupMode.none) {
      yield* sorted.map(tile);
      return;
    }
    for (final group in orderGroups(
      sorted,
      grouping,
      characters,
      artists: artistNames,
    )) {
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
      yield Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
        child: Material(
          color: surface,
          borderRadius: appCorners(14),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: tint == null
                ? null
                : Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tint,
                      border: Border.all(color: colors.outline.withAlpha(85)),
                    ),
                  ),
            minLeadingWidth: 11,
            horizontalTitleGap: 10,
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
                Text(group.rows.length.toString()),
                const SizedBox(width: 8),
                Icon(closed ? Icons.expand_more : Icons.expand_less, size: 20),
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
      if (!closed) {
        yield* group.rows.map(tile);
      }
    }
  }

  List<RowData> visibleOrders() => orders
      .where(
        (o) =>
            advanced.accepts(o) &&
            [
              true,
              active(o),
              balance(o) > 0,
              kind(o) == '已完成',
              kind(o) == '已取消',
              kind(o) == '计划中',
            ][filter] &&
            [
              o['title'],
              o['artist'],
              displayOption('platform', o['platform']),
              o['oc'],
              for (final tag in orderTags(o)) tag['name'],
            ].join(' ').toLowerCase().contains(query),
      )
      .toList();
  Widget list(List<RowData> shown) {
    return ListView(
      key: ValueKey(listRevision),
      padding: const EdgeInsets.only(bottom: 100),
      children: [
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
        ...groupedRows(byDate(shown, ordersNewest, ordered: sortOrdered)),
      ],
    );
  }

  Widget people() {
    String count(RowData c) => orderCount(
      orders.where((o) => characterIds(o).contains(c['id'])).length,
    );
    void show(RowData c) => open(CharacterPage(widget.db, widget.folder, c));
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
                            width: (box.maxWidth - 12) / 2,
                            child: Material(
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
                      ],
                    ),
                  ),
                )
              else
                for (final c in matches)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 5,
                    ),
                    leading: avatar(widget.folder, c),
                    title: Text('${c['name']}'),
                    subtitle: Text(count(c)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => show(c),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  final _syncArtists = GlobalKey<_ArtistsPageState>();
  Future<void> _pullCloud() async {
    if (!mounted || cloudRunner.config == null) {
      return;
    }
    if (cloudRunner.busy || cloudRunner.checking) {
      message(context, _c('busy'));
      return;
    }
    await cloudRunner.tick(this, force: true, manual: true);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    message(
      context,
      _c(cloudRunner.status.isEmpty ? 'done' : cloudRunner.status),
    );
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
        ProfileHeader(
          widget.folder,
          nickname,
          personalImage,
          () => open(ProfilePage(widget.db, widget.folder)),
        ),
        OrderCounts(orders, now, onSelect: showFiltered),
        panel(PaymentSummary(orders, now)),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 6,
          ),
          leading: const Icon(Icons.insights_outlined),
          title: Text(tr('数据统计')),
          trailing: const Icon(Icons.chevron_right),
          onTap: statistics,
        ),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = visibleOrders();
    return Scaffold(
      appBar: sectionBar(
        page,
        page == 0 ? 'Hoshie' : names[page],
        count: page == 1 && ready ? shown.length : null,
      ),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : _cloudTabs(
              IndexedStack(
                index: page,
                children: [
                  home(),
                  list(shown),
                  people(),
                  page == 3
                      ? ArtistsPage(
                          widget.db,
                          widget.folder,
                          key: _syncArtists,
                          onChanged: reload,
                          grid: artistGrid,
                          onLayout: (v) => changeLayout(v, artist: true),
                        )
                      : const SizedBox.shrink(),
                  personalPage(),
                ],
              ),
            ),
      floatingActionButton: !ready || page > 3
          ? null
          : page == 3
          ? FloatingActionButton(
              tooltip: tr('添加画师'),
              onPressed: () {
                final state = _syncArtists.currentState;
                if (state != null && !state.loading) {
                  state.addArtist();
                }
              },
              child: const Icon(Icons.add),
            )
          : FloatingActionButton(
              tooltip: page == 2 ? tr('添加角色') : tr('添加约稿'),
              onPressed: () {
                if (page == 2) {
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
              },
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (i) {
          FocusScope.of(context).unfocus();
          setState(() => page = i);
        },
        destinations: [
          for (int i = 0; i < names.length; i++)
            NavigationDestination(
              label: names[i],
              selectedIcon: Icon(
                [
                  Icons.home,
                  Icons.assignment,
                  Icons.people,
                  Icons.brush,
                  Icons.account_circle,
                ][i],
              ),
              icon: Icon(
                [
                  Icons.home_outlined,
                  Icons.assignment_outlined,
                  Icons.people_outline,
                  Icons.brush_outlined,
                  Icons.account_circle_outlined,
                ][i],
              ),
            ),
        ],
      ),
    );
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
  Widget build(BuildContext context) {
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
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
