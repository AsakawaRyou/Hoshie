part of 'main.dart';

class ArtistContactInfo extends StatelessWidget {
  final String url, alias, contact, note;
  const ArtistContactInfo({
    super.key,
    required this.url,
    this.alias = '',
    required this.contact,
    this.note = '',
  });
  @override
  Widget build(BuildContext context) {
    final link = url.trim();
    final details = [
      if (alias.trim().isNotEmpty) (tr('画师别名'), alias.trim()),
      if (contact.trim().isNotEmpty) (tr('联系方式'), contact.trim()),
      if (note.trim().isNotEmpty) (tr('备注'), note.trim()),
    ];
    if (link.isEmpty && details.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: appCorners(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (link.isNotEmpty)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(
                link,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openLink(context, link),
            ),
          for (final (index, (label, value)) in details.indexed) ...[
            if (link.isNotEmpty || index > 0)
              const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(value, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ArtistOverview extends StatefulWidget {
  final Database db;
  final Directory folder;
  final RowData artist;
  const ArtistOverview(this.db, this.folder, this.artist, {super.key});
  @override
  State<ArtistOverview> createState() => _ArtistOverviewState();
}

class _ArtistOverviewState extends State<ArtistOverview>
    with CloudSyncSurface<ArtistOverview> {
  @override
  bool get allowsCloudPull => false;
  @override
  bool get allowsCloudUpload => true;

  late RowData artist = widget.artist;
  List<RowData> rows = [], appointments = [];
  Future<void> event([RowData? item]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => ArtistEventEditor(widget.db, artist, item),
      ),
    );
    if (mounted && saved == true) {
      cloudRunner.requestUpload();
      await load();
    }
  }

  bool loading = true, failed = false, opening = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool refreshArtist = false}) async {
    if (!loading) {
      setState(() {
        loading = true;
        failed = false;
      });
    }
    try {
      if (refreshArtist) {
        final found = await widget.db.query(
          'artists',
          where: 'id=?',
          whereArgs: [artist['id']],
        );
        if (!mounted) {
          return;
        }
        if (found.isEmpty) {
          Navigator.pop(context);
          return;
        }
        artist = found.single;
      }
      final dates = await widget.db.query(
        'artist_events',
        where: 'artistId=?',
        whereArgs: [artist['id']],
        orderBy: 'day,minutes',
      );
      final orders = await readOrders(
        widget.db,
        artist: artist['name'] as String,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        appointments = dates;
        rows = byDate(orders, true, ordered: true);
        loading = false;
        failed = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> editArtist() async {
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => ArtistEditor(widget.db, artist),
      ),
    );
    if (!mounted || saved == null) {
      return;
    }
    cloudRunner.requestUpload();
    if (saved.isEmpty) {
      Navigator.pop(context);
      return;
    }
    await load(refreshArtist: true);
  }

  Future<void> openOrder(RowData order) async {
    if (opening) {
      return;
    }
    opening = true;
    try {
      final people = await alphabetical(await widget.db.query('characters'));
      if (!mounted) {
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Details(widget.db, widget.folder, people, order),
        ),
      );
      if (!mounted) {
        return;
      }
      await load();
      if (Platform.isAndroid || _windows) {
        try {
          await reschedule(widget.db);
        } catch (_) {
          if (mounted) {
            message(context, tr('提醒设置失败'));
          }
        }
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    } finally {
      opening = false;
    }
  }

  Widget summary(BuildContext context) {
    final now = DateTime.now();
    final theme = Theme.of(context);
    final url = artist['url'] as String;
    final alias = artist['alias'] as String? ?? '';
    final contact = artist['contact'] as String? ?? '';
    final note = artist['note'] as String? ?? '';
    final notes = [
      if (rows.any((o) => o['orderedOn'] == '')) tr('未填写下单日期的稿件不计入本年和本月约稿。'),
      if (rows.any((o) => installments(o).any((p) => p['paidOn'] == '')))
        tr('未填写付款日期的金额仅计入累计实付。'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        OrderCounts(
          rows,
          now,
          includeActive: true,
          includeOverdue: true,
          onSelect: (filter) => _showRelatedOrders(
            context,
            filter,
            'artist',
            artist['name'] as String,
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: appCorners(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PaymentSummary(rows, now),
              if (notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    notes.join('\n'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        if ([url, alias, contact, note].any((v) => v.trim().isNotEmpty))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: ArtistContactInfo(
              url: url,
              alias: alias,
              contact: contact,
              note: note,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(tr('画师事件'), style: theme.textTheme.titleMedium),
              ),
              IconButton(
                tooltip: tr('添加事件'),
                onPressed: () => event(),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        for (final e in appointments)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 3,
            ),
            title: Text(
              e['title'] as String,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                e['day'],
                if ((e['minutes'] as int) >= 0) clockText(e['minutes'] as int),
              ].join(' · '),
            ),
            trailing: Icon(
              e['alert'] == ''
                  ? Icons.chevron_right
                  : Icons.notifications_active_outlined,
            ),
            onTap: () => event(e),
          ),
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tr('关联稿件'), style: theme.textTheme.titleMedium),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        artist['name'] as String,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        IconButton(
          tooltip: tr('编辑画师'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: loading || failed ? null : editArtist,
        ),
      ],
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : failed
        ? Center(
            child: TextButton(
              onPressed: () => load(refreshArtist: true),
              child: Text(tr('重试')),
            ),
          )
        : ListView.builder(
            padding: const EdgeInsets.only(bottom: 40),
            itemCount: rows.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return summary(context);
              }
              final row = rows[index - 1];
              final info = [
                row['orderedOn'],
                displayOption('stage', row['stage']),
                displayOption('platform', row['platform']),
                row['oc'],
              ].where((v) => v != null && v != '');
              return ListTile(
                key: ValueKey('artist-order-${row['id']}'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 3,
                ),
                title: Text(
                  row['title'] as String,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  info.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openOrder(row),
              );
            },
          ),
  );
}
