part of 'main.dart';

String _c(String k) {
  const labels = {
    'directory': [
      '同步目录（可选，如 Backup/Hoshie）',
      '同步目錄（選填，如 Backup/Hoshie）',
      'Sync folder (optional, e.g. Backup/Hoshie)',
      '同期先（任意、例 Backup/Hoshie）',
    ],
    'directoryInvalid': [
      '请输入相对目录，用 / 分隔，不要包含 .. 或网址',
      '請輸入相對目錄，以 / 分隔，不要包含 .. 或網址',
      'Use a relative folder path separated by / without .. or a URL.',
      '/ 区切りの相対パスを入力してください。.. や URL は使えません。',
    ],
    'HTTP 401': [
      '云同步认证失败（HTTP 401），请检查账号和凭据',
      '雲端同步驗證失敗（HTTP 401），請檢查帳號和憑證',
      'Cloud sync authentication failed (HTTP 401). Check your credentials.',
      'クラウド同期の認証に失敗しました（HTTP 401）。認証情報を確認してください。',
    ],
    'authPaused': [
      '认证失败（HTTP 401），已暂停自动同步。请检查凭据后手动同步或编辑连接。',
      '驗證失敗（HTTP 401），已暫停自動同步。請檢查憑證後手動同步或編輯連線。',
      'Authentication failed (HTTP 401). Automatic sync paused. Check your credentials, then sync manually or edit the connection.',
      '認証失敗（HTTP 401）のため自動同期を停止しました。認証情報を確認し、手動で同期するか接続設定を編集してください。',
    ],
    'authPauseStorage': [
      '本次同步已完成，但未能解除自动同步暂停，请重新验证并保存连接。',
      '本次同步已完成，但未能解除自動同步暫停，請重新驗證並儲存連線。',
      'Sync completed, but automatic sync is still paused. Verify and save the connection again.',
      '同期は完了しましたが、自動同期は停止中です。接続を再確認して保存してください。',
    ],
    'HTTP 429': [
      '云同步请求过于频繁（HTTP 429），请稍后重试',
      '雲端同步請求過於頻繁（HTTP 429），請稍後再試',
      'Too many cloud sync requests (HTTP 429). Try again later.',
      'クラウド同期のリクエストが多すぎます（HTTP 429）。しばらくしてから再試行してください。',
    ],
    'davFolder409': [
      '无法创建 hoshie-app-data（HTTP 409）。请检查 WebDAV 地址对应的上级目录是否存在，并确认有创建文件夹的权限。',
      '無法建立 hoshie-app-data（HTTP 409）。請檢查 WebDAV 上層目錄是否存在，並確認有建立資料夾的權限。',
      'Could not create hoshie-app-data (HTTP 409). Check that the configured WebDAV parent folder exists and allows creating folders.',
      'hoshie-app-data を作成できません（HTTP 409）。WebDAV の親フォルダが存在し、フォルダを作成できることを確認してください。',
    ],

    'connectDav': [
      '正在连接 WebDAV…',
      '正在連線 WebDAV…',
      'Connecting to WebDAV…',
      'WebDAV に接続中…',
    ],
    'connectS3': ['正在连接 S3…', '正在連線 S3…', 'Connecting to S3…', 'S3 に接続中…'],
    'cloudLoading': [
      '正在读取云端数据…',
      '正在讀取雲端資料…',
      'Loading cloud data…',
      'クラウドデータを読み込み中…',
    ],
    'localPresent': [
      '本机已有记录，已暂停同步。请稍后在设置中配置。',
      '本機已有記錄，已暫停同步。請稍後在設定中配置。',
      'Local records found. Sync paused. Connect later in Settings.',
      '端末にデータがあるため同期を停止しました。後で設定から接続してください。',
    ],
    'initialNote': [
      '已有云端数据时将自动恢复，包含昵称、头像和偏好设置。空目录将创建新索引。',
      '已有雲端資料時將自動還原，包含暱稱、頭像和偏好設定。空目錄將建立新索引。',
      'Existing cloud data, including your profile and preferences, will be restored automatically. An empty folder gets a new index.',
      'クラウドにデータがあればプロフィールと設定を含めて自動復元します。空のフォルダには索引を作成します。',
    ],

    'indexCreating': [
      '正在创建云端索引…',
      '正在建立雲端索引…',
      'Creating cloud index…',
      'クラウドの索引を作成中…',
    ],
    'indexRebuilding': [
      '正在重建云端索引…',
      '正在重建雲端索引…',
      'Rebuilding cloud index…',
      'クラウドの索引を再作成中…',
    ],
    'regionRequired': [
      '请填写 Region',
      '請填寫 Region',
      'Enter a region',
      'Region を入力してください',
    ],

    'newFolder': ['切换到新目录', '切換到新目錄', 'Switch folder', 'フォルダを切り替える'],
    'folderNote': [
      '同步已暂停。将使用 hoshie-app-data/。若新目录为空，将上传本机数据。旧目录会保留，不会自动搬移文件。',
      '同步已暫停。將使用 hoshie-app-data/。新目錄為空時將上傳本機資料。舊目錄會保留，不會自動搬移檔案。',
      'Sync paused. An empty hoshie-app-data/ folder will receive local data. The old folder will not be moved or deleted.',
      '同期を停止しています。hoshie-app-data/ が空なら端末のデータを送信します。旧フォルダは移動・削除しません。',
    ],

    'sync': ['云同步', '雲端同步', 'Cloud sync', 'クラウド同期'],
    'intro': [
      '使用自己的云存储在设备之间同步。也可以稍后在设置中配置。',
      '使用自己的雲端儲存空間在裝置間同步，也可以稍後在設定中配置。',
      'Sync across devices using your own storage. You can set this up later in Settings.',
      'お使いのストレージで端末間を同期します。あとから設定することもできます。',
    ],
    'setup': ['配置云同步', '設定雲端同步', 'Set up cloud sync', '同期を設定'],
    'later': ['暂时跳过', '暫時略過', 'Skip for now', 'あとで'],
    'off': ['未配置', '未設定', 'Not configured', '未設定'],
    'now': ['立即同步', '立即同步', 'Sync now', '今すぐ同期'],
    'interval': ['定时同步', '定時同步', 'Sync interval', '同期間隔'],
    'never': ['不定时同步', '關閉定時同步', 'No scheduled sync', '定期同期なし'],
    'minutes': ['分钟', '分鐘', 'min', '分'],
    'windowsHint': [
      '启动、返回前台和修改后自动同步。退出应用后停止同步。',
      '啟動、回到前景和修改後自動同步。結束應用程式後停止同步。',
      'Sync on launch, resume and after edits. Sync stops when the app exits.',
      '起動時、復帰時、変更後に同期します。アプリを終了すると同期も停止します。',
    ],
    'hint': [
      '启动、返回前台和修改数据后自动同步。后台仅上传无冲突的改动。',
      '啟動、回到前景和修改資料後自動同步。背景僅上傳無衝突的變更。',
      'Sync on launch, resume and after edits. Background tasks only upload changes without conflicts.',
      '起動時、復帰時、変更後に同期。バックグラウンドでは競合のない変更のみ送信します。',
    ],
    'privacy': [
      '将上传约稿、付款、联系人、头像和个人资料。云端文件未做端到端加密，请使用私有目录，并先导出 ZIP 备份。',
      '將上傳委託、付款、聯絡人、頭像和個人資料。無端對端加密，請使用私人目錄並先匯出 ZIP 備份。',
      'Includes orders, payments, contacts, avatars and profile. No end-to-end encryption. Use private storage and export a ZIP first.',
      '依頼・支払い・連絡先・画像・プロフィールを送信します。エンドツーエンド暗号化なし。非公開の保存先と ZIP バックアップをご利用ください。',
    ],
    'user': ['用户名', '使用者名稱', 'Username', 'ユーザー名'],
    'password': ['应用密码', '應用程式密碼', 'App password', 'アプリパスワード'],
    'url': [
      '现有目录地址',
      '現有目錄網址',
      'Existing folder URL',
      '既存フォルダの URL',
    ],
    'connect': ['验证并同步', '驗證並同步', 'Verify and sync', '検証して同期'],
    'test': ['测试连接', '測試連線', 'Test connection', '接続テスト'],
    'ok': ['连接测试成功', '連線測試成功', 'Connection verified', '接続できました'],
    'done': ['同步完成', '同步完成', 'Synced', '同期しました'],
    'cancelled': ['同步已取消', '同步已取消', 'Sync cancelled', '同期をキャンセルしました'],
    'notStarted': [
      '同步未能启动，请稍后重试',
      '同步未能啟動，請稍後重試',
      'Sync could not start. Please try again shortly.',
      '同期を開始できませんでした。しばらくしてから再試行してください。',
    ],
    'pending': ['待同步', '待同步', 'Pending', '未同期'],
    'disconnect': ['断开连接', '中斷連線', 'Disconnect', '接続解除'],
    'keep': [
      '保留本地和云端文件，移除此设备上的连接凭据。',
      '保留本機與雲端檔案，移除此裝置的連線憑證。',
      'Keep local and remote files and remove credentials on this device.',
      '端末とクラウドのデータを残し、この端末の認証情報を削除します。',
    ],
    'deferredPull': [
      '云端有变更，返回设置或主页后继续同步',
      '雲端有變更，返回設定或首頁後繼續同步',
      'Cloud changes detected. Return to Settings or Home to finish syncing.',
      'クラウドに変更があります。設定またはホームに戻ると同期を再開します。',
    ],
    'review': [
      '请手动同步并核对云端数据',
      '請手動同步並核對雲端資料',
      'Sync manually to review remote data',
      '手動同期で内容を確認してください',
    ],
    'conflict': [
      '检测到冲突，已暂停自动同步',
      '偵測到衝突，已暫停自動同步',
      'Sync paused due to a conflict',
      '競合により自動同期を停止しました',
    ],
    'unconfirmed': [
      '上次云端写入未确认，已暂停自动同步。请先备份，再手动核对。',
      '上次雲端寫入未確認，已暫停自動同步。請先備份，再手動核對。',
      'The last cloud write is unconfirmed. Auto-sync is paused. Back up before reviewing both copies.',
      '前回の書き込みを確認できないため自動同期を停止しました。バックアップ後に両方のデータを確認してください。',
    ],
    'choose': [
      '云端已有数据。请选择要保留的一方，或取消并先备份。',
      '雲端已有資料。請選擇保留哪一方，或取消並先備份。',
      'Cloud data exists. Choose which copy to keep or cancel to back up first.',
      'クラウドにデータがあります。残す側を選ぶか、キャンセルしてバックアップしてください。',
    ],
    'upload': [
      '用本机全部数据覆盖云端',
      '用本機全部資料覆蓋雲端',
      'Replace all cloud data with local data',
      '端末の内容でクラウド全体を上書き',
    ],
    'download': [
      '用云端全部数据覆盖本机',
      '用雲端全部資料覆蓋本機',
      'Replace all local data with cloud data',
      'クラウドの内容で端末全体を上書き',
    ],
    'confirm': [
      '确认覆盖？未同步的修改将丢失，无法撤销。',
      '確認覆蓋？未同步的變更將遺失，無法復原。',
      'Overwrite? Unsynced changes will be lost. This cannot be undone.',
      '上書きしますか？未同期の変更は失われ、元に戻せません。',
    ],
    'address': [
      '请检查服务器地址和连接参数',
      '請檢查伺服器網址和連線參數',
      'Check the server URL and connection settings',
      'サーバーの URL と接続設定を確認してください',
    ],
    'httpDisabled': [
      '请使用 HTTPS，或在高级设置中开启「允许 HTTP 连接云同步」并保存。',
      '請使用 HTTPS，或在進階設定中開啟「允許 HTTP 連線進行雲端同步」並儲存。',
      'Use HTTPS or enable “Allow HTTP for cloud sync” in Advanced settings and save.',
      'HTTPS を使用するか、詳細設定で「クラウド同期で HTTP 接続を許可」をオンにして保存してください。',
    ],
    'failed': [
      '同步失败，请检查网络、地址和凭据',
      '同步失敗，請檢查網路、網址和憑證',
      'Sync failed. Check network, address and credentials.',
      '接続先と認証情報を確認してください',
    ],
    'standard': ['标准模式', '標準模式', 'Standard', '標準モード'],
    'compatible': ['兼容模式', '相容模式', 'Compatibility', '互換モード'],
    'standardHelp': [
      '通过条件写入防止覆盖其他设备的修改，推荐多设备同步使用。',
      '透過條件寫入避免覆蓋其他裝置的變更，建議用於多裝置同步。',
      'Conditional writes protect other devices’ edits. Recommended for multiple devices.',
      '条件付き書き込みで他の端末の変更を保護します。複数端末での利用におすすめです。',
    ],
    'compatibleHelp': [
      '适合单设备备份，也可多设备同步。写入前后会核对内容，同时修改仍可能互相覆盖。',
      '適合單裝置備份，也能多裝置同步。寫入前後會核對內容，同時修改仍可能互相覆蓋。',
      'Recommended for one device. Multiple devices can sync, but simultaneous edits can overwrite each other despite checks before and after writing.',
      '単一端末でのバックアップにおすすめです。複数端末でも同期できますが、書き込み前後に確認しても同時編集で上書きされる場合があります。',
    ],
    'createCheck': [
      '服务未通过 If-None-Match 检查，可选择兼容模式。',
      '服務未通過 If-None-Match 檢查，可選擇相容模式。',
      'If-None-Match check failed. Try Compatibility.',
      'If-None-Match の確認に失敗しました。互換モードを試してください。',
    ],
    'matchCheck': [
      '服务未通过 If-Match 检查，可选择兼容模式。',
      '服務未通過 If-Match 檢查，可選擇相容模式。',
      'If-Match check failed. Try Compatibility.',
      'If-Match の確認に失敗しました。互換モードを試してください。',
    ],
    'etag': [
      '服务未返回强 ETag，可选择兼容模式。',
      '服務未傳回強 ETag，可選擇相容模式。',
      'Missing strong ETag. Try Compatibility.',
      '強い ETag がありません。互換モードを試してください。',
    ],
    'staleTag': [
      '内容更新后 ETag 未正确变化，可选择兼容模式。',
      '內容更新後 ETag 未正確變更，可選擇相容模式。',
      'ETag did not update correctly. Try Compatibility.',
      'ETag が更新されません。互換モードを試してください。',
    ],
    'readback': [
      '写入后读取的内容不一致，请检查缓存或存储服务。',
      '寫入後讀取的內容不一致，請檢查快取或儲存服務。',
      'Read-back mismatch. Check caching and storage.',
      '書き込み後の内容が一致しません。キャッシュとストレージを確認してください。',
    ],
    'verifyIndex': [
      '云端索引写入后发生变化，请核对数据后重试。',
      '雲端索引寫入後發生變更，請核對資料後重試。',
      'Remote index changed after writing. Check data before retrying.',
      '書き込み後に索引が変わりました。内容を確認してください。',
    ],
    'cleanup': [
      '无法删除测试文件，请检查删除权限。',
      '無法刪除測試檔案，請檢查刪除權限。',
      'Could not remove test file. Check delete permissions.',
      'テストファイルを削除できません。権限を確認してください。',
    ],
    'busy': [
      '同步正在进行，请稍后重试',
      '同步進行中，請稍後再試',
      'Sync in progress. Try again shortly.',
      '同期中です。しばらくしてから再試行してください。',
    ],
    'rebuildTitle': [
      '云端索引丢失，是否重建？',
      '雲端索引遺失，要重建嗎？',
      'Rebuild the missing cloud index?',
      'クラウドの索引を再作成しますか？',
    ],
    'rebuildBody': [
      '将根据本机数据重新上传所需文件并创建 head.json。仅存在于云端的记录不会自动恢复。请先确认本机数据完整，取消将暂停自动同步。',
      '將依本機資料重新上傳所需檔案並建立 head.json。僅存在於雲端的記錄無法自動復原。請先確認本機資料完整，取消將暫停自動同步。',
      'Recreate head.json and upload required files from this device. Cloud-only records cannot be recovered automatically. Check your local copy first. Cancel to pause automatic sync.',
      'この端末のデータを使って必要なファイルを送信し、head.json を再作成します。クラウドのみの記録は復元できません。端末の内容を確認してください。キャンセルすると自動同期を停止します。',
    ],
    'rebuild': ['用本机数据重建', '用本機資料重建', 'Rebuild from this device', '端末から再作成'],
    'missing': [
      '云端索引丢失，已停止上传',
      '雲端索引遺失，已停止上傳',
      'Cloud index missing. Upload paused.',
      'クラウド索引がないため送信を停止しました',
    ],
    'race': [
      '数据已变化，请重试',
      '資料已變更，請重試',
      'Data changed. Retry.',
      'データが変わりました。再試行してください',
    ],
    'serverHtml': [
      '服务器返回了网页，请检查同步地址和登录状态',
      '伺服器回傳了網頁，請檢查同步網址和登入狀態',
      'The server returned a web page. Check the sync URL and sign-in status.',
      'ウェブページが返されました。同期先のURLとログイン状態を確認してください。',
    ],
    'indexInvalid': [
      '云端索引 head.json 格式错误或内容不完整',
      '雲端索引 head.json 格式錯誤或內容不完整',
      'The cloud index (head.json) is invalid or incomplete.',
      'クラウド索引（head.json）の形式が正しくないか、内容が不足しています。',
    ],
    'indexVersion': [
      '当前版本不支持此云端索引格式，请检查应用更新和同步目录',
      '目前版本不支援此雲端索引格式，請檢查應用程式更新和同步目錄',
      'Unsupported cloud index format. Check for updates and verify the sync folder.',
      '未対応の索引形式です。アプリの更新と同期フォルダーを確認してください。',
    ],
    'objectMissing': [
      '找不到云端索引引用的文件，请检查云端文件是否齐全',
      '找不到雲端索引引用的檔案，請檢查雲端檔案是否齊全',
      'A file listed in the cloud index is missing. Check the sync folder.',
      '索引に記載されたファイルが見つかりません。同期フォルダーを確認してください。',
    ],
    'objectMismatch': [
      '云端文件内容与预期不符，请检查云端文件或服务器缓存',
      '雲端檔案內容與預期不符，請檢查雲端檔案或伺服器快取',
      'Cloud file checksum mismatch. Check the file or server cache.',
      'クラウドファイルのチェックサムが一致しません。ファイルやサーバーのキャッシュを確認してください。',
    ],
    'recordInvalid': [
      '同步记录格式或关联关系异常，请备份后核对两端数据',
      '同步記錄格式或關聯關係異常，請備份後核對兩端資料',
      'Invalid record format or references. Back up and compare both copies.',
      'レコードの形式または参照が不正です。バックアップ後に両方のデータを確認してください。',
    ],
    'localConfig': [
      '本机同步配置格式错误，请检查连接设置',
      '本機同步設定格式錯誤，請檢查連線設定',
      'Invalid local sync configuration. Check connection settings.',
      '端末の同期設定が不正です。接続設定を確認してください。',
    ],
    'localBaseline': [
      '本机上次同步记录无法解析，请先备份本机数据',
      '本機上次同步記錄無法解析，請先備份本機資料',
      'Cannot read the last local sync record. Back up your local data first.',
      '前回の同期記録を読み取れません。まず端末のデータをバックアップしてください。',
    ],
    'localData': [
      '本机数据格式或关联关系异常，请备份后检查本机记录',
      '本機資料格式或關聯關係異常，請備份後檢查本機記錄',
      'Invalid local data or references. Back up and check local records.',
      '端末のデータ形式または参照が不正です。バックアップ後に記録を確認してください。',
    ],
    'localFile': [
      '本机图片缺失或无法读取，请检查文件和访问权限',
      '本機圖片遺失或無法讀取，請檢查檔案和存取權限',
      'A local image is missing or unreadable. Check files and permissions.',
      '端末の画像が見つからないか読み取れません。ファイルとアクセス権を確認してください。',
    ],
    'localChanged': [
      '本机文件内容与同步前不一致，请重新同步',
      '本機檔案內容與同步前不一致，請重新同步',
      'Local file contents changed during sync. Try again.',
      '同期中に端末のファイルが変更されました。再試行してください。',
    ],
    'cloudImage': [
      '云端图片格式异常，请检查云端图片',
      '雲端圖片格式異常，請檢查雲端圖片',
      'Invalid cloud image format. Check the cloud image.',
      'クラウドの画像形式が不正です。画像を確認してください。',
    ],
    'localImage': [
      '本机图片格式异常，请检查本机图片',
      '本機圖片格式異常，請檢查本機圖片',
      'Invalid local image format. Check the local image.',
      '端末の画像形式が不正です。画像を確認してください。',
    ],
    'invalid': [
      '数据校验失败，已停止同步',
      '資料驗證失敗，已停止同步',
      'Validation failed. Sync stopped.',
      'データ検証に失敗しました',
    ],
    'schedule': [
      '后台任务注册失败，仍可前台同步',
      '背景工作註冊失敗，仍可前景同步',
      'Background scheduling failed. Foreground sync remains available.',
      'バックグラウンド登録に失敗しました',
    ],
    'limit': [
      '数据超出容量限制',
      '資料超出容量限制',
      'Data exceeds the size limit',
      'データのサイズが上限を超えています',
    ],
  };
  return labels[k == 'changed' ? 'race' : k]?[language] ?? k;
}

