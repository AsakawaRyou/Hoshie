part of 'main.dart';

Future<bool> _loadHttpSetting() async {
  try {
    return (await loadCloudRate()).allowHttp;
  } catch (_) {
    // Never opt in when the device setting cannot be read.
    return false;
  }
}

Widget _cloudUrlField(
  bool s3,
  Future<bool> permission,
  Widget Function(String, String) field,
) => FutureBuilder<bool>(
  future: permission,
  builder: (context, snapshot) {
    final label = s3 ? 'Endpoint' : _c('url');
    final suffix = s3 || language == 2 ? ' (HTTPS)' : '（HTTPS）';
    return field('url', snapshot.data == true ? label : '$label$suffix');
  },
);

String _rateText(String key) {
  const labels = {
    'advanced': ['高级设置', '進階設定', 'Advanced settings', '詳細設定'],
    'http': [
      '允许 HTTP 连接云同步',
      '允許 HTTP 連線進行雲端同步',
      'Allow HTTP for cloud sync',
      'クラウド同期で HTTP 接続を許可',
    ],
    'httpNote': [
      'HTTP 不加密传输，账号凭据和同步数据可能泄露。建议使用 HTTPS。此设置仅在新增或编辑连接时生效，不影响已保存的连接。',
      'HTTP 傳輸未加密，帳號憑證和同步資料可能洩漏。建議使用 HTTPS。此設定僅在新增或編輯連線時生效，不影響已儲存的連線。',
      'HTTP is unencrypted and may expose credentials and data. Use HTTPS when possible. This setting applies only when adding or editing a connection. Saved connections are unaffected.',
      'HTTP は通信を暗号化しないため、認証情報やデータが漏れる恐れがあります。HTTPS を推奨します。この設定は接続の追加・編集時のみ適用され、保存済みの接続には影響しません。',
    ],
    'enable': ['启用速率限制', '啟用速率限制', 'Limit request rate', 'リクエスト数を制限'],
    'one': ['每秒最多请求次数', '每秒最多請求次數', 'Requests per second', '1 秒あたりの上限'],
    'ten': [
      '每 10 秒最多请求次数',
      '每 10 秒最多請求次數',
      'Requests per 10 seconds',
      '10 秒あたりの上限',
    ],
    'note': [
      '两项限制同时生效，前台和后台同步共用额度。',
      '兩項限制同時生效，前景和背景同步共用額度。',
      'Both limits apply. Foreground and background sync share the same quota.',
      '両方の上限が適用され、バックグラウンド同期も同じ枠を使用します。',
    ],
    'off': [
      '已关闭应用内限速。请求过快时，云存储服务可能暂时拒绝同步。',
      '已關閉應用程式內限速。請求過快時，雲端服務可能暫時拒絕同步。',
      'No app limit. Your storage provider may temporarily reject frequent requests.',
      '制限はオフです。リクエストが多いとサービス側で一時的に制限されることがあります。',
    ],
    'reset': ['恢复默认值', '恢復預設值', 'Restore defaults', '初期値に戻す'],
    'range': [
      '请输入范围内的整数',
      '請輸入範圍內的整數',
      'Enter a whole number in range',
      '範囲内の整数を入力してください',
    ],
  };
  return labels[key]![language];
}

class _AdvancedSyncPage extends StatefulWidget {
  const _AdvancedSyncPage();
  @override
  State<_AdvancedSyncPage> createState() => _AdvancedSyncState();
}

class _AdvancedSyncState extends State<_AdvancedSyncPage> {
  late Future<CloudRate> _load = loadCloudRate();
  @override
  Widget build(BuildContext context) => FutureBuilder<CloudRate>(
    future: _load,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return CloudRateForm(initial: snapshot.data!, save: saveCloudRate);
      }
      return Scaffold(
        appBar: AppBar(title: Text(_rateText('advanced'))),
        body: Center(
          child: snapshot.hasError
              ? TextButton(
                  onPressed: () => setState(() {
                    _load = loadCloudRate();
                  }),
                  child: Text(tr('重试')),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}

class CloudRateForm extends StatefulWidget {
  final CloudRate initial;
  final Future<void> Function(CloudRate) save;
  const CloudRateForm({super.key, required this.initial, required this.save});
  @override
  State<CloudRateForm> createState() => _CloudRateFormState();
}

class _CloudRateFormState extends State<CloudRateForm> {
  late bool enabled = widget.initial.enabled;
  late bool allowHttp = widget.initial.allowHttp;
  late final one = TextEditingController(text: widget.initial.one.toString());
  late final ten = TextEditingController(text: widget.initial.ten.toString());
  bool busy = false;
  @override
  void dispose() {
    one.dispose();
    ten.dispose();
    super.dispose();
  }

  int? parse(TextEditingController field, int max) {
    final n = int.tryParse(field.text);
    return n != null && n >= 1 && n <= max ? n : null;
  }

  void reset() {
    FocusScope.of(context).unfocus();
    setState(() {
      const defaults = CloudRate();
      enabled = defaults.enabled;
      allowHttp = defaults.allowHttp;
      one.text = defaults.one.toString();
      ten.text = defaults.ten.toString();
    });
  }

  Future<void> submit() async {
    if (busy) {
      return;
    }
    FocusScope.of(context).unfocus();
    final rate = CloudRate(
      enabled: enabled,
      allowHttp: allowHttp,
      one: parse(one, 30) ?? widget.initial.one,
      ten: parse(ten, 250) ?? widget.initial.ten,
    );
    setState(() => busy = true);
    try {
      await widget.save(rate);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        message(context, tr('保存失败'));
      }
    }
  }

  Widget input(TextEditingController field, int max, String key) => TextField(
    controller: field,
    enabled: enabled && !busy,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: _rateText(key),
      helperText: '1 – $max',
      errorText: enabled && parse(field, max) == null
          ? _rateText('range')
          : null,
      border: const OutlineInputBorder(),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final valid =
        !enabled || (parse(one, 30) != null && parse(ten, 250) != null);
    return _DraftGuard(
      values: [enabled, one.text, ten.text, allowHttp],
      busy: busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_rateText('advanced')),
          actions: [
            TextButton(
              onPressed: busy || !valid ? null : submit,
              child: Text(tr('保存')),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_rateText('enable')),
                value: enabled,
                onChanged: busy
                    ? null
                    : (v) {
                        FocusScope.of(context).unfocus();
                        setState(() => enabled = v);
                      },
              ),
              Text(
                _rateText(enabled ? 'note' : 'off'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              input(one, 30, 'one'),
              const SizedBox(height: 18),
              input(ten, 250, 'ten'),
              const Divider(height: 32),
              SwitchListTile(
                key: const ValueKey('cloud-allow-http'),
                contentPadding: EdgeInsets.zero,
                title: Text(_rateText('http')),
                value: allowHttp,
                onChanged: busy ? null : (v) => setState(() => allowHttp = v),
              ),
              Text(
                _rateText('httpNote'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: busy ? null : reset,
                  child: Text(_rateText('reset')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
