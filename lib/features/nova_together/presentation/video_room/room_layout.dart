import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:material_ui/material_ui.dart';

/// Feed zero is the local preview. Pins are personal and never change the
/// moderator's spotlight. Dismissing a spotlight lasts until the next change.
class RoomLayout {
  bool speaker = false;
  bool fullscreen = false;
  bool preview = true;
  int page = 0;
  int? pin, _speaker, _spotlight, _share, _ignoredSpotlight, _ignoredShare;

  int? get primary =>
      pin ??
      (_ignoredSpotlight != _spotlight ? _spotlight : null) ??
      (_ignoredShare != _share ? _share : null) ??
      (speaker ? _speaker : null);

  void update(List<RoomMember> members, int? spotlight) {
    bool present(int? id) => id != null && members.any((m) => m.feed == id);
    _spotlight = present(spotlight) ? spotlight : null;
    _share = members.where((m) => m.sharing && m.feed != 0).firstOrNull?.feed;
    if (_ignoredSpotlight != _spotlight) _ignoredSpotlight = null;
    if (_ignoredShare != _share) _ignoredShare = null;
    if (!present(pin)) {
      pin = null;
      fullscreen = false;
    }
    final speaking = members.where((m) => m.speaking && m.mic);
    if (!speaking.any((m) => m.feed == _speaker)) {
      _speaker =
          speaking.firstOrNull?.feed ??
          (present(_speaker) ? _speaker : members.firstOrNull?.feed);
    }
  }

  void grid() {
    _ignoredSpotlight = _spotlight;
    _ignoredShare = _share;
    speaker = fullscreen = false;
    pin = null;
    page = 0;
  }

  void toggleSpeaker() {
    final enable = !speaker || pin != null;
    grid();
    speaker = enable;
  }

  void togglePin(int feed) {
    if (pin == feed) {
      grid();
    } else {
      pin = feed;
    }
  }

  void expand(int feed) {
    if (fullscreen && pin == feed) {
      fullscreen = false;
    } else {
      pin = feed;
      fullscreen = true;
    }
  }

  void step(List<RoomMember> members, int delta) {
    if (members.length < 2) return;
    final current = members.indexWhere((m) => m.feed == primary);
    pin = members[(current + delta) % members.length].feed;
  }
}

/// Only the current page is built and subscribed. Short windows reserve space
/// for the pager only when the unpaginated layout cannot fit everyone.
class RoomGridGeometry {
  RoomGridGeometry(Size bounds, int count, int page) {
    const gap = AppSpacing.sm;
    final maxColumns = (bounds.width / 140).floor().clamp(1, 4);
    final maxRows = (bounds.height / 120).floor().clamp(1, 4);
    final rowsPerPage = count > maxColumns * maxRows
        ? ((bounds.height - AppSpacing.touchTarget) / 120).floor().clamp(1, 4)
        : maxRows;
    final perPage = maxColumns * rowsPerPage;
    pages = (count / perPage).ceil();
    current = page.clamp(0, pages - 1);
    start = current * perPage;
    length = math.min(perPage, count - start);
    final height = math.max(
      0.0,
      bounds.height - (pages > 1 ? AppSpacing.touchTarget : 0),
    );
    final ideal = math
        .sqrt(length * bounds.width / math.max(1, height))
        .round();
    final columns = ideal.clamp(
      (length / rowsPerPage).ceil(),
      math.min(maxColumns, length),
    );
    final rows = (length / columns).ceil();
    final rowHeight = math.max(0.0, (height - (rows - 1) * gap) / rows);
    for (var row = 0; row < rows; row++) {
      final rowSize = length ~/ rows + (row < length % rows ? 1 : 0);
      final width = (bounds.width - (rowSize - 1) * gap) / rowSize;
      for (var column = 0; column < rowSize; column++) {
        cells.add(
          Rect.fromLTWH(
            column * (width + gap),
            row * (rowHeight + gap),
            width,
            rowHeight,
          ),
        );
      }
    }
  }

  late final int pages, current, start, length;
  final cells = <Rect>[];
}
