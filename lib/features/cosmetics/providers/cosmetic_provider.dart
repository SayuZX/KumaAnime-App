import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/cosmetic_item.dart';
import '../services/cosmetic_cdn_service.dart';

/// Only a server selection or an explicit preview can resolve remote media.
class CosmeticProvider extends StatefulWidget {
  const CosmeticProvider({super.key, required this.id, required this.builder});
  final String? id;
  final Widget Function(BuildContext, CosmeticItem?) builder;

  @override
  State<CosmeticProvider> createState() => _CosmeticProviderState();
}

class _CosmeticProviderState extends State<CosmeticProvider> {
  final _cdn = NovaCosmeticCdnService.instance;

  @override
  void initState() {
    super.initState();
    _cdn.catalog.addListener(_refreshItem);
    _load();
  }

  CosmeticItem? _item;

  void _refreshItem() {
    final next = _cdn.catalog.value[widget.id];
    if (identical(next, _item)) return;
    if (next != null && _item != null &&
        !next.original &&
        next.slot == _item!.slot &&
        next.thumbnail.sha256 == _item!.thumbnail.sha256 &&
        next.thumbnail.bytes == _item!.thumbnail.bytes &&
        next.motion.sha256 == _item!.motion.sha256 &&
        next.motion.bytes == _item!.motion.bytes &&
        next.title == _item!.title &&
        next.collection == _item!.collection) {
      return;
    }
    setState(() => _item = next);
  }

  @override
  void didUpdateWidget(CosmeticProvider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) _load();
  }

  @override
  void dispose() {
    _cdn.catalog.removeListener(_refreshItem);
    super.dispose();
  }

  void _load() {
    final id = widget.id;
    _item = _cdn.catalog.value[id];
    if (id != null && id != 'none') {
      unawaited(_cdn.refresh(force: _cdn.failed && id.startsWith('effect_')));
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _item);
}
