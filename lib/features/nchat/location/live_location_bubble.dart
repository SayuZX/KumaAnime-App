import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'live_location_service.dart';
import 'location_copy.dart';
import 'location_map.dart';
import 'location_repository.dart';

class NChatLiveLocationBubble extends StatefulWidget {
  const NChatLiveLocationBubble({
    super.key,
    required this.message,
    required this.room,
    required this.viewer,
    required this.name,
    required this.avatar,
    this.nameOf,
    this.service,
    this.fullscreen = false,
  });

  final ChatMessage message;
  final String room, viewer, name, avatar;
  final String Function(String uid)? nameOf;
  final NChatLiveLocationService? service;
  final bool fullscreen;

  @override
  State<NChatLiveLocationBubble> createState() =>
      _NChatLiveLocationBubbleState();
}

class _NChatLiveLocationBubbleState extends State<NChatLiveLocationBubble> {
  NChatLiveLocationService get _service =>
      widget.service ?? NChatLiveLocationService.instance;
  Map get _raw => widget.message.extras['location'] as Map;
  String? get _id =>
      _raw['session'] is String ? _raw['session'] as String : null;
  bool get _mine =>
      widget.viewer.isNotEmpty && widget.viewer == widget.message.senderId;
  StreamSubscription<LiveFix?>? _subscription;
  LiveFix? _fix;
  Timer? _clock;
  bool _ended = false, _failed = false, _stopping = false;
  bool? _dark;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(NChatLiveLocationBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message.id != oldWidget.message.id ||
        widget.viewer != oldWidget.viewer ||
        widget.room != oldWidget.room ||
        _id != (oldWidget.message.extras['location'] as Map)['session'])
      _bind();
  }

  void _bind() {
    _cancel();
    _ended = _raw['ended'] == true;
    _failed = false;
    _stopping = false;
    _fix = null;
    final id = _id;
    if (_ended || id == null) return;
    final expiry = _raw['expiresAt'];
    if (widget.viewer.isEmpty ||
        widget.room.isEmpty ||
        !RegExp(r'^[a-zA-Z0-9]{20}$').hasMatch(id) ||
        expiry is! int ||
        expiry <= DateTime.now().millisecondsSinceEpoch) {
      _ended = true;
      return;
    }
    _subscription = _service.repository
        .watch(id)
        .listen(
          (fix) {
            if (fix == null ||
                fix.message != widget.message.id ||
                fix.room != widget.room ||
                fix.sender != widget.message.senderId ||
                !fix.active(DateTime.now()))
              return _end();
            setState(() {
              _fix = fix;
              _failed = false;
            });
            _tick();
          },
          onError: (Object error) {
            if (error is FirebaseException &&
                const {
                  'permission-denied',
                  'unauthenticated',
                  'not-found',
                }.contains(error.code)) {
              _end();
            } else {
              setState(() => _failed = true);
            }
          },
          onDone: () {
            if (!_failed) _end();
          },
        );
  }

  bool get _interactive => _fix?.active(DateTime.now()) ?? _id == null;

  void _tick() {
    _clock?.cancel();
    final fix = _fix;
    if (fix == null) return;
    final now = DateTime.now();
    if (!fix.active(now)) return _end();
    final lease = fix.dueAt.difference(now);
    final interval = fix.expiresAt.difference(now).inMinutes == 0
        ? const Duration(seconds: 1)
        : const Duration(seconds: 10);
    _clock = Timer(lease < interval ? lease : interval, () {
      if (!mounted) return;
      setState(() {});
      _tick();
    });
  }

  void _cancel() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _clock?.cancel();
  }

  void _end() {
    _cancel();
    if (mounted)
      setState(() {
        _fix = null;
        _ended = true;
      });
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  Future<void> _openMaps(NChatLocationData point) async {
    final loc = AppLocalizations.of(context);
    for (final uri in [point.geoUri, point.webUri]) {
      if (!mounted || !_interactive || _ended) return;
      try {
        if (await launchUrl(
          Uri.parse(uri),
          mode: LaunchMode.externalApplication,
        ))
          return;
      } on PlatformException {
        continue;
      }
    }
    AppNotification.warning(loc.ncLocationNoMaps);
  }

  void _expand() {
    if (!_interactive || _ended) return;
    NChatRoutes.push<void>(
      context,
      NChatLiveLocationBubble(
        message: widget.message,
        viewer: widget.viewer,
        room: widget.room,
        name: widget.name,
        avatar: widget.avatar,
        nameOf: widget.nameOf,
        fullscreen: true,
        service: widget.service,
      ),
    );
  }

  Future<void> _stop() async {
    final id = _id;
    if (id == null || _stopping) return;
    final loc = AppLocalizations.of(context);
    setState(() => _stopping = true);
    final local = _service.activeId == id;
    final ok = await _service.stop(widget.viewer, id);
    if (!mounted || _id != id) return;
    setState(() => _stopping = false);
    if (ok) {
      _end();
    } else {
      AppNotification.warning(
        local ? loc.liveOffline : loc.liveRemoteStopFailed,
        actionLabel: loc.retry,
        onAction: () {
          if (mounted && _id == id) unawaited(_stop());
        },
      );
    }
  }

  Future<void> _recipients() async {
    final id = _id;
    final audience = _fix?.recipients;
    if (id == null || audience == null) return;
    final loc = AppLocalizations.of(context);
    final user = await AppBottomSheet.show<String>(
      context,
      scrollable: false,
      heightFactor: .65,
      title: loc.liveAudience,
      child: ListView.builder(
        itemCount: audience.length,
        itemBuilder: (sheet, index) {
          final uid = audience[index];
          final label = widget.nameOf?.call(uid);
          return ListTile(
            title: Text(label == null || label.isEmpty ? uid : label),
            subtitle: label != uid ? Text(uid) : null,
            trailing: AppIconButton(
              icon: AppIcons.userRemove01,
              tooltip: loc.liveRevoke,
              color: sheet.appColors.danger,
              onPressed: () => Navigator.pop(sheet, uid),
            ),
          );
        },
      ),
    );
    if (!mounted || user == null || _id != id || _ended) return;
    try {
      final stopped = await _service.revoke(widget.viewer, id, user);
      if (mounted && stopped && _id == id) _end();
    } on Exception {
      AppNotification.error(loc.liveFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final fix = _fix;
    final live = _id != null;
    final point = live ? fix?.point : nchatLocationOf(widget.message);
    final full = widget.fullscreen;
    final now = DateTime.now();
    final stale = _failed || fix != null && fix.stale(now);
    final map = point == null
        ? null
        : NChatLocationMap(
            dark: _dark,
            preview: !full,
            point: point,
            avatar: FluentAvatar(
              avatar: widget.avatar,
              name: widget.name,
              userId: widget.message.senderId.isEmpty
                  ? null
                  : widget.message.senderId,
              inChat: true,
              size: AppSpacing.buttonHeight,
            ),
          );
    final details = Padding(
      padding: full
          ? AppSpacing.cardInsets
          : const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_ended)
            Text(loc.liveEnded, style: colors.typography.bodyStrong)
          else if (point == null) ...[
            if (_failed)
              AppButton.text(label: loc.retry, onPressed: () => setState(_bind))
            else
              const Center(child: AppLoading(size: AppIconSize.md)),
          ] else ...[
            Row(
              children: [
                if (live)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppSpacing.sm,
                    ),
                    child: AppIcon(
                      stale ? AppIcons.locationOffline01 : AppIcons.gpsSignal01,
                      color: stale ? colors.warning : colors.success,
                      size: AppIconSize.sm,
                    ),
                  ),
                Expanded(
                  child: Text(
                    live
                        ? (stale ? loc.liveStale : loc.liveTitle)
                        : point.name.isEmpty
                        ? loc.ncPreviewLocation
                        : point.name,
                    style: colors.typography.bodyStrong,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            if (fix != null)
              Text(
                '${loc.liveUpdated(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(fix.updatedAt)))} · '
                '${loc.liveRemaining(_time(fix.expiresAt.difference(now)))}',
                style: colors.typography.bodySub,
              ),
            if (point.address.isNotEmpty)
              Text(point.address, style: colors.typography.bodySub),
            Text(
              [
                point.coordinateLabel,
                if (point.accuracy case final accuracy?)
                  loc.ncLocationAccuracy(accuracy.round().toString()),
              ].join(' · '),
              style: colors.typography.caption,
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppButton.subtle(
                  label: loc.ncLocationOpenMaps,
                  onPressed: () => _openMaps(point),
                ),
                if (full && _mine && fix != null && fix.recipients.length > 1)
                  AppButton.text(
                    label: loc.liveAudience,
                    onPressed: _recipients,
                  ),
              ],
            ),
          ],
          if (!_ended && live && _mine)
            AppButton.subtleDanger(
              label: loc.liveStop,
              expand: true,
              loading: _stopping,
              onPressed: _stopping ? null : _stop,
            ),
        ],
      ),
    );
    if (!full) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (map != null)
            Semantics(
              button: true,
              label: loc.locationFull,
              child: GestureDetector(
                onTap: _expand,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
                  child: AspectRatio(aspectRatio: 1.65, child: map),
                ),
              ),
            ),
          details,
        ],
      );
    }
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(
        title: live ? loc.liveTitle : loc.ncLocationTitle,
        subtitle: widget.name,
        actions: [
          if (map != null)
            AppIconButton(
              icon: AppIcons.layers01,
              tooltip: loc.locationTheme,
              onPressed: () =>
                  setState(() => _dark = !(_dark ?? colors.isDark)),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final landscape = box.maxWidth > box.maxHeight;
            final scroll = SingleChildScrollView(child: details);
            if (map == null) return Center(child: scroll);
            return Flex(
              direction: landscape ? Axis.horizontal : Axis.vertical,
              children: [
                Expanded(child: map),
                ConstrainedBox(
                  constraints: landscape
                      ? BoxConstraints(maxWidth: box.maxWidth * .43)
                      : BoxConstraints(maxHeight: box.maxHeight * .50),
                  child: scroll,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _time(Duration remaining) {
    String pad(int n) => n.toString().padLeft(2, '0');
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = pad(remaining.inSeconds.remainder(60));
    return hours > 0
        ? '$hours:${pad(minutes)}:$seconds'
        : '${pad(minutes)}:$seconds';
  }
}
