part of 'main.dart';

String _updateText(String key) {
  const labels = {
    'title': ['检查更新', '檢查更新', 'Check for updates', 'アップデートを確認'],
    'auto': ['启动时自动检查', '啟動時自動檢查', 'Check on startup', '起動時に自動で確認'],
    'about': [
      '仅检查 GitHub 正式版，不会自动下载或安装。',
      '僅檢查 GitHub 正式版，不會自動下載或安裝。',
      'Checks stable GitHub releases only. No automatic downloads or installation.',
      'GitHub の正式版のみを確認します。自動ダウンロードやインストールは行いません。',
    ],
    'checking': ['正在检查…', '正在檢查…', 'Checking…', '確認中…'],
    'now': ['立即检查', '立即檢查', 'Check now', '今すぐ確認'],
    'latest': ['已是最新版本', '已是最新版本', 'Up to date', '最新バージョンです'],
    'new': ['发现新版本', '發現新版本', 'Update available', '新しいバージョンがあります'],
    'currentVersion': ['当前版本', '目前版本', 'Current version', '現在のバージョン'],
    'newVersion': ['新版本', '新版本', 'New version', '新しいバージョン'],
    'later': ['稍后再说', '稍後再說', 'Later', '後で'],
    'view': ['查看更新', '查看更新', 'View release', '詳細を見る'],
    'fail': [
      '检查失败，请稍后重试',
      '檢查失敗，請稍後再試',
      'Check failed. Try again later.',
      '確認できませんでした。後でもう一度お試しください。',
    ],
    'pref': [
      '无法读取设置，请重试',
      '無法讀取設定，請重試',
      'Could not read preference. Retry.',
      '設定を読み込めません。再試行してください。',
    ],
  };
  return labels[key]![language];
}

final _tagPattern = RegExp(r'^v?([0-9]{1,9})\.([0-9]{1,9})\.([0-9]{1,9})$');
String? newerHoshieTag(String current, Object? data) {
  if (data is! Map ||
      data['draft'] != false ||
      data['prerelease'] != false ||
      data['tag_name'] is! String) {
    throw const FormatException();
  }
  final tag = data['tag_name'] as String;
  final a = _tagPattern.firstMatch(current), b = _tagPattern.firstMatch(tag);
  if (a == null || b == null) {
    throw const FormatException();
  }
  for (var i = 1; i <= 3; i++) {
    final delta = int.parse(b[i]!) - int.parse(a[i]!);
    if (delta != 0) {
      return delta > 0 ? tag : null;
    }
  }
  return null;
}

const _checkKey = 'hoshie.autoCheckUpdates';
bool hoshieAutoCheckEnabled(String? saved) => saved == null || saved == '1';
Future<bool> _enabledUpdates() async =>
    hoshieAutoCheckEnabled(await _vault.read(key: _checkKey));
Future<String?> _requestRelease() async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..userAgent = 'Hoshie/$_hoshieVersion';
  Future<String?> fetch() async {
    final req = await client.getUrl(
      Uri.https('api.github.com', '/repos/AsakawaRyou/Hoshie/releases/latest'),
    );
    req.followRedirects = false;
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close();
    if (res.statusCode != 200) {
      throw const FormatException();
    }
    final bytes = <int>[];
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 1024 * 1024) {
        throw const FormatException();
      }
      bytes.addAll(chunk);
    }
    return newerHoshieTag(_hoshieVersion, jsonDecode(utf8.decode(bytes)));
  }

  try {
    return await fetch().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}

Future<String?>? _checkPending;
Future<String?> _latestTag() =>
    _checkPending ??= _requestRelease().whenComplete(() {
      _checkPending = null;
    });
void _viewRelease(BuildContext context, String tag) {
  openLink(context, '$hoshieRepository/releases/tag/$tag');
}

