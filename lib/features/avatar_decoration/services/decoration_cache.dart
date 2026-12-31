import 'dart:convert';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/featureFlags.dart';

import '../models/decoration_model.dart';

class DecorationCache {
  DecorationCache._();
  static final instance = DecorationCache._();
  Future<Map<String, DecorationModel>>? _loading;
  Map<String, DecorationModel> catalog = const {};

  Future<Map<String, DecorationModel>> load() =>
      catalog.isNotEmpty ? Future.value(catalog) : _loading ??= _load();

  Future<Map<String, DecorationModel>> _load() async {
    try {
      if (kReleaseMode) {
        return catalog = Map.unmodifiable({
          if (FeatureFlags.wraithAvatarDecorationEnabled) 'wraith': DecorationModel.wraith,
        });
      }
      final data = jsonDecode(
        await rootBundle.loadString('assets/decorations/manifest.json'),
      ) as Map;
      final items = (data['items'] as List).cast<Map<String, dynamic>>().map(
        DecorationModel.fromJson,
      );
      return catalog = Map.unmodifiable({
        for (final item in items) item.id: item,
        if (FeatureFlags.wraithAvatarDecorationEnabled)
          'wraith': DecorationModel.wraith,
      });
    } finally {
      _loading = null;
    }
  }
}
