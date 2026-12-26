part of 'main.dart';

const cloudIndexFormat = 'Hoshie2';
bool acceptsIndexFormat(Object? value) =>
    value == cloudIndexFormat || value == 'Hoshie' || value == 'HoshiePre1';

Future<bool> confirmIndexRebuild(BuildContext context) async {
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
    return false;
  }
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(_c('rebuildTitle')),
          content: Text(_c('rebuildBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(_c('rebuild')),
            ),
          ],
        ),
      ) ??
      false;
}

// Only a missing index in an already linked directory calls this function.
// A failed GET, invalid JSON or an unknown format must never trigger a write.
Future<void> authorizeIndexRebuild(
  CloudStorage remote, {
  required bool background,
  required bool Function() canApply,
  Future<bool> Function()? confirm,
}) async {
  if (background || confirm == null || !canApply() || !await confirm()) {
    throw const CloudIssue('missing');
  }
  if (!canApply()) {
    throw const CloudIssue('changed');
  }
  if (remote is RemoteFiles && !remote.s3) {
    await retryIndexRequest(remote.ensureRebuildFolder);
  }
  if (!canApply() || await retryIndexRequest(() => remote.read(_indexName)) != null || !canApply()) {
    throw const CloudIssue('changed');
  }
}

class CloudPull extends StatelessWidget {
  final bool enabled;
  final Future<void> Function() onRefresh;
  final Widget child;
  const CloudPull({
    super.key,
    required this.enabled,
    required this.onRefresh,
    required this.child,
  });
  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return child;
    }
    final behavior = ScrollConfiguration.of(context);
    return RefreshIndicator(
      onRefresh: onRefresh,
      notificationPredicate: (event) =>
          event.depth == 0 && event.metrics.axis == Axis.vertical,
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          physics: AlwaysScrollableScrollPhysics(
            parent: behavior.getScrollPhysics(context),
          ),
        ),
        child: child,
      ),
    );
  }
}

// Only explicitly registered, currently visible routes may accept a pull.
mixin CloudSyncSurface<T extends StatefulWidget> on State<T> {
  bool get allowsCloudPull => true;
  bool get allowsCloudUpload => allowsCloudPull;
  void onCloudReload() {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      cloudRunner.surfaces[this] = route;
      if (route.isCurrent) {
        cloudRunner.retryWhenVisible();
      }
    }
  }

  @override
  void dispose() {
    cloudRunner.surfaces.remove(this);
    super.dispose();
  }
}