Future<bool?> _showWindowsUpdate(BuildContext context, String tag) {
  final version = tag.startsWith('v') ? tag : 'v$tag';
  return showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        alignment: Alignment.center,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${_updateText("currentVersion")}  v$_hoshieVersion'),
            const SizedBox(height: 10),
            Text(
              '${_updateText("newVersion")}  $version',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_updateText('later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_updateText('view')),
          ),
        ],
      );
    },
  );
}

SnackBar startupUpdateNotice(ThemeData theme, String tag, VoidCallback onView) {
  final colors = theme.colorScheme;
  final label = '${_updateText("new")} $tag';
  return SnackBar(
    persist: false,
    duration: const Duration(seconds: 5),
    dismissDirection: DismissDirection.vertical,
    behavior: SnackBarBehavior.floating,
    elevation: 0,
    backgroundColor: colors.surfaceContainerHigh,
    shape: RoundedRectangleBorder(
      borderRadius: appCorners(18),
      side: BorderSide(color: colors.outlineVariant),
    ),
    actionOverflowThreshold: 0.36,
    content: Row(
      children: [
        Icon(Icons.arrow_circle_up_rounded, color: colors.primary, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
    action: SnackBarAction(
      label: _updateText('view'),
      textColor: colors.primary,
      onPressed: onView,
    ),
  );
}

bool _startupChecked = false;
Future<void> _checkAtStartup(BuildContext context) async {
  if (_startupChecked) {
    return;
  }
  _startupChecked = true;
  try {
    if (!await _enabledUpdates()) {
      return;
    }
    final tag = await _latestTag();
    if (tag == null ||
        !await _enabledUpdates() ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (_windows) {
      final view = await _showWindowsUpdate(context, tag);
      if (view == true && context.mounted) {
        _viewRelease(context, tag);
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      startupUpdateNotice(Theme.of(context), tag, () {
        if (context.mounted) _viewRelease(context, tag);
      }),
    );
  } catch (_) {
    /* Startup stays quiet when offline. */
  }
}

class _UpdatesPage extends StatefulWidget {
  const _UpdatesPage();
  @override
  State<_UpdatesPage> createState() => _UpdatesState();
}

class _UpdatesState extends State<_UpdatesPage> {
  bool auto = true, loading = true, unavailable = false, busy = false;
  String? tag;
  String status = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await _enabledUpdates();
      if (mounted) {
        setState(() {
          auto = value;
          unavailable = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => unavailable = true);
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> toggle(bool value) async {
    setState(() => loading = true);
    try {
      await _vault.write(key: _checkKey, value: value ? '1' : '0');
      if (mounted) {
        setState(() => auto = value);
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('保存失败'));
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> check() async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      tag = null;
      status = 'checking';
    });
    try {
      final result = await _latestTag();
      if (mounted) {
        setState(() {
          tag = result;
          status = result == null ? 'latest' : 'new';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => status = 'fail');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_updateText('title'))),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 24),
          if (defaultTargetPlatform == TargetPlatform.android)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: Image.asset(
                  'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
                  width: 80,
                  height: 80,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          Text(
            'Hoshie',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          const Text('v$_hoshieVersion', textAlign: TextAlign.center),
          const SizedBox(height: 28),
          if (unavailable)
            TextButton(
              onPressed: loading ? null : load,
              child: Text(_updateText('pref')),
            )
          else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_updateText('auto')),
              subtitle: Text(_updateText('about')),
              value: auto,
              onChanged: loading ? null : toggle,
            ),
          const SizedBox(height: 20),
          if (status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  [_updateText(status), if (tag != null) tag!].join(' '),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          FilledButton(
            onPressed: busy
                ? null
                : tag != null
                ? () => _viewRelease(context, tag!)
                : check,
            child: busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_updateText(tag == null ? 'now' : 'view')),
          ),
          if (tag != null)
            TextButton(onPressed: check, child: Text(_updateText('now'))),
        ],
      ),
    ),
  );
}
