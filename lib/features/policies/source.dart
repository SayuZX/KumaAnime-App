import 'dart:async';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'repository.dart';
import 'text.dart';

class PolicySource extends StatefulWidget {
  const PolicySource({super.key, required this.builder});
  final Widget Function(PolicyCatalog catalog, Widget refresh) builder;

  @override
  State<PolicySource> createState() => _PolicySourceState();
}

class _PolicySourceState extends State<PolicySource> {
  String? _language;
  PolicyCatalog? _catalog;
  bool _failed = false, _offline = false, _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = PolicyText.of(context).language;
    if (lang == _language) return;
    _language = lang;
    _catalog = null;
    _failed = _offline = false;
    unawaited(_load(lang));
  }

  Future<void> _load(String lang, {bool force = false}) async {
    _busy = true;
    final repository = PolicyRepository.instance;
    final PolicyCatalog data;
    try {
      data = await repository.local(lang);
    } on FormatException {
      return _unavailable(lang);
    } on FlutterError {
      return _unavailable(lang);
    }
    if (!mounted || lang != _language) return;
    setState(() => _catalog = data);
    final fresh = await repository.refresh(lang, force: force);
    if (!mounted || lang != _language) return;
    setState(() {
      _offline = fresh == null;
      _catalog = fresh ?? data;
      _busy = false;
    });
    if (force && fresh != null)
      AppNotification.success(PolicyText.of(context).current);
  }

  void _unavailable(String lang) {
    if (!mounted || lang != _language) return;
    setState(() {
      _failed = true;
      _busy = false;
    });
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load(_language!, force: true));
  }

  @override
  Widget build(BuildContext context) {
    final text = PolicyText.of(context);
    final catalog = _catalog;
    if (catalog == null) {
      return Center(
        child: _failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(text.unavailable),
                  AppButton.text(
                    label: AppLocalizations.of(context).retry,
                    onPressed: _retry,
                  ),
                ],
              )
            : const AppLoading(),
      );
    }
    return widget.builder(
      catalog,
      TextButton.icon(
        onPressed: _busy ? null : _retry,
        icon: const AppIcon(AppIcons.refresh, size: AppIconSize.sm),
        label: Text(
          _offline
              ? '${text.offline} · ${AppLocalizations.of(context).retry}'
              : text.refresh,
        ),
      ),
    );
  }
}
