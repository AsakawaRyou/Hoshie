part of 'main.dart';

// Compare immutable snapshots so undoing an edit also clears the warning.
class _DraftGuard extends StatefulWidget {
  final String snapshot;
  final bool busy;
  final Widget child;
  _DraftGuard({required Object values, required this.busy, required this.child})
    : snapshot = jsonEncode(values);
  @override
  State<_DraftGuard> createState() => _DraftGuardState();
}

class _DraftGuardState extends State<_DraftGuard> {
  late final String original = widget.snapshot;
  bool asking = false;
  bool incompleteColor = false;
  void colorInput(bool invalid) {
    if (invalid != incompleteColor) {
      setState(() => incompleteColor = invalid);
    }
  }

  bool get changed => incompleteColor || widget.snapshot != original;
  Future<void> onBack(bool popped, Object? result) async {
    if (popped ||
        asking ||
        widget.busy ||
        !changed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    asking = true;
    try {
      FocusScope.of(context).unfocus();
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('不保存就离开？')),
          content: Text(tr('离开后，本次修改将丢失。')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('继续编辑')),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: appearanceColors(
                  Theme.of(ctx).brightness,
                  seed,
                  false,
                ).error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('不保存离开')),
            ),
          ],
        ),
      );
      if (leave == true &&
          mounted &&
          !widget.busy &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !changed && !widget.busy,
    onPopInvokedWithResult: onBack,
    child: widget.child,
  );
}
