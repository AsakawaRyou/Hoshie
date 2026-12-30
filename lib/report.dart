part of 'main.dart';

const reportNames = <String, String>{
  'orders': '约稿明细',
  'transactions': '收支流水',
  'characters': '角色',
  'artists': '画师',
  'orderCharacters': '约稿与角色',
  'orderTags': '约稿与标签',
  'events': '画师事件',
  'history': '进度历史',
  'links': '稿件链接',
};

Future<Snapshot> reportSnapshot(Database db) => db.transaction((t) async {
  final result = <String, List<RowData>>{};
  for (final table in [
    'orders',
    'payments',
    'refunds',
    'characters',
    'artists',
    'order_characters',
    'order_tags',
    'options',
    'artist_events',
    'milestones',
    'resources',
  ]) {
    result[table] = await t.query(
      table,
      columns: table == 'characters' ? ['id', 'name'] : null,
      orderBy: table == 'order_characters'
          ? 'orderId,characterId'
          : table == 'order_tags'
          ? 'orderId,tagId'
          : 'id',
    );
  }
  return result;
});

// A field allowlist keeps images, local paths, notification preferences and
// private profile data out of statistical files. Currency amounts travel to
// the Android writer as integer hundredths and are formatted once on output.
List<RowData> reportSheets(
  Snapshot data, {
  String? only,
  bool jsonKeys = false,
}) {
  final sheets = <RowData>[];
  List<RowData> rows(String key) => data[key] ?? const <RowData>[];
  final orders = rows('orders');
  final byId = {for (final o in orders) o['id']: o};
  final people = {for (final c in rows('characters')) c['id']: c['name']};
  final artists = {for (final a in rows('artists')) a['id']: a['name']};
  final tags = {
    for (final t in rows('options'))
      if (t['category'] == 'tag') t['id']: t['name'],
  };
  final categories = {
    for (final s in rows('options'))
      if (s['category'] == 'stage') s['name']: s['kind'],
  };
  final peopleByOrder = <Object?, List<String>>{},
      tagsByOrder = <Object?, List<String>>{};
  for (final r in rows('order_characters')) {
    (peopleByOrder[r['orderId']] ??= []).add(
      people[r['characterId']]?.toString() ?? '',
    );
  }
  for (final r in rows('order_tags')) {
    (tagsByOrder[r['orderId']] ??= []).add(tags[r['tagId']]?.toString() ?? '');
  }
  final refunds = <Object?, List<RowData>>{};
  for (final r in rows('refunds')) {
    (refunds[r['orderId']] ??= []).add(r);
  }
  void add(
    String key,
    Map<String, String> fields,
    List<List<Object?>> values, [
    List<String> money = const [],
  ]) {
    if (only != null && only != key) {
      return;
    }
    sheets.add({
      'key': key,
      'title': reportLabel(reportNames[key]!),
      'keys': fields.keys.toList(),
      'labels': fields.values.map(reportLabel).toList(),
      'money': money,
      'rows': values,
    });
  }

  const order = {'orderId': '约稿编号', 'title': '稿件名称'};
  List<Object?> ref(RowData r) => [r['orderId'], byId[r['orderId']]?['title']];
  List<Object?> overview(RowData row) {
    final id = row['id'];
    final returned = refunds[id] ?? const <RowData>[];
    final o = <String, Object?>{...row, 'refunds': returned};
    final paid = o['paid'] as int;
    final refund = sumField(returned, 'paid');
    final category = categories[o['stage']] as String? ?? '进行中';
    final state = payState(o);
    final due = category == '已取消' || state == '已退款'
        ? 0
        : (o['price'] as int) - paid;
    return [
      id,
      o['title'],
      o['artist'],
      o['platform'],
      (peopleByOrder[id] ?? []).join(' · '),
      (tagsByOrder[id] ?? []).join(' · '),
      jsonKeys ? category : tr(category),
      o['stage'],
      jsonKeys ? state : tr(state),
      o['orderedOn'],
      o['scheduled'],
      o['due'],
      o['completedOn'],
      o['currency'],
      o['price'],
      paid,
      refund,
      paid - refund,
      due,
      o['base'],
      grossBase(o),
      sumField(returned, 'actual'),
      o['actual'],
      jsonKeys ? o['license'] : tr(o['license'] as String? ?? ''),
      o['terms'],
      o['note'],
    ];
  }

  add(
    'orders',
    {
      ...order,
      'artist': '画师',
      'platform': '约稿平台',
      'characters': '关联角色',
      'tags': '标签',
      'category': '阶段分类',
      'stage': '绘制进度',
      'paymentStatus': '付款状态',
      'orderedOn': '下单日期',
      'scheduled': '排单日期',
      'due': '交稿期限',
      'completedOn': '完成日期',
      'currency': '约稿币种',
      'total': '总金额',
      'paid': '已支付',
      'refunded': '退款金额',
      'net': '净实付',
      'outstanding': '待付',
      'base': '主要币种',
      'paidBase': '折合已付',
      'refundedBase': '折合退款',
      'netBase': '折合净实付',
      'license': '授权',
      'terms': '授权备注',
      'note': '备注',
    },
    [for (final row in orders) overview(row)],
    [
      'total',
      'paid',
      'refunded',
      'net',
      'outstanding',
      'paidBase',
      'refundedBase',
      'netBase',
    ],
  );
  if (only == null || only == 'transactions') {
    final transactions = <List<Object?>>[];
    for (final key in ['payments', 'refunds']) {
      final sign = key == 'payments' ? 1 : -1;
      for (final r in rows(key)) {
        final o = byId[r['orderId']]!;
        transactions.add([
          ...ref(r),
          o['artist'],
          r['paidOn'],
          jsonKeys
              ? (sign == 1 ? 'payment' : 'refund')
              : tr(sign == 1 ? '付款' : '退款'),
          o['currency'],
          sign * (r['paid'] as int),
          o['base'],
          sign * (r['actual'] as int),
          r['exchangeRate'],
          r['rateUpdatedAt'],
          r['rateSource'],
        ]);
      }
    }
    transactions.sort((a, b) => a[3].toString().compareTo(b[3].toString()));
    add(
      'transactions',
      {
        ...order,
        'artist': '画师',
        'date': '交易日期',
        'type': '交易类型',
        'currency': '约稿币种',
        'amount': '原币金额',
        'base': '主要币种',
        'amountBase': '折合金额',
        'rate': '参考汇率',
        'rateDate': '汇率日期',
        'rateSource': '汇率来源',
      },
      transactions,
      ['amount', 'amountBase'],
    );
  }
  add(
    'characters',
    {'characterId': '角色编号', 'name': '角色'},
    [
      for (final c in rows('characters')) [c['id'], c['name']],
    ],
  );
  add(
    'artists',
    {
      'artistId': '画师编号',
      'name': '画师',
      'url': '主页链接',
      'contact': '联系方式',
      'alias': '画师别名',
      'note': '备注',
    },
    [
      for (final a in rows('artists'))
        [a['id'], a['name'], a['url'], a['contact'], a['alias'] ?? '', a['note'] ?? ''],
    ],
  );
  add(
    'orderCharacters',
    {...order, 'characterId': '角色编号', 'character': '角色'},
    [
      for (final r in rows('order_characters'))
        [...ref(r), r['characterId'], people[r['characterId']]],
    ],
  );
  add(
    'orderTags',
    {...order, 'tagId': '标签编号', 'tag': '标签'},
    [
      for (final r in rows('order_tags'))
        [...ref(r), r['tagId'], tags[r['tagId']]],
    ],
  );
  add(
    'events',
    {
      'artistId': '画师编号',
      'artist': '画师',
      'title': '事件名称',
      'date': '事件日期',
      'time': '事件时间',
      'note': '备注',
    },
    [
      for (final e in rows('artist_events'))
        [
          e['artistId'],
          artists[e['artistId']],
          e['title'],
          e['day'],
          (e['minutes'] as int) < 0 ? '' : clockText(e['minutes'] as int),
          e['note'],
        ],
    ],
  );
  add(
    'history',
    {...order, 'date': '进度日期', 'stage': '绘制进度', 'note': '备注'},
    [
      for (final h in rows('milestones'))
        [...ref(h), h['day'], h['stage'], h['note']],
    ],
  );
  add(
    'links',
    {...order, 'name': '名称', 'url': '链接地址'},
    [
      for (final r in rows('resources')) [...ref(r), r['name'], r['url']],
    ],
  );
  return sheets;
}

