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
    _load();
  }

  @override
  void didUpdateWidget(CosmeticProvider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) _load();
  }

  void _load() {
    if (widget.id != null && widget.id != 'none') unawaited(_cdn.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    return ValueListenableBuilder(
      valueListenable: _cdn.catalog,
      builder: (context, items, _) => widget.builder(context, items[id]),
    );
  }
}
