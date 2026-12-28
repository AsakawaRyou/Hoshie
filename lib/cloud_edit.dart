part of 'main.dart';

String _editCloudLabel(String key) {
  const labels = {
    'edit': ['编辑连接', '編輯連線', 'Edit connection', '接続設定を編集'],
    'save': ['验证并保存', '驗證並儲存', 'Verify and save', '確認して保存'],
    'saved': ['连接设置已更新', '連線設定已更新', 'Connection updated', '接続設定を更新しました'],
    'keep': [
      '留空保留原值',
      '留空保留原值',
      'Leave blank to keep current value',
      '空欄で現在の値を維持',
    ],
    'again': [
      '地址已变更，请重新输入凭据。',
      '位址已變更，請重新輸入憑證。',
      'Address changed. Re-enter credentials.',
      '接続先が変わりました。認証情報を再入力してください。',
    ],
    'target': ['切换云端目录？', '切換雲端目錄？', 'Switch cloud folders?', '保存先を変更しますか？'],
    'other': [
      '此连接指向另一份云端数据。保存后将暂停自动同步，请在云同步页面手动同步并核对数据。',
      '此連線指向另一份雲端資料。儲存後將暫停自動同步，請手動同步並核對資料。',
      'This connection points to a different dataset. Automatic sync will pause until you sync manually and review the data.',
      '別のデータに接続しています。保存後は自動同期を停止します。手動同期で内容を確認してください。',
    ],
    'empty': [
      '此目录没有云端索引。保存后将暂停自动同步。请在云同步页面手动同步，确认后再上传本机数据。',
      '此目錄沒有雲端索引。儲存後將暫停自動同步。請手動同步，確認後再上傳本機資料。',
      'No index was found. Saving pauses automatic sync. Sync manually to confirm before uploading local data.',
      '索引がありません。保存後は自動同期を停止します。手動同期で確認してからアップロードしてください。',
    ],
    'switch': ['切换并暂停同步', '切換並暫停同步', 'Switch and pause sync', '変更して同期を停止'],
  };
  return labels[key]![language];
}

// Only accept editable fields. Never send saved credentials to a new endpoint.
CloudMap editedCloudConfig(CloudMap original, CloudMap fields) {
  final s3 = original['kind'] == 'S3';
  final candidate = Map<String, String>.of(original);
  if (fields.containsKey('directory')) {
    candidate['directory'] = cloudDirectory(fields['directory']).join('/');
  }
  for (final k in [
    'url',
    if (s3) ...['bucket', 'region'],
  ]) {
    candidate[k] = (fields[k] ?? original[k] ?? '').trim();
  }
  final user = (fields['user'] ?? (s3 ? '' : original['user'] ?? '')).trim();
  final secret = fields['secret'] ?? '';
  if (candidate['url'] != original['url'] &&
      (secret.isEmpty || (s3 && user.isEmpty))) {
    throw const CloudIssue('editCredentials');
  }
  if (!s3 || user.isNotEmpty) {
    candidate['user'] = user;
  }
  if (secret.isNotEmpty) {
    candidate['secret'] = secret;
  }
  if ((candidate['user'] ?? '').isEmpty ||
      (candidate['secret'] ?? '').isEmpty) {
    throw const CloudIssue('address');
  }
  if (s3 && candidate['region']!.isEmpty) {
    throw const CloudIssue('regionRequired');
  }
  cloudRoot(candidate);
  return candidate;
}

String? editedCloudDataset(CloudFile? head) {
  if (head == null) {
    return null;
  }
  final doc = jsonDecode(utf8.decode(head.bytes));
  if (doc is! Map ||
      !acceptsIndexFormat(doc['format']) ||
      doc['dataset'] is! String ||
      !_identity.hasMatch(doc['dataset'] as String) ||
      doc['index'] is! Map) {
    throw const CloudIssue('invalid');
  }
  final index = doc['index'] as Map;
  if (!_single.every(index.containsKey) ||
      !index.values.every((x) => x is String && _digestName.hasMatch(x))) {
    throw const CloudIssue('invalid');
  }
  try {
    CloudObjects.read(doc);
  } catch (_) {
    throw const CloudIssue('invalid');
  }
  return doc['dataset'] as String;
}

