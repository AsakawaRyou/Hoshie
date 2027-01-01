part of 'main.dart';

const imageMB = 1024 * 1024;
bool avatarFormat(String name, List<int> bytes) {
  final extension = name.toLowerCase().split('.').last;
  bool signature(List<int> magic) {
    if (bytes.length < magic.length) {
      return false;
    }
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) {
        return false;
      }
    }
    return true;
  }

  return name.contains('.') &&
      ((extension == 'jpg' || extension == 'jpeg') &&
              signature([255, 216, 255]) ||
          extension == 'png' && signature([137, 80, 78, 71, 13, 10, 26, 10]));
}

Widget _avatarButton(bool busy, Future<void> Function([String?]) pick) =>
    _FileDrop(
      enabled: !busy,
      onDrop: (path) => pick(path),
      child: TextButton(
        onPressed: busy ? null : () => pick(),
        child: Text(tr(_windows ? '选择或拖入头像' : '选择头像')),
      ),
    );

Future<AvatarDraft?> selectAvatar(
  BuildContext context, {
  String? droppedPath,
}) async {
  if (droppedPath != null &&
      !RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(droppedPath)) {
    message(context, tr('仅支持 JPG、JPEG 和 PNG 图片'));
    return null;
  }
  final file = droppedPath == null
      ? await ImagePicker().pickImage(source: ImageSource.gallery)
      : XFile(droppedPath);
  if (file == null || !context.mounted) {
    return null;
  }
  // Check the signature without retaining a second copy of a large original.
  final header = await file.openRead(0, 8).expand((chunk) => chunk).toList();
  if (!context.mounted) {
    return null;
  }
  if (!avatarFormat(file.name, header)) {
    message(context, tr('仅支持 JPG、JPEG 和 PNG 图片'));
    return null;
  }
  return Navigator.push<AvatarDraft>(
    context,
    MaterialPageRoute<AvatarDraft>(builder: (_) => _CropPage(file.path)),
  );
}

Widget _avatarImage(ImageProvider image, double size, Widget fallback) {
  return SizedBox.square(
    dimension: size,
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Chips can constrain the avatar to less than its requested size.
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final pixels = (constraints.maxWidth * dpr).ceil();
        if (pixels <= 0) return const SizedBox.shrink();
        return ClipOval(
          child: Image(
            image: ResizeImage(image, width: pixels),
            fit: BoxFit.cover,
            errorBuilder: (_, e, st) => fallback,
          ),
        );
      },
    ),
  );
}

class LinkedCharacter extends StatelessWidget {
  final Directory folder;
  final RowData person;
  final VoidCallback open;
  const LinkedCharacter(this.folder, this.person, this.open, {super.key});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (bg, fg) = tagColors(
      person['tint'] as int? ?? seed,
      theme.brightness,
    );
    final image = person['avatar'] as String? ?? '';
    return ActionChip(
      backgroundColor: bg,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      avatar: image.isEmpty
          ? null
          : _avatarImage(
              FileImage(File('${folder.path}/$image')),
              26,
              const SizedBox.shrink(),
            ),
      label: Text(
        person['name'] as String,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: open,
    );
  }
}