class ReportPage extends StatefulWidget {
  final Database db;
  const ReportPage(this.db, {super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  String format = 'xlsx', sheet = 'orders';
  bool busy = false;
  Future<void> save() async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      final snapshot = await reportSnapshot(widget.db);
      if (!mounted) {
        return;
      }
      final tables = reportSheets(
        snapshot,
        jsonKeys: format == 'json',
        only: format == 'csv' ? sheet : null,
      );
      final name =
          'Hoshie-${format == 'csv' ? sheet : 'statistics'}-${dateKey(DateTime.now())}.$format';
      final result = Platform.isWindows
          ? await saveStatistics(name, format, tables)
          : await documents.invokeMethod<bool>('statisticsExport', {
              'format': format,
              'tables': tables,
              'name': name,
            });
      if (mounted && result == true) {
        message(context, reportLabel('统计文件已保存'));
      }
    } catch (_) {
      if (mounted) {
        message(context, reportLabel('导出失败，请检查存储空间或改用其他格式。'));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(reportLabel('导出统计数据'))),
        body: AbsorbPointer(
          absorbing: busy,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(reportLabel('文件格式'), style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in (const {
                    'xlsx': 'Excel (.xlsx)',
                    'csv': 'CSV',
                    'json': 'JSON',
                  }).entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: format == e.key,
                      onSelected: (_) => setState(() => format = e.key),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (format == 'csv')
                menu<String>(reportLabel('导出内容'), sheet, {
                  for (final e in reportNames.entries)
                    e.key: reportLabel(e.value),
                }, (v) => setState(() => sheet = v))
              else
                Text(reportLabel('包含全部数据表'), style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (format != 'csv')
                Text(
                  reportNames.values.map(reportLabel).join(' · '),
                  style: muted,
                ),
              const Divider(height: 36),
              Text(reportLabel('仅供统计，不含图片。恢复数据请使用 ZIP 备份。')),
              const SizedBox(height: 12),
              Text(reportLabel('流水中退款为负数。请按币种分别汇总。'), style: muted),
              const SizedBox(height: 12),
              Text(reportLabel('文件可能包含联系方式和付款记录，请妥善保存。'), style: muted),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: busy ? null : save,
              child: Text(reportLabel(busy ? '正在导出…' : '选择保存位置')),
            ),
          ),
        ),
      ),
    );
  }
}

