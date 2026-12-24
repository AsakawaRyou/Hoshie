part of 'main.dart';

class HomePendingTile extends StatelessWidget {
  final String title, artist, currency;
  final int cents;
  final VoidCallback onTap;
  const HomePendingTile({
    super.key,
    required this.title,
    required this.artist,
    required this.currency,
    required this.cents,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
    final value = amount(currency, cents);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        final width = (TextPainter(
          text: TextSpan(text: value, style: style),
          textDirection: Directionality.of(context),
          textScaler: scale,
        )..layout());
        final inline = box.maxWidth - 56 - width.width >= scale.scale(88);
        width.dispose();
        final number = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            value,
            style: style,
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.right,
          ),
        );
        return ListTile(
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (artist.isNotEmpty) Text(artist),
              if (!inline)
                Align(alignment: AlignmentDirectional.centerEnd, child: number),
            ],
          ),
          trailing: inline ? number : null,
          onTap: onTap,
        );
      },
    );
  }
}