class AvatarDraft {
  final Uint8List bytes;
  final int id = DateTime.now().microsecondsSinceEpoch;
  AvatarDraft(this.bytes);
  Future<bool> confirmSize(BuildContext context) async {
    if (bytes.lengthInBytes > 10 * imageMB) {
      message(context, tr('图片不能超过 10 MB'));
      return false;
    }
    if (bytes.lengthInBytes <= 3 * imageMB) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('图片较大')),
        content: Text(tr('图片超过 3 MB，今后的备份文件及云备份（如启用）可能较大。继续使用吗？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('继续使用')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> saveTo(String path) async {
    await File(path).writeAsBytes(bytes);
  }
}

Rect avatarSquare(Size source, Offset center, double zoom) {
  final side = source.shortestSide / zoom.clamp(1.0, 6.0);
  return Rect.fromLTWH(
    (center.dx - side / 2).clamp(0.0, source.width - side).toDouble(),
    (center.dy - side / 2).clamp(0.0, source.height - side).toDouble(),
    side,
    side,
  );
}

Future<ui.Image> _decodeAvatar(String path) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final info = await ui.ImageDescriptor.encoded(buffer);
    try {
      final ratio = (3072 / info.width).clamp(0.0, 1.0).toDouble();
      final scale = info.height * ratio > 3072 ? 3072 / info.height : ratio;
      final codec = await info.instantiateCodec(
        targetWidth: (info.width * scale).round().clamp(1, 3072).toInt(),
        targetHeight: (info.height * scale).round().clamp(1, 3072).toInt(),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      info.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

class _CropPage extends StatefulWidget {
  final String path;
  const _CropPage(this.path);
  @override
  State<_CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<_CropPage> {
  ui.Image? image;
  bool saving = false, failed = false;
  double zoom = 1, initialZoom = 1;
  Offset center = Offset.zero, anchor = Offset.zero;
  Size get source => Size(image!.width.toDouble(), image!.height.toDouble());
  Rect get area => avatarSquare(source, center, zoom);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final decoded = await _decodeAvatar(widget.path);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      setState(() {
        image = decoded;
        center = source.center(Offset.zero);
      });
    } catch (_) {
      if (mounted) {
        setState(() => failed = true);
      }
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving || image == null) {
      return;
    }
    setState(() => saving = true);
    try {
      final pixels = area.width.round().clamp(1, 1024).toInt();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        image!,
        area,
        Rect.fromLTWH(0, 0, pixels.toDouble(), pixels.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final AvatarDraft draft;
      try {
        final cropped = await picture.toImage(pixels, pixels);
        try {
          final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
          if (png == null) {
            throw StateError('PNG encoding failed');
          }
          draft = AvatarDraft(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
        } finally {
          cropped.dispose();
        }
      } finally {
        picture.dispose();
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final accepted = await draft.confirmSize(context);
      if (mounted && accepted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, draft);
      }
    } catch (_) {
      if (mounted) message(context, tr('保存失败'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget frame(BuildContext context, BoxConstraints box) {
    final side = box.biggest.shortestSide;
    if (side <= 0) {
      return const SizedBox.shrink();
    }
    Offset imagePoint(Offset local) =>
        area.topLeft + local * (area.width / side);
    void transform(double scale, Offset focus, Offset local) {
      setState(() {
        zoom = scale.clamp(1.0, 6.0);
        final point =
            focus + (Offset(side / 2, side / 2) - local) * (area.width / side);
        center = avatarSquare(source, point, zoom).center;
      });
    }

    return Center(
      child: SizedBox.square(
        dimension: side,
        child: Listener(
          key: const ValueKey('crop-canvas'),
          onPointerSignal: !_windows
              ? null
              : (event) {
                  if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) {
                    return;
                  }
                  final local = event.localPosition;
                  transform(
                    zoom * exp(-event.scrollDelta.dy / 600),
                    imagePoint(local),
                    local,
                  );
                  initialZoom = zoom;
                },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (d) {
              initialZoom = zoom;
              anchor = imagePoint(d.localFocalPoint);
            },
            onScaleUpdate: (d) =>
                transform(initialZoom * d.scale, anchor, d.localFocalPoint),
            child: CustomPaint(painter: _CropPainter(image!, area)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('裁剪头像')),
      actions: [
        TextButton(
          onPressed: image == null || saving ? null : save,
          child: Text(tr('保存')),
        ),
      ],
    ),
    body: SafeArea(
      child: failed
          ? Center(child: Text(tr('读取图片失败')))
          : image == null
          ? const Center(child: CircularProgressIndicator())
          : AbsorbPointer(
              absorbing: saving,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Expanded(child: LayoutBuilder(builder: frame)),
                    const SizedBox(height: 12),
                    Text(
                      tr(_windows ? '拖动调整位置，滚轮缩放' : '拖动调整位置，双指缩放'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Row(
                      children: [
                        const Icon(Icons.zoom_out),
                        Expanded(
                          child: Slider(
                            min: 1,
                            max: 6,
                            value: zoom,
                            onChanged: (v) => setState(() {
                              zoom = v;
                              center = area.center;
                            }),
                          ),
                        ),
                        const Icon(Icons.zoom_in),
                        IconButton(
                          tooltip: tr('重置'),
                          icon: const Icon(Icons.refresh),
                          onPressed: () => setState(() {
                            zoom = 1;
                            center = source.center(Offset.zero);
                          }),
                        ),
                      ],
                    ),
                    if (saving) const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
    ),
  );
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final Rect area;
  const _CropPainter(this.image, this.area);
  @override
  void paint(Canvas canvas, Size size) {
    final target = Offset.zero & size;
    canvas.drawImageRect(
      image,
      area,
      target,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white54;
    for (final i in [1, 2]) {
      final p = size.width * i / 3;
      canvas.drawLine(Offset(p, 0), Offset(p, size.height), pen);
      canvas.drawLine(Offset(0, p), Offset(size.width, p), pen);
    }
    canvas.drawRect(
      target.deflate(1),
      pen
        ..color = Colors.white
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      image != old.image || area != old.area;
}
