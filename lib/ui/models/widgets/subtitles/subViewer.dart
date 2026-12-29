import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:kumaanime/features/content/playback/captions.dart'
    show CaptionIndex;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleFontResolver.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';

class SubViewer extends StatefulWidget {
  final VideoController controller;
  final String? subtitleSource;
  final List<Subtitle>? subs;
  final Map<String, String>? headers;
  final SubtitleFormat format;
  final SubtitleSettings settings;
  final bool isOffline;
  final bool isLoading;

  const SubViewer({
    super.key,
    required this.controller,
    this.subtitleSource,
    this.subs,
    required this.settings,
    this.format = SubtitleFormat.VTT,
    this.headers = const {},
    this.isOffline = false,
    this.isLoading = false,
  });

  @override
  State<SubViewer> createState() => _SubViewerState();
}

class _SubViewerState extends State<SubViewer> {
  CaptionIndex? _index;
  List<Subtitle> activeSubtitles = const [];
  bool areSubsLoading = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_updateSubtitle);
    _selectTrack();
  }

  @override
  void didUpdateWidget(SubViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_updateSubtitle);
      widget.controller.addListener(_updateSubtitle);
    }
    if (oldWidget.subs != widget.subs ||
        oldWidget.subtitleSource != widget.subtitleSource ||
        oldWidget.isOffline != widget.isOffline ||
        oldWidget.format != widget.format ||
        !mapEquals(oldWidget.headers, widget.headers)) {
      _selectTrack();
    } else if (oldWidget.controller != widget.controller ||
        oldWidget.settings.offset != widget.settings.offset) {
      activeSubtitles = _current();
    }
  }

  void _selectTrack() {
    final generation = ++_generation;
    final supplied = widget.subs;
    final source = widget.subtitleSource;
    _index = null;
    areSubsLoading = false;
    if (supplied != null && supplied.isNotEmpty) {
      // CaptionIndex sorts cues. The subtitle controller owns its original list.
      _index = CaptionIndex(supplied.toList(growable: false));
    } else if (source != null && source.isNotEmpty) {
      areSubsLoading = true;
      unawaited(_load(source, generation));
    }
    activeSubtitles = _current();
  }

  Future<void> _load(String source, int generation) async {
    try {
      final parser = Subtitleparsers();
      final lines = widget.isOffline
          ? await parser.parseSubsFromFile(source, widget.format)
          : await parser
                .parseSubsFromUrl(
                  source,
                  widget.format,
                  headers: widget.headers ?? const {},
                )
                .timeout(const Duration(seconds: 12));
      if (!mounted || generation != _generation) return;
      _index = CaptionIndex(lines);
    } on Exception catch (error) {
      if (!mounted || generation != _generation) return;
      debugPrint('[SUBVIEWER] Subtitle load failed: ${error.runtimeType}');
    }
    setState(() {
      areSubsLoading = false;
      activeSubtitles = _current();
    });
  }

  List<Subtitle> _current() {
    final position = widget.controller.position;
    if (position == null || _index == null) return const [];
    return _index!.at(
      Duration(
        milliseconds: position + (widget.settings.offset * 1000).round(),
      ),
    );
  }

  void _updateSubtitle() {
    final current = _current();
    if (!identical(activeSubtitles, current)) {
      setState(() => activeSubtitles = current);
    }
  }

  double get _baseFontSize => (Platform.isWindows || Platform.isLinux)
      ? widget.settings.fontSize * 1.5
      : widget.settings.fontSize;

  TextStyle subTextStyle([Subtitle? sub]) {
    final embedded = widget.settings.useEmbeddedStyles ? sub?.style : null;

    final family =
        embedded?.fontFamily ?? widget.settings.fontFamily ?? "Rubik";
    final bold = embedded?.bold ?? widget.settings.bold;
    final color = embedded?.primaryColor != null
        ? Color(embedded!.primaryColor!)
        : widget.settings.textColor;

    return TextStyle(
      fontSize: _baseFontSize,
      fontFamily: SubtitleFontResolver.resolve(family),
      color: color,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      fontStyle: (embedded?.italic ?? false)
          ? FontStyle.italic
          : FontStyle.normal,
      decoration: (embedded?.underline ?? false)
          ? TextDecoration.underline
          : TextDecoration.none,
      decorationColor: color,
      fontFamilyFallback: SubtitleFontResolver.fallbacks(family),
    );
  }

  Color _strokeColorFor(Subtitle sub) {
    final embedded = widget.settings.useEmbeddedStyles ? sub.style : null;
    if (embedded?.outlineColor != null) return Color(embedded!.outlineColor!);
    return widget.settings.strokeColor;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading || areSubsLoading) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: EdgeInsets.only(bottom: widget.settings.bottomMargin + 20),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: AppLoading(color: Colors.white),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  AppLocalizations.of(context).subLoading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final Map<SubtitleAlignment, List<Subtitle>> subsGrouped = {};
    for (final sub in activeSubtitles) {
      subsGrouped.putIfAbsent(sub.alignment, () => []).add(sub);
    }

    for (var list in subsGrouped.values) {
      list.sort((a, b) => a.start.compareTo(b.start));
    }

    final size = MediaQuery.of(context).size;

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Stack(
        children: subsGrouped.entries.map((group) {
          final alignment = group.key;
          final subsGroup = group.value;

          return Align(
            alignment: getLineAlignment(alignment),
            child: Container(
              margin: EdgeInsets.only(
                bottom: widget.settings.bottomMargin,
                top: widget.settings.bottomMargin,
              ),
              constraints: BoxConstraints(
                maxWidth: size.width / 1.4,
                maxHeight: size.height * 0.7,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: size.width / 1.4,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: subsGroup
                        .map(
                          (sub) => Opacity(
                            opacity: widget.settings.opacity,
                            child: SubtitleText(
                              text: sub.dialogue,
                              style: subTextStyle(sub),
                              strokeColor: _strokeColorFor(sub),
                              strokeWidth: widget.settings.strokeWidth,
                              backgroundColor: widget.settings.backgroundColor,
                              backgroundTransparency:
                                  widget.settings.backgroundTransparency,
                              enableShadows: widget.settings.enableShadows,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Alignment getLineAlignment(SubtitleAlignment alignment) {
    switch (alignment) {
      case SubtitleAlignment.topLeft:
        return Alignment.topLeft;
      case SubtitleAlignment.topCenter:
        return Alignment.topCenter;
      case SubtitleAlignment.topRight:
        return Alignment.topRight;
      case SubtitleAlignment.centerLeft:
        return Alignment.centerLeft;
      case SubtitleAlignment.center:
        return Alignment.center;
      case SubtitleAlignment.centerRight:
        return Alignment.centerRight;
      case SubtitleAlignment.bottomLeft:
        return Alignment.bottomLeft;
      case SubtitleAlignment.bottomCenter:
        return Alignment.bottomCenter;
      case SubtitleAlignment.bottomRight:
        return Alignment.bottomRight;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_updateSubtitle);
    super.dispose();
  }
}