const _reportLabels = <String, List<String>>{
  "导出统计数据": ["导出统计数据", "匯出統計資料", "Export data for analysis", "集計データを書き出す"],
  "约稿明细": ["约稿明细", "委託明細", "Commissions", "依頼一覧"],
  "收支流水": ["收支流水", "收支明細", "Transactions", "支払・返金明細"],
  "约稿与角色": ["约稿与角色", "委託與角色", "Commission characters", "依頼とキャラクター"],
  "约稿与标签": ["约稿与标签", "委託與標籤", "Commission tags", "依頼とタグ"],
  "稿件链接": ["稿件链接", "稿件連結", "Commission links", "依頼のリンク"],
  "约稿编号": ["约稿编号", "委託編號", "Commission ID", "依頼 ID"],
  "角色编号": ["角色编号", "角色編號", "Character ID", "キャラクター ID"],
  "画师编号": ["画师编号", "繪師編號", "Artist ID", "絵師 ID"],
  "标签编号": ["标签编号", "標籤編號", "Tag ID", "タグ ID"],
  "主页链接": ["主页链接", "主頁連結", "Homepage", "ホームページ"],
  "链接地址": ["链接地址", "連結網址", "URL", "URL"],
  "折合已付": ["折合已付", "換算已付", "Paid (base)", "支払額（基準通貨）"],
  "折合净实付": ["折合净实付", "換算淨實付", "Net paid (base)", "純支払額（基準通貨）"],
  "交易日期": ["交易日期", "交易日期", "Transaction date", "取引日"],
  "交易类型": ["交易类型", "交易類型", "Transaction type", "取引区分"],
  "原币金额": ["原币金额", "原幣金額", "Original amount", "元の通貨の金額"],
  "折合金额": ["折合金额", "換算金額", "Converted amount", "換算額"],
  "汇率日期": ["汇率日期", "匯率日期", "Rate date", "レートの日付"],
  "参考汇率": ["参考汇率", "參考匯率", "Reference rate", "参考レート"],
  "文件格式": ["文件格式", "檔案格式", "File format", "ファイル形式"],
  "导出内容": ["导出内容", "匯出內容", "Table", "出力する表"],
  "包含全部数据表": ["包含全部数据表", "包含所有資料表", "All tables included", "すべての表を含む"],
  "正在导出…": ["正在导出…", "正在匯出…", "Exporting…", "書き出し中…"],
  "选择保存位置": ["选择保存位置", "選擇儲存位置", "Choose where to save", "保存先を選ぶ"],
  "统计文件已保存": ["统计文件已保存", "統計檔案已儲存", "Data exported", "保存しました"],
  "导出失败，请检查存储空间或改用其他格式。": [
    "导出失败，请检查存储空间或改用其他格式。",
    "匯出失敗，請檢查儲存空間或改用其他格式。",
    "Export failed. Check storage or try another format.",
    "書き出せません。空き容量を確認するか別の形式をお試しください。",
  ],
  "仅供统计，不含图片。恢复数据请使用 ZIP 备份。": [
    "仅供统计，不含图片。恢复数据请使用 ZIP 备份。",
    "僅供統計，不含圖片。還原資料請使用 ZIP 備份。",
    "For analysis only. No images. Restore from a ZIP backup.",
    "集計専用で画像は含みません。復元には ZIP バックアップを使用してください。",
  ],
  "流水中退款为负数。请按币种分别汇总。": [
    "流水中退款为负数。请按币种分别汇总。",
    "明細中退款為負數。請依幣別分別加總。",
    "Refunds are negative in Transactions. Sum each currency separately.",
    "明細では返金が負の値です。通貨ごとに集計してください。",
  ],
  "文件可能包含联系方式和付款记录，请妥善保存。": [
    "文件可能包含联系方式和付款记录，请妥善保存。",
    "檔案可能包含聯絡方式和付款紀錄，請妥善儲存。",
    "Files may include contact details and payments. Store them privately.",
    "連絡先や支払履歴が含まれる場合があります。保管にご注意ください。",
  ],
};
String reportLabel(String key) => _reportLabels[key]?[language] ?? tr(key);

Widget reportEntry(BuildContext context, Database db, bool busy) => ListTile(
  enabled: !busy,
  leading: const Icon(Icons.table_chart_outlined),
  title: Text(reportLabel('导出统计数据')),
  subtitle: const Text('CSV · Excel · JSON'),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(builder: (_) => ReportPage(db)),
  ),
);