Widget cloudTile(Home home) => ListenableBuilder(
  listenable: cloudRunner,
  builder: (context, _) {
    final c = cloudRunner.config;
    return ListTile(
      leading: const Icon(Icons.cloud_outlined),
      title: Text(_c('sync')),
      subtitle: Text(
        cloudRunner.status != ''
            ? _c(cloudRunner.status)
            : c == null
            ? _c('off')
            : [
                c['kind'],
                cloudRunner.last?.toString().substring(0, 16),
              ].whereType<String>().join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => CloudPage(home.db, home.folder)),
        );
        if (context.mounted) {
          home.refreshLanguage();
        }
      },
    );
  },
);

class CloudIntro extends StatelessWidget {
  final Database db;
  final Directory folder;
  final VoidCallback finish;
  const CloudIntro(this.db, this.folder, this.finish, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_c('sync'))),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: Icon(
              Icons.cloud_outlined,
              size: 44,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 20),
          Text('WebDAV · S3', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          Text(_c('intro')),
          const SizedBox(height: 12),
          Text(_c('initialNote')),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: () async {
              await Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => CloudPage(db, folder, onboarding: true),
                ),
              );
              if (context.mounted && cloudRunner.config != null) {
                finish();
              }
            },
            child: Text(_c('setup')),
          ),
          TextButton(onPressed: finish, child: Text(_c('later'))),
        ],
      ),
    ),
  );
}

