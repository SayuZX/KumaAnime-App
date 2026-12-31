import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Held only while editing. A discarded draft never creates a storage object.
class ProfileImage {
  ProfileImage(this.bytes, this.banner);

  final Uint8List bytes;
  final bool banner;
  late final _jpeg = bytes.first == 0xff;
  late final _type = _jpeg ? 'image/jpeg' : 'image/png';
  late final preview = 'data:$_type;base64,${base64Encode(bytes)}';
  ({String owner, Reference ref})? _stored;
  UploadTask? _task;

  static Future<ProfileImage?> pick(
    BuildContext context, {
    required bool banner,
  }) async {
    final file = await pickFile(context);
    if (file == null || !context.mounted) return null;
    return Navigator.of(context).push<ProfileImage>(
      MaterialPageRoute(
        builder: (_) => ProfileCropPage(file: file, banner: banner),
      ),
    );
  }

  static Future<XFile?> pickFile(
    BuildContext context, {
    bool Function()? canEdit,
  }) async {
    if (!await NChatPermissionSheet.choosePhotos(context) ||
        !context.mounted ||
        canEdit?.call() == false) {
      return null;
    }
    return ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
  }

  Future<void> cancelUpload() async {
    try {
      await _task?.cancel();
    } on FirebaseException catch (error) {
      if (error.code != 'canceled')
        Logs.app.log('[PROFILE] upload cancellation failed: ${error.code}');
    }
  }

  Future<String> upload(String uid, ValueChanged<double> progress) async {
    final ref = await uploadObject(uid, progress);
    final url = await ref.getDownloadURL();
    if (url.length > 2048 || !url.startsWith('https://')) {
      throw const FormatException('invalid_image_url');
    }
    return url;
  }

  /// Resolving the download URL can fail after Storage has accepted the bytes.
  /// Retrying that step must neither upload a second copy nor cross accounts.
  Future<Reference> uploadObject(
    String uid,
    ValueChanged<double> progress,
  ) async {
    final prefix = 'avatars/${uid}_${banner ? 'banner' : 'avatar'}_';
    if (_stored case final stored?) {
      if (stored.owner != uid) throw const FormatException('account_changed');
      return stored.ref;
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final ref = FirebaseStorage.instance.ref(
      '$prefix$stamp.${_jpeg ? 'jpg' : 'png'}',
    );
    final task = _task = ref.putData(
      bytes,
      SettableMetadata(contentType: _type),
    );
    final subscription = task.snapshotEvents.listen(
      (event) {
        if (event.totalBytes > 0) {
          progress(event.bytesTransferred / event.totalBytes);
        }
      },
      onError: (Object _) {
        // The same error is delivered by awaiting the UploadTask below.
      },
    );
    try {
      await task;
      _stored = (owner: uid, ref: ref);
      return ref;
    } finally {
      _task = null;
      await subscription.cancel();
    }
  }

  /// Only delete objects created by this editor, after the profile write was
  /// acknowledged. Legacy provider pictures and shared URLs are not ours.
  static Future<void> removeOwned(
    String uid,
    String url, {
    required bool banner,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'firebasestorage.googleapis.com')
      return;
    if (uri.pathSegments case ['v0', 'b', final bucket, 'o', final path]) {
      final prefix = 'avatars/${uid}_${banner ? 'banner' : 'avatar'}_';
      if (!path.startsWith(prefix) ||
          !RegExp(r'^[0-9]+[.](jpg|png)$')
              .hasMatch(path.substring(prefix.length)))
        return;
      final storage = FirebaseStorage.instance;
      if (storage.bucket != bucket) return;
      try {
        await storage.ref(path).delete();
      } on FirebaseException catch (error) {
        if (error.code != 'object-not-found') rethrow;
      }
    }
  }
}

class ProfileCropPage extends StatefulWidget {
  const ProfileCropPage({
    super.key,
    required this.file,
    required this.banner,
    this.aspect,
  }) : assert(aspect == null || aspect > 0);

  final XFile file;
  final bool banner;
  final double? aspect;

