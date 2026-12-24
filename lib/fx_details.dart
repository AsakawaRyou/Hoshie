part of 'main.dart';

Widget _pendingValue(
  String base,
  int total,
  TextStyle? style,
  Map<String, int> original,
  Map<String, int> converted,
  bool hasDetails,
) {
  final label = amount(base, total);
  final value = FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(label, maxLines: 1, style: style),
  );
  if (!hasDetails) {
    return value;
  }
  final title = (const [
    '待付明细',
    '待付明細',
    'Pending breakdown',
    '未払いの内訳',
  ])[language];
  return Builder(
    builder: (anchor) => Semantics(
      button: true,
      hint: title,
      child: InkWell(
        key: const ValueKey('pending-fx-details'),
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          final overlay =
              Navigator.of(anchor).overlay!.context.findRenderObject()
                  as RenderBox;
          final box = anchor.findRenderObject() as RenderBox;
          final pos = box.localToGlobal(
            Offset(0, box.size.height + 6),
            ancestor: overlay,
          );
          final theme = Theme.of(anchor);
          final colors = theme.colorScheme;
          final excluded = orderedCodes(
            original.keys.where((k) => k != base && !converted.containsKey(k)),
          );
          Widget entry(String left, String right) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(left, style: theme.textTheme.bodyMedium),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      right,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
          showMenu<int>(
            context: anchor,
            semanticLabel: title,
            position: RelativeRect.fromRect(
              pos & Size(box.size.width, 0),
              Offset.zero & overlay.size,
            ),
            constraints: const BoxConstraints(maxWidth: 320),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            items: [
              PopupMenuItem<int>(
                enabled: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: 280,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      Text(title, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      if (original.containsKey(base))
                        entry(
                          (const [
                            '主币种',
                            '主要幣別',
                            'Main currency',
                            'メイン通貨',
                          ])[language],
                          amount(base, original[base]!),
                        ),
                      for (final code in orderedCodes(converted.keys))
                        entry(
                          amount(code, original[code]!),
                          amount(base, converted[code]!),
                        ),
                      const Divider(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (excluded.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          (const [
                            '未计入合计',
                            '未計入合計',
                            'Not included',
                            '合計対象外',
                          ])[language],
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        for (final code in excluded)
                          Text(
                            amount(code, original[code]!),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        child: value,
      ),
    ),
  );
}
