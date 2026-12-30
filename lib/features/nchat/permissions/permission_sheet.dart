import 'dart:io';

import 'package:flutter/services.dart'
    show PlatformException, MissingPluginException;
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

/// Call and recording controllers can outlive individual routes. Resolve the
/// current overlay only when consent is missing; never retain a BuildContext.
abstract final class NChatPermissionSheet {
  static GlobalKey<NavigatorState>? navigator;

  static Future<bool> _explain(
    BuildContext context,
    String title,
    String body, {
    bool settings = false,
  }) async {
    final loc = AppLocalizations.of(context);
    final proceed = await AppBottomSheet.show<bool>(
      context,
      title: title,
      description: settings ? '$body\n\n${loc.setupPermissionSettings}' : body,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton.primary(
              label: settings ? loc.stateOpenSettings : loc.cbContinue,
              onPressed: () => Navigator.pop(sheet, true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton.text(
              label: loc.setupSkip,
              onPressed: () => Navigator.pop(sheet, false),
            ),
          ],
        ),
      ),
    );
    if (proceed != true || !context.mounted) return false;
    if (settings) {
      await openAppSettings();
      return false;
    }
    return true;
  }

  static Future<bool> _capture(
    BuildContext? context,
    List<Permission> permissions,
    (String, String) Function(AppLocalizations) describe, {
    bool Function()? active,
  }) async {
    try {
      final missing = <Permission>[];
      var needsSettings = false;
      for (final permission in permissions) {
        final status = await permission.status;
        if (status.isGranted) continue;
        missing.add(permission);
        needsSettings |= status.isPermanentlyDenied || status.isRestricted;
      }
      if (missing.isEmpty) return true;
      final target = context ?? navigator?.currentState?.overlay?.context;
      if (target == null || !target.mounted || active?.call() == false)
        return false;
      final (title, body) = describe(AppLocalizations.of(target));
      if (!await _explain(target, title, body, settings: needsSettings) ||
          !target.mounted ||
          active?.call() == false)
        return false;
      final result = await missing.request();
      return missing.every((item) => result[item]?.isGranted == true);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> notifications(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _explain(context, l.nsNotifications, l.setupPermissionBody);
  }

  static Future<bool> camera(BuildContext context) => _capture(context, const [
    Permission.camera,
  ], (l) => (l.ncCamera, l.setupCameraBody));

  static Future<bool> video(bool Function() active) => _capture(
    null,
    const [Permission.camera],
    (l) => (l.ncCamera, l.setupVideoBody),
    active: active,
  );

  static Future<bool> microphone(
    bool Function() active, {
    bool voiceNote = false,
  }) => _capture(
    null,
    const [Permission.microphone],
    (l) => (l.setupMic, voiceNote ? l.setupVoiceBody : l.setupMicBody),
    active: active,
  );

  static Future<bool> preview(BuildContext context) => _capture(context, const [
    Permission.microphone,
    Permission.camera,
  ], (l) => (l.nsMediaTest, l.setupPreviewBody));

  /// The system picker grants access to its selection. Do not request
  /// permission for the gallery or EXIF data just to choose an attachment.
  static Future<bool> choosePhotos(BuildContext context) {
    final l = AppLocalizations.of(context);
    return _explain(context, l.setupPhotoTitle, l.setupPhotoBody);
  }

  static Future<bool> savePhotos(
    BuildContext context, {
    bool automatic = false,
  }) async {
    final media = DeviceMediaService.instance;
    if (await media.canSave()) return true;
    if (!context.mounted) return false;
    final l = AppLocalizations.of(context);
    if (!await _explain(
      context,
      l.ncGallerySave,
      automatic ? l.nstoreGalleryNote : l.setupGallerySave,
    ))
      return false;
    if (await media.canSave(request: true)) return true;
    if (context.mounted &&
        (Platform.isIOS || Platform.isAndroid || Platform.isMacOS)) {
      final open = await AppDialog.confirm(
        context,
        title: l.statePermissionTitle,
        body: l.setupPermissionSettings,
        confirmLabel: l.stateOpenSettings,
      );
      if (open && context.mounted) {
        try {
          await media.openSettings();
        } on PlatformException {
          return false;
        } on MissingPluginException {
          return false;
        }
      }
    }
    return false;
  }
}
