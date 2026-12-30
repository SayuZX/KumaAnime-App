import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/location/live_location_service.dart';
import 'package:kumaanime/features/nchat/location/location_confirmation.dart';
import 'package:kumaanime/features/nchat/location/location_copy.dart';
import 'package:kumaanime/features/nchat/location/location_map.dart';
import 'package:kumaanime/features/nchat/location/location_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

/// A successful live share is already published atomically by the service.
/// A one-time pin goes through the room's normal rich attachment outbox.
typedef LocationSelection = ({NChatLocationData? pin});

class NChatLocationPicker extends StatefulWidget {
  const NChatLocationPicker({
    super.key,
    required this.owner,
    required this.room,
    required this.audience,
    required this.recipients,
    this.service,
  });

  final String owner, room, audience;
  final List<String> recipients;
  final NChatLiveLocationService? service;

  static Future<LocationSelection?> open(
    BuildContext context, {
    required String owner,
    required String room,
    required String audience,
    required List<String> recipients,
  }) => NChatRoutes.push<LocationSelection>(
    context,
    NChatLocationPicker(
      owner: owner,
      room: room,
      audience: audience,
      recipients: recipients,
    ),
    fullscreenDialog: true,
  );

  @override
  State<NChatLocationPicker> createState() => _NChatLocationPickerState();
}

class _NChatLocationPickerState extends State<NChatLocationPicker> {
  late final _service = widget.service ?? NChatLiveLocationService.instance;
  NChatLocations get _locations => _service.repository;
  final _search = TextEditingController();
  final _focus = FocusNode();
  NChatLocationData? _current, _manual;
  List<NChatLocationData>? _results;
  bool? _dark;
  bool _locating = false, _searching = false, _sharing = false;
  LocationIssue? _issue;
  String? _searchError;
  int _generation = 0;
  int _selection = 0;