class CloudPage extends StatefulWidget {
  final Database db;
  final Directory folder;
  final bool onboarding;
  const CloudPage(this.db, this.folder, {super.key, this.onboarding = false});
  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage>
    with CloudSyncSurface<CloudPage> {
  @override
  bool get allowsCloudPull =>
      !widget.onboarding && !working && runner.config != null;

  @override
  void onCloudReload() => setState(() => notice = '');

  final runner = cloudRunner;
  late Future<bool> _httpSetting = _loadHttpSetting();

  Future<void> _openAdvanced() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const _AdvancedSyncPage()),
    );
    if (!mounted) return;
    setState(() {
      _httpSetting = _loadHttpSetting();
      if (notice == 'httpDisabled') notice = '';
    });
  }

  final draft = <String, String>{
    'kind': 'WebDAV',
    'url': '',
    'user': '',
    'secret': '',
    'region': '',
    'bucket': '',
    'directory': '',
    'minutes': '30',
  };
  bool working = false;
  String notice = '';
  String? _statusAtFailure;

  void _showFailure(Object error) {
    notice = _errorCode(error);
    if (notice == 'HTTP 401' && runner.status == 'authPaused') {
      notice = 'authPaused';
    }
    _statusAtFailure = runner.status;
  }
  Future<bool> confirm(String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_c(title)),
          content: Text(_c(detail)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_c(title)),
            ),
          ],
        ),
      ) ==
      true;
  Future<void> editConnection() async {
    final current = runner.config;
    if (current == null) {
      return;
    }
    runner.beginConnectionEdit();
    try {
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) =>
              _ConnectionEditor(widget.db, Map<String, String>.of(current)),
        ),
      );
      if (saved == true && mounted) {
        setState(() => notice = '');
        message(context, _editCloudLabel('saved'));
      }
    } finally {
      runner.endConnectionEdit();
    }
  }

  Future<void> selectMode(String mode) async {
    if (working || runner.busy || runner.checking) {
      return;
    }
    final current = runner.config ?? draft;
    if ((current['writeMode'] ?? 'standard') == mode) {
      return;
    }
    setState(() {
      working = true;
      notice = '';
    });
    try {
      if (runner.config == null) {
        draft['writeMode'] = mode;
      } else {
        if (mode == 'compatible' &&
            !await confirm('compatible', 'compatibleHelp')) {
          return;
        }
        if (!mounted) {
          return;
        }
        await runner.changeMode({...current, 'writeMode': mode});
        notice = 'ok';
      }
    } catch (e) {
      _showFailure(e);
    } finally {
      if (mounted) {
        setState(() => working = false);
        runner.retryWhenVisible();
      }
    }
  }

  Widget modePicker(CloudMap cfg, TextStyle? style, bool busy) {
    final selected = usesCompatibility(cfg) ? 'compatible' : 'standard';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            for (final mode in ['standard', 'compatible'])
              ChoiceChip(
                key: ValueKey('cloud-mode-$mode'),
                label: Text(_c(mode)),
                selected: selected == mode,
                onSelected: busy ? null : (_) => selectMode(mode),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(_c('${selected}Help'), style: style),
        const SizedBox(height: 12),
      ],
    );
  }

  Future<void> act(String action, {String? minutes}) async {
    if (working || runner.busy || runner.checking) {
      return;
    }
    setState(() {
      working = true;
      notice = '';
    });
    final migrating =
        runner.config != null && runner.config?['folder'] != 'hoshie-app-data';
    final setup = runner.config == null || migrating;
    final cfg = Map<String, String>.of(runner.config ?? draft);
    try {
      if (action == 'disconnect') {
        if (!await confirm('disconnect', 'keep')) {
          return;
        }
        await _saveCloudConfig(null);
        try {
          await _clearAuthPause(cfg);
        } catch (_) {
          // A new connection has a distinct pair.
        }
        runner.config = null;
        runner.clearNotices();
        runner.last = null;
        runner.status = '';
        runner.paused = false;
        draft['region'] = '';
        draft['directory'] = '';
        draft['secret'] = '';
        draft['user'] = '';
        draft.remove('writeMode');
        try {
          await _schedule(null);
        } catch (_) {}
        return;
      }
      if (minutes != null) {
        cfg['minutes'] = minutes;
        if (setup) {
          draft['minutes'] = minutes;
          return;
        }
        await _saveCloudConfig(cfg);
        runner.config = cfg;
        try {
          await _schedule(cfg);
        } catch (_) {
          notice = 'schedule';
        }
        return;
      }
      if (cfg['user']!.isEmpty || cfg['secret']!.isEmpty) {
        throw const CloudIssue('address');
      }
      if (cfg['kind'] == 'S3' && (cfg['region'] ?? '').trim().isEmpty) {
        throw const CloudIssue('regionRequired');
      }
      if (setup || action == 'test') {
        final allowHttp = await _httpSetting;
        if (!mounted) return;
        cloudRoot(cfg, allowHttp: allowHttp);
      }
      if (action == 'test') {
        final client = RemoteFiles(cfg);
        try {
          await runner.testConnection(client, cfg);
          notice = 'ok';
        } finally {
          client.close();
        }
        return;
      }
      if (migrating) {
        if (!await confirm('newFolder', 'folderNote') || !mounted) {
          return;
        }
      }
      if (setup) {
        cfg['pair'] = cloudNonce();
        cfg['folder'] = 'hoshie-app-data';
      }

      bool safe() => mounted && ModalRoute.of(context)?.isCurrent == true;
      try {
        await runner.transfer(
          widget.db,
          widget.folder,
          cfg,
          safe,
          setup: setup,
          onboarding: widget.onboarding && runner.config == null,
          confirmMissing: () async {
            if (!mounted) {
              return false;
            }
            return confirmIndexRebuild(context);
          },
        );
      } on CloudChoice catch (choice) {
        if (widget.onboarding && runner.config == null) {
          throw const CloudIssue('localPresent');
        }
        runner.paused = true;
        runner.status = choice.status;
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        final direction = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(_c(choice.initial ? 'sync' : 'conflict')),
            content: Text([
              if (choice.unconfirmed) _c('unconfirmed'),
              _c('choose'),
            ].join('\n\n')),
            actions: [
              for (final d in ['download', 'upload'])
                TextButton(
                  onPressed: () => Navigator.pop(c, d),
                  child: Text(_c(d)),
                ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr('取消')),
              ),
            ],
          ),
        );
        if (direction == null ||
            !mounted ||
            !await confirm(direction, 'confirm') ||
            !mounted) {
          return;
        }
        await runner.transfer(
          widget.db,
          widget.folder,
          cfg,
          safe,
          setup: setup,
          direction: direction,
          approved: choice.token,
        );
      }
      draft['secret'] = '';
      notice = runner.status.isEmpty ? 'done' : runner.status;
    } catch (e) {
      _showFailure(e);
      if (notice == 'missing') {
        runner.paused = true;
        runner.status = 'missing';
      }
    } finally {
      if (mounted) {
        setState(() => working = false);
        runner.retryWhenVisible();
      }
    }
  }

  Widget field(String k, String label) {
    final secret = k == 'secret' || (k == 'user' && draft['kind'] == 'S3');
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey('${draft['kind']}-$k'),
        initialValue: draft[k],
        keyboardType: secret
            ? TextInputType.visiblePassword
            : TextInputType.text,
        obscureText: secret,
        enableSuggestions: !secret,
        autocorrect: false,
        enableIMEPersonalizedLearning: !secret,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => draft[k] = k == 'secret' ? v : v.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runner,
    builder: (context, _) {
      final cfg = runner.config ?? draft;
      final first = runner.config == null;
      final migrating = !first && cfg['folder'] != 'hoshie-app-data';
      final busy = working || runner.busy || runner.checking;
      // A previous automatic error must not hide the latest manual failure.
      final manualError = notice.isNotEmpty &&
          notice != 'done' &&
          notice != 'ok' &&
          _statusAtFailure == runner.status;
      final message = manualError || runner.status.isEmpty
          ? notice
          : runner.status;
      final s3 = cfg['kind'] == 'S3';
      final style = Theme.of(context).textTheme.bodySmall;
      return PopScope(
        canPop: !runner.blockingTransfer,
        child: Scaffold(
          appBar: AppBar(title: Text(_c('sync'))),
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: busy && first,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (busy && !runner.blockingTransfer)
                    const LinearProgressIndicator(),
                  if (runner.connecting) Text(_c(runner.indexPhase)),
                  if (first) ...[
                    Wrap(
                      spacing: 10,
                      children: [
                        for (final name in ['WebDAV', 'S3'])
                          ChoiceChip(
                            label: Text(name),
                            selected: cfg['kind'] == name,
                            onSelected: (_) => setState(() {
                              if (draft['kind'] != name) {
                                draft['user'] = '';
                                draft['secret'] = '';
                                draft['url'] = '';
                                draft['directory'] = '';
                                draft.remove('writeMode');
                              }
                              draft['kind'] = name;
                              notice = '';
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _cloudUrlField(s3, _httpSetting, field),
                    if (s3) ...[
                      field('bucket', 'Bucket'),
                      field('region', 'Region'),
                    ],
                    field('directory', _c('directory')),
                    field('user', s3 ? 'Access Key ID' : _c('user')),
                    field('secret', s3 ? 'Secret Access Key' : _c('password')),
                    modePicker(cfg, style, busy),
                    Text(_c('privacy'), style: style),
                    TextButton(
                      onPressed: () => act('test'),
                      child: Text(_c('test')),
                    ),
                  ] else ...[
                    Text(
                      cfg['kind']!,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(cloudRoot(cfg, allowHttp: true).toString(), style: style),
                    if (!migrating)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: editConnection,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(_editCloudLabel('edit')),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Text(
                      [
                        '${_c('pending')} ${runner.pending}',
                        runner.last?.toString().substring(0, 16),
                      ].whereType<String>().join(' · '),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!first && !migrating) modePicker(cfg, style, busy),
                  if (!migrating)
                    AbsorbPointer(
                      absorbing: busy,
                      child: menu<String>(_c('interval'), cfg['minutes']!, {
                        for (final n in [15, 30, 60, 180, 360, 720, 1440, 0])
                          '$n': n == 0 ? _c('never') : '$n ${_c('minutes')}',
                      }, (v) => act('interval', minutes: v)),
                    ),
                  const SizedBox(height: 10),
                  Text(_c(Platform.isWindows ? 'windowsHint' : 'hint'), style: style),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_rateText('advanced')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy ? null : _openAdvanced,
                  ),
                  const SizedBox(height: 20),
                  if (!busy)
                    for (final code in <String>{
                      if (message.isNotEmpty) message,
                      if (runner.paused && runner.status.isNotEmpty) runner.status,
                    })
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(_c(code)),
                      ),
                  FilledButton(
                    onPressed: busy ? null : () => act('run'),
                    child: Text(
                      _c(
                        first
                            ? 'connect'
                            : migrating
                            ? 'newFolder'
                            : 'now',
                      ),
                    ),
                  ),
                  if (!first)
                    TextButton(
                      onPressed: busy ? null : () => act('disconnect'),
                      child: Text(_c('disconnect')),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class CloudIndexProgress extends StatelessWidget {
  const CloudIndexProgress({
    super.key,
    required this.child,
    required this.phase,
  });
  final Widget child;
  final String phase;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (phase.isNotEmpty) ...[
          const ModalBarrier(dismissible: false, color: Colors.black26),
          SafeArea(
            child: Center(
              child: Card(
                elevation: 2,
                margin: const EdgeInsets.all(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 24,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ValueListenableBuilder<(int, int)>(
                        valueListenable: cloudRunner.indexProgress,
                        builder: (context, counts, child) {
                          final (done, total) = counts;
                          if (total == 0 ||
                              (phase != 'indexCreating' &&
                                  phase != 'indexRebuilding')) {
                            return const CircularProgressIndicator();
                          }
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(value: done / total),
                              const SizedBox(height: 14),
                              Text(
                                '$done / $total · ${done * 100 ~/ total}%',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _c(phase),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
