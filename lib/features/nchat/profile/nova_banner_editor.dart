import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/pages/settingPages/profileImage.dart';
import 'package:material_ui/material_ui.dart';

enum _ImageAction { reposition, replace, remove }

abstract final class NovaBannerEditor {
  /// Returns a new HTTPS draft, an empty draft for removal, or null to leave
  /// the existing image intact. Only the parent form commits the draft.
  static Future<String?> edit(
    BuildContext context, {
    required String current,
    required bool banner,
    required bool Function() canEdit,
  }) async {
    if (!context.mounted) return null;
    final loc = AppLocalizations.of(context);
    final owner = ChatService.instance.uid;
    final route = ModalRoute.of(context);
    bool active() =>
        context.mounted &&
        route?.isActive != false &&
        ChatService.instance.uid == owner &&
        canEdit();
    bool allowed() {
      if (active()) return true;
      if (context.mounted && route?.isActive != false) {
        AppNotification.error(loc.reqDenied);
      }
      return false;
    }

    if (!allowed()) return null;
    final url = current.trim();
    final action = url.isEmpty
        ? _ImageAction.replace
        : await _choose(context, loc, banner);
    if (action == null || !context.mounted || !allowed()) return null;
    if (action == _ImageAction.remove) return '';

    final XFile? source;
    if (action == _ImageAction.reposition) {
      final dismiss = AppNotification.loading(loc.ncmDownloading);
      try {
        final provider = url.startsWith('https://')
            ? fluentImageProvider(url)
            : null;
        if (provider is! CachedNetworkImageProvider ||
            Uri.parse(url).port != 443) {
          throw const FormatException('invalid_image_url');
        }
        // Fetch the original cache entry, not a decoded/resized header thumbnail.
        final cache =
            provider.cacheManager ??
            CachedNetworkImageProvider.defaultCacheManager;
        final original = await cache
            .getSingleFile(provider.url)
            .timeout(const Duration(seconds: 30));
        source = XFile(original.path);
      } on Exception {
        if (active()) AppNotification.error(loc.ncmDownloadFailed);
        return null;
      } finally {
        dismiss();
      }
    } else {
      try {
        source = await ProfileImage.pickFile(context, canEdit: allowed);
      } on Exception {
        if (active()) AppNotification.error(loc.ncFilePickFailed);
        return null;
      }
    }
    if (source == null ||
        !context.mounted ||
        route?.isCurrent == false ||
        !allowed()) {
      return null;
    }
    final image = await NChatRoutes.push<ProfileImage>(
      context,
      ProfileCropPage(
        file: source,
        banner: banner,
        aspect: banner ? NovaProfileMetrics.bannerAspect : 1,
      ),
    );
    if (image == null || !allowed()) return null;
    if (owner == null) {
      AppNotification.error(loc.reqDenied);
      return null;
    }
    final dismiss = AppNotification.loading(loc.msgUploading);
    try {
      final result = await MediaUploadService.uploadAvatarBytes(
        image.bytes,
        uid: owner,
        canEdit: active,
      );
      if (!allowed()) return null;
      if (result.ok) return result.url;
      AppNotification.error(loc.accountPhotoUploadFailed);
    } on Exception {
      if (active()) AppNotification.error(loc.accountPhotoUploadFailed);
    } finally {
      dismiss();
    }
    return null;
  }

  static Future<_ImageAction?> _choose(
    BuildContext context,
    AppLocalizations loc,
    bool banner,
  ) => AppBottomSheet.show<_ImageAction>(
    context,
    title: banner ? loc.clanBanner : loc.epAvatar,
    child: Builder(
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NChatSettingsAction(
            icon: AppIcons.edit02,
            label: loc.naZoom,
            onTap: () => Navigator.pop(sheet, _ImageAction.reposition),
          ),
          NChatSettingsAction(
            icon: AppIcons.image01,
            label: banner ? loc.clanChangeBanner : loc.ncSetNewPhoto,
            onTap: () => Navigator.pop(sheet, _ImageAction.replace),
          ),
          NChatSettingsAction(
            icon: AppIcons.delete02,
            label: loc.ncDelete,
            destructive: true,
            onTap: () => Navigator.pop(sheet, _ImageAction.remove),
          ),
        ],
      ),
    ),
  );
}