  @override
  void initState() {
    super.initState();
    if (_locations.supported) unawaited(_locate(request: false));
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<NChatLocationData?> _locate({bool request = true}) async {
    if (_locating) return null;
    setState(() {
      _locating = true;
      _issue = null;
    });
    try {
      final point = (await _locations.locate(request: request)).point;
      if (!mounted) return null;
      setState(() {
        _current = point;
        if (request) _manual = null;
      });
      return point;
    } on Exception catch (error) {
      if (!mounted) return null;
      setState(() {
        _current = null;
        _issue = !request && error == LocationIssue.denied
            ? null
            : error is LocationIssue
            ? error
            : LocationIssue.failed;
      });
      return null;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _clearSearch() {
    _generation++;
    _focus.unfocus();
    _search.clear();
    setState(() {
      _results = null;
      _searching = false;
      _searchError = null;
    });
  }

  Future<void> _find(String input, {NChatLocationData? near}) async {
    final query = input.trim();
    if (query.isEmpty && near == null) return _clearSearch();
    _focus.unfocus();
    final revision = ++_generation;
    final loc = AppLocalizations.of(context);
    setState(() {
      _results = null;
      _searchError = null;
      _searching = true;
    });
    try {
      final places = await _locations.places(query, loc.localeName, near: near);
      if (!mounted || revision != _generation) return;
      setState(() {
        _results = places;
        if (places.isEmpty) _searchError = loc.ncNoResults;
      });
    } on Exception {
      if (mounted && revision == _generation)
        setState(() => _searchError = loc.locationSearchFailed);
    } finally {
      if (mounted && revision == _generation)
        setState(() => _searching = false);
    }
  }

  Future<void> _send({bool manual = false}) async {
    final loc = AppLocalizations.of(context);
    final point = manual ? _manual : await _locate();
    if (!mounted || point == null) return;
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.ncLocationSend,
      body:
          '${loc.locationTo(widget.audience)}\n${point.coordinateLabel}\n${loc.liveOneTime}',
      confirmLabel: loc.roomSend,
      cancelLabel: loc.ncCancel,
    );
    if (confirmed && mounted)
      Navigator.pop<LocationSelection>(context, (pin: point));
  }

  Future<void> _live() async {
    final loc = AppLocalizations.of(context);
    final minutes = await confirmLiveLocation(context, widget.audience);
    if (!mounted || minutes == null) return;
    setState(() {
      _sharing = true;
      _issue = null;
    });
    try {
      await _locations.check(request: true);
      if (!mounted) return;
      await _service.start(
        owner: widget.owner,
        room: widget.room,
        label: widget.audience,
        recipients: widget.recipients,
        minutes: minutes,
        loc: loc,
      );
      if (mounted) Navigator.pop<LocationSelection>(context, (pin: null));
    } on Exception catch (error) {
      if (mounted)
        setState(
          () => _issue = error is LocationIssue ? error : LocationIssue.failed,
        );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final results = _searching || _results != null || _searchError != null;
    return PopScope(
      canPop: !_sharing,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: FluentAppBar(
          title: loc.ncLocationTitle,
          subtitle: loc.locationTo(widget.audience),
          actions: [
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
          child: AbsorbPointer(
            absorbing: _sharing,
            child: LayoutBuilder(
              builder: (context, box) {
                final landscape =
                    box.maxWidth >= 600 || box.maxWidth > box.maxHeight * 1.3;
                final map = NChatLocationMap(
                  key: ValueKey(_selection),
                  point: _manual ?? _current,
                  current: _manual == null ? null : _current,
                  dark: _dark,
                  onRecenter: _locations.supported ? _locate : null,
                  onPin: (pin) {
                    _focus.unfocus();
                    setState(() => _manual = pin);
                  },
                );
                final content = ListView(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                        horizontal: AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: AppSearchField(
                              hint: loc.locationSearch,
                              controller: _search,
                              focusNode: _focus,
                              margin: EdgeInsets.zero,
                              onSubmitted: _find,
                              debounce: Duration.zero,
                              onChanged: (value) {
                                if (value.isEmpty) _clearSearch();
                              },
                            ),
                          ),
                          if (results)
                            AppIconButton(
                              icon: AppIcons.cancel01,
                              tooltip: loc.ncCancel,
                              onPressed: _clearSearch,
                            ),
                        ],
                      ),
                    ),
                    if (!landscape && !results)
                      SizedBox(
                        height: (box.maxHeight * .45).clamp(220, 480),
                        child: map,
                      ),
                    if (results) ...[
                      if (_searching) const Center(child: AppLoading()),
                      if (_searchError case final error?)
                        Padding(
                          padding: AppSpacing.cardInsets,
                          child: Text(error, style: colors.typography.body),
                        ),
                      for (final place
                          in _results ?? const <NChatLocationData>[])
                        ListTile(
                          leading: AppIcon(
                            AppIcons.location01,
                            color: colors.accent,
                          ),
                          title: Text(
                            place.name.isEmpty
                                ? place.coordinateLabel
                                : place.name,
                          ),
                          subtitle: place.address.isEmpty && place.name.isEmpty
                              ? null
                              : Text(
                                  place.address.isEmpty
                                      ? place.coordinateLabel
                                      : place.address,
                                ),
                          onTap: () {
                            _clearSearch();
                            setState(() {
                              _manual = place;
                              _selection++;
                            });
                          },
                        ),
                    ] else
                      ..._actions(loc),
                  ],
                );
                if (!landscape) return content;
                return Row(
                  children: [
                    Expanded(child: map),
                    Expanded(child: content),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _actions(AppLocalizations loc) {
    final colors = context.appColors;
    final here = _current;
    final selected = _manual ?? here;
    final issue = _issue;
    final settings =
        issue == LocationIssue.disabled ||
        issue == LocationIssue.settings ||
        issue == LocationIssue.notifications;
    final busy = _locating || _sharing;
    return [
      if (issue != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(switch (issue) {
                LocationIssue.disabled => loc.ncLocationDisabled,
                LocationIssue.denied ||
                LocationIssue.settings => loc.ncLocationDenied,
                LocationIssue.notifications => loc.liveNotifications,
                LocationIssue.busy => loc.liveBusy,
                LocationIssue.audience => loc.liveChanged,
                LocationIssue.failed => loc.liveFailed,
              }, style: colors.typography.bodySub),
              if (settings)
                AppButton.text(
                  label: loc.stateOpenSettings,
                  onPressed: issue == LocationIssue.disabled
                      ? Geolocator.openLocationSettings
                      : Geolocator.openAppSettings,
                ),
            ],
          ),
        ),
      if (_manual case final point?)
        ListTile(
          leading: AppIcon(AppIcons.location01, color: colors.accent),
          title: Text(loc.locationPin, style: colors.typography.bodyStrong),
          subtitle: Text(
            point.name.isEmpty
                ? point.coordinateLabel
                : '${point.name} · ${point.coordinateLabel}',
          ),
          onTap: () => _send(manual: true),
        ),
      if (_locations.supported)
        ListTile(
          leading: _locating
              ? const AppLoading(size: AppIconSize.md)
              : AppIcon(AppIcons.gpsSignal01, color: colors.accent),
          title: Text(loc.locationCurrent, style: colors.typography.bodyStrong),
          subtitle: here == null
              ? null
              : Text(
                  '${here.coordinateLabel} · ${loc.ncLocationAccuracy(here.accuracy!.round().toString())}',
                ),
          onTap: busy ? null : _send,
        ),
      if (_locations.supported && widget.recipients.isNotEmpty)
        ListTile(
          leading: _sharing
              ? const AppLoading(size: AppIconSize.md)
              : AppIcon(AppIcons.clock01, color: colors.success),
          title: Text(loc.liveAction, style: colors.typography.bodyStrong),
          subtitle: Text([15, 60, 480].map(loc.liveMinutes).join(' · ')),
          onTap: busy ? null : _live,
        ),
      if (_manual == null)
        ListTile(
          leading: const AppIcon(AppIcons.location01),
          title: Text(loc.locationManual),
          subtitle: Text(loc.ncLocationDragHint),
          onTap: () {
            if (here != null) {
              setState(
                () => _manual = NChatLocationData(
                  latitude: here.latitude,
                  longitude: here.longitude,
                ),
              );
            } else {
              _focus.requestFocus();
            }
          },
        ),
      if (selected != null && _locations.supported)
        ListTile(
          leading: const AppIcon(AppIcons.search01),
          title: Text(loc.locationNearby),
          onTap: () => _find('', near: selected),
        ),
    ];
  }
}