  @override
  State<ProfileCropPage> createState() => _ProfileCropPageState();
}

class _ProfileCropPageState extends State<ProfileCropPage> {
  ui.Image? _image;
  bool _processing = false;
  double _zoom = 1;
  double _initialZoom = 1;
  Offset _center = Offset.zero;
  Offset _anchor = Offset.zero;
  double get _aspect => widget.aspect ?? (widget.banner ? 3.0 : 1.0);
  // Space images can be opened again as crop sources after upload.
  int get _minHeight =>
      widget.aspect == null ? 32 : ImageCompressor.minSourceSide;
  double get _baseWidth =>
      math.min(_image!.width.toDouble(), _image!.height * _aspect);
  double get _maxZoom => (_baseWidth / (_aspect * _minHeight)).clamp(1.0, 5.0);
  Rect get _crop => Rect.fromCenter(
    center: _center,
    width: _baseWidth / _zoom,
    height: _baseWidth / _zoom / _aspect,
  );

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      if (await widget.file.length() >= ImageCompressor.maxSourceBytes) {
        throw const FormatException('too_large');
      }
      final image = await ImageCompressor.decodeProfileImage(
        await widget.file.readAsBytes(),
      );
      if (!mounted) {
        image.dispose();
        return;
      }
      _image = image;
      if (_baseWidth / _aspect < _minHeight) {
        throw const FormatException('too_small');
      }
      _reset();
    } on Exception {
      if (!mounted) return;
      AppNotification.error(AppLocalizations.of(context).epImageInvalid);
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _zoom = 1;
    _center = Offset(_image!.width / 2, _image!.height / 2);
  });

  void _position(double zoom, Offset center) {
    final halfWidth = _baseWidth / zoom / 2;
    final halfHeight = halfWidth / _aspect;
    setState(() {
      _zoom = zoom;
      _center = Offset(
        center.dx.clamp(
          halfWidth,
          math.max(halfWidth, _image!.width - halfWidth),
        ),
        center.dy.clamp(
          halfHeight,
          math.max(halfHeight, _image!.height - halfHeight),
        ),
      );
    });
  }

  Future<void> _finish() async {
    final loc = AppLocalizations.of(context);
    setState(() => _processing = true);
    try {
      final data = await ImageCompressor.cropProfileImage(
        _image!,
        _crop,
        banner: widget.banner,
        aspect: widget.aspect,
      );
      if (mounted) Navigator.pop(context, ProfileImage(data, widget.banner));
    } on Exception {
      if (!mounted) return;
      setState(() => _processing = false);
      AppNotification.error(loc.epImageFailed);
    }
  }

  Widget _viewport(double width) {
    final height = width / _aspect;
    final crop = _crop;
    final scale = width / crop.width;
    final origin = Offset(width / 2, height / 2);
    final frame = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (details) {
        _initialZoom = _zoom;
        _anchor = _center + (details.localFocalPoint - origin) / scale;
      },
      onScaleUpdate: (details) {
        final zoom = (_initialZoom * details.scale).clamp(1.0, _maxZoom);
        final offset =
            (details.localFocalPoint - origin) * (_baseWidth / zoom / width);
        _position(zoom, _anchor - offset);
      },
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            if (widget.aspect != null)
              const Positioned.fill(child: ColoredBox(color: Colors.black)),
            Positioned(
              left: -crop.left * scale,
              top: -crop.top * scale,
              width: _image!.width * scale,
              height: _image!.height * scale,
              child: RawImage(image: _image, fit: BoxFit.fill),
            ),
          ],
        ),
      ),
    );
    if (!widget.banner) return ClipOval(child: frame);
    if (widget.aspect != null) return frame;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: frame,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final ready = _image != null && !_processing;
    return PopScope<ProfileImage>(
      canPop: !_processing,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: FluentAppBar(
          title: widget.banner ? loc.epChangeBanner : loc.epAvatar,
          onBack: () => Navigator.maybePop(context),
          actions: [
            AppButton.subtle(
              label: loc.pcFitCover,
              onPressed: ready ? _finish : null,
              loading: _processing,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _image == null
              ? const Center(child: AppLoading())
              : AbsorbPointer(
                  absorbing: _processing,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final width = math.min(
                        math.min(
                          box.maxWidth - 32,
                          widget.banner ? 720.0 : 460.0,
                        ),
                        math.max(160.0, box.maxHeight - 210) * _aspect,
                      );
                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _viewport(width),
                                const SizedBox(height: AppSpacing.lg),
                                Text(
                                  loc.epCropHint,
                                  style: colors.typography.bodySub,
                                  textAlign: TextAlign.center,
                                ),
                                Row(
                                  children: [
                                    AppIconButton(
                                      icon: AppIcons.refresh,
                                      tooltip: loc.epReset,
                                      onPressed: _reset,
                                    ),
                                    Expanded(
                                      child: Semantics(
                                        label: loc.epZoom,
                                        child: Slider(
                                          value: _zoom,
                                          min: 1,
                                          max: _maxZoom,
                                          label: '${(_zoom * 100).round()}%',
                                          onChanged: (zoom) =>
                                              _position(zoom, _center),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${(_zoom * 100).round()}%',
                                      style: colors.typography.caption,
                                    ),
                                  ],
                                ),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  children: [
                                    for (final (icon, direction, label) in [
                                      (
                                        AppIcons.arrowLeft01,
                                        const Offset(-1, 0),
                                        loc.epMoveLeft,
                                      ),
                                      (
                                        AppIcons.arrowUp01,
                                        const Offset(0, -1),
                                        loc.epMoveUp,
                                      ),
                                      (
                                        AppIcons.arrowDown01,
                                        const Offset(0, 1),
                                        loc.epMoveDown,
                                      ),
                                      (
                                        AppIcons.arrowRight01,
                                        const Offset(1, 0),
                                        loc.epMoveRight,
                                      ),
                                    ])
                                      AppIconButton(
                                        icon: icon,
                                        tooltip: label,
                                        onPressed: () => _position(
                                          _zoom,
                                          _center +
                                              direction * (_crop.height / 10),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ),
    );
  }
}
