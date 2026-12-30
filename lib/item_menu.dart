part of 'main.dart';

enum _ItemKind { order, character, artist }

enum _ItemAction { related, edit, delete }

Future<bool> _confirmRemoval(
  BuildContext context,
  _ItemKind kind,
  RowData item,
) => switch (kind) {
  _ItemKind.order => confirm(
    context,
    tr('删除这份约稿？'),
    tr(item['photo'] == '' ? '将删除约稿和付款记录。' : '约稿记录和应用内的图片副本将一并删除。'),
  ),
  _ItemKind.character => confirm(
    context,
    tr('删除角色“{}”？', item['name']),
    tr('头像和角色档案将被删除。已有约稿会解除角色关联，稿件、图片和金额都会保留。'),
  ),
  _ItemKind.artist => confirm(
    context,
    tr('删除“{}”？', item['name']),
    tr('删除档案及画师事件，原约稿保留画师名。'),
  ),
};

Future<void> _deleteOrder(Database db, Directory folder, RowData item) async {
  final count = await db.delete(
    'orders',
    where: 'id=?',
    whereArgs: [item['id']],
  );
  cloudRunner.requestUpload();
  final photo = item['photo'];
  if (count > 0 && photo is String && photo.isNotEmpty) {
    await discard(folder, photo);
  }
}

Widget _rowMenu(
  BuildContext context, {
  Key? key,
  VoidCallback? related,
  required VoidCallback edit,
  required VoidCallback remove,
  required Widget child,
}) {
  Future<void> show(Offset global) async {
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final point = overlay.globalToLocal(global);
    final red = appearanceColors(
      Theme.of(context).brightness,
      seed,
      false,
    ).error;
    PopupMenuItem<_ItemAction> entry(
      _ItemAction value,
      IconData icon,
      String label, [
      Color? color,
    ]) => PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 12),
          Text(tr(label), style: TextStyle(color: color)),
        ],
      ),
    );
    final action = await showMenu<_ItemAction>(
      context: context,
      position: RelativeRect.fromSize(point & Size.zero, overlay.size),
      shape: RoundedRectangleBorder(borderRadius: appCorners(16)),
      items: [
        if (related != null)
          entry(_ItemAction.related, Icons.link, '查看关联'),
        entry(_ItemAction.edit, Icons.edit_outlined, '编辑'),
        entry(_ItemAction.delete, Icons.delete_outline, '删除', red),
      ],
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case _ItemAction.related:
        related?.call();
      case _ItemAction.edit:
        edit();
      case _ItemAction.delete:
        remove();
    }
  }

  return GestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onSecondaryTapUp: _windows ? (d) => show(d.globalPosition) : null,
    onLongPressStart: _windows ? null : (d) => show(d.globalPosition),
    child: child,
  );
}

Widget _itemMenu(
  BuildContext context,
  Database db,
  Directory folder,
  _ItemKind kind,
  RowData item, {
  required VoidCallback edit,
  required Future<void> Function() refresh,
  required Widget child,
}) {
  Future<void> remove() async {
    if (!await _confirmRemoval(context, kind, item) || !context.mounted) return;
    try {
      if (kind == _ItemKind.order) {
        await _deleteOrder(db, folder, item);
      } else {
        final character = kind == _ItemKind.character;
        final count = await db.delete(
          character ? 'characters' : 'artists',
          where: 'id=?',
          whereArgs: [item['id']],
        );
        cloudRunner.requestUpload();
        final avatar = item['avatar'];
        if (character && count > 0 && avatar is String && avatar.isNotEmpty) {
          await discard(folder, avatar);
        }
      }
      if (context.mounted) await refresh();
    } catch (_) {
      if (context.mounted) message(context, tr('保存失败'));
    }
  }

  return _rowMenu(context, edit: edit, remove: remove, child: child);
}