class _ConnectionEditor extends StatefulWidget {
  final Database db;
  final CloudMap original;
  const _ConnectionEditor(this.db, this.original);
  @override
  State<_ConnectionEditor> createState() => _ConnectionEditorState();
}

class _ConnectionEditorState extends State<_ConnectionEditor> {
  bool get s3 => widget.original['kind'] == 'S3';
  late final CloudMap fields = {
    'url': widget.original['url'] ?? '',
    'directory': widget.original['directory'] ?? '',
    if (s3) 'region': widget.original['region'] ?? '',
    if (s3) 'bucket': widget.original['bucket'] ?? '',
    'user': s3 ? '' : widget.original['user'] ?? '',
    'secret': '',
  };
  bool working = false;
  String notice = '';
  Future<bool> approve(bool missing) async {
    if (!mounted) {
      return false;
    }
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(_editCloudLabel('target')),
            content: Text(_editCloudLabel(missing ? 'empty' : 'other')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(_editCloudLabel('switch')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> submit(bool save) async {
    if (working) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      working = true;
      notice = '';
    });
    try {
      final c = editedCloudConfig(widget.original, fields);
      final ok = await cloudRunner.verifyEdit(
        widget.db,
        widget.original,
        c,
        save,
        approve,
        () => mounted && ModalRoute.of(context)?.isCurrent == true,
      );
      if (!mounted || !ok) {
        return;
      }
      if (save) {
        Navigator.of(context).pop(true);
      } else {
        notice = _c('ok');
      }
    } catch (e) {
      final code = _errorCode(e);
      notice = code == 'editCredentials' ? _editCloudLabel('again') : _c(code);
    } finally {
      if (mounted) {
        setState(() => working = false);
      }
    }
  }

  Widget field(String key, String title) {
    final hidden = key == 'secret' || (s3 && key == 'user');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        key: ValueKey('cloud-edit-$key'),
        initialValue: fields[key],
        obscureText: hidden,
        autocorrect: false,
        enableSuggestions: !hidden,
        enableIMEPersonalizedLearning: !hidden,
        keyboardType: hidden
            ? TextInputType.visiblePassword
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: title,
          border: const OutlineInputBorder(),
          helperMaxLines: 3,
          helperText: hidden
              ? _editCloudLabel(
                  fields['url']!.trim() == widget.original['url']
                      ? 'keep'
                      : 'again',
                )
              : null,
        ),
        onChanged: (value) => setState(() {
          fields[key] = value;
          notice = '';
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: fields,
    busy: working,
    child: Scaffold(
      appBar: AppBar(title: Text(_editCloudLabel('edit'))),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: working,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                widget.original['kind']!,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              field('url', s3 ? 'Endpoint (HTTPS)' : _c('url')),
              if (s3) ...[field('bucket', 'Bucket'), field('region', 'Region')],
              field('directory', _c('directory')),
              field('user', s3 ? 'Access Key ID' : _c('user')),
              field('secret', s3 ? 'Secret Access Key' : _c('password')),
              if (notice.isNotEmpty)
                Semantics(liveRegion: true, child: Text(notice)),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: cloudRunner,
                builder: (context, _) {
                  final busy =
                      working || cloudRunner.busy || cloudRunner.checking;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (busy) ...[
                        const LinearProgressIndicator(),
                        Text(
                          _c(
                            cloudRunner.connecting
                                ? cloudRunner.indexPhase
                                : 'busy',
                          ),
                        ),
                      ],
                      FilledButton(
                        onPressed: busy ? null : () => submit(true),
                        child: Text(_editCloudLabel('save')),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => submit(false),
                        child: Text(_c('test')),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
