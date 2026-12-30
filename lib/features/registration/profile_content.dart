import 'dart:async';

import 'package:kumaanime/core/commons/genresAndTags.dart' as catalog;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'verification.dart';

/// Keep edits local until submit. Untouched choices follow the account even
/// if another device updates the collection while the form is open.
final class ProfileContent {
  ProfileContent(this.uid, this._tracking);

  final String uid;
  final ContentTracking _tracking;
  bool? _personalized;
  Set<String>? _genres;

  bool get _current => _tracking.owner == uid && _tracking.member;
  bool get _ready => _current && _tracking.ready && !_tracking.diskError;
  bool get personalized => _personalized ?? (_ready && _tracking.personalized);
  Iterable<String> get genres =>
      _genres ?? (_ready ? _tracking.genres : const <String>[]);

  bool _matchesGenres(Set<String> selected) {
    final saved = _tracking.genres;
    return saved.length == selected.length && saved.every(selected.contains);
  }

  void personalize(bool enabled) => _personalized = enabled;

  void toggleGenre(String genre) {
    final selected = _genres ??= genres.toSet();
    if (!selected.remove(genre) && selected.length < 24) selected.add(genre);
  }

  void _check() {
    if (!_current) throw const RegistrationFailure('account-changed');
    if (_tracking.diskError) throw const RegistrationFailure('storage');
    if (!_tracking.ready || _tracking.offline) {
      throw const RegistrationFailure('content');
    }
  }

  // ContentTracking queues a change during an active sync. Wait for that
  // queue to drain before acknowledging the preference and advancing.
  Future<void> _settled() async {
    if (!_current || !_tracking.syncing) return;
    final done = Completer<void>();
    void changed() {
      if (!_current || !_tracking.syncing) {
        if (!done.isCompleted) done.complete();
      }
    }

    _tracking.addListener(changed);
    try {
      await done.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () => throw const RegistrationFailure('content'),
      );
    } finally {
      _tracking.removeListener(changed);
    }
  }

  Future<void> save(String owner) async {
    if (uid != owner) throw const RegistrationFailure('account-changed');
    if (_personalized == null && _genres == null) return;
    if (!_current) throw const RegistrationFailure('account-changed');
    if (_tracking.offline || _tracking.diskError) {
      await _tracking.sync();
    }
    await _settled();
    _check();
    final enabled = _personalized;
    if (enabled != null && enabled != _tracking.personalized) {
      await _tracking.personalize(enabled);
      await _settled();
      _check();
      if (enabled != _tracking.personalized) {
        throw const RegistrationFailure('content');
      }
    }
    final selected = _genres;
    if (personalized && selected != null && !_matchesGenres(selected)) {
      await _tracking.setGenres(selected.toList(growable: false));
      await _settled();
      _check();
      if (!_matchesGenres(selected)) throw const RegistrationFailure('content');
    }
  }
}

class ProfileContentSelector extends StatefulWidget {
  const ProfileContentSelector({
    super.key,
    required this.content,
    required this.busy,
  });

  final ProfileContent content;
  final bool busy;

  @override
  State<ProfileContentSelector> createState() => _ProfileContentSelectorState();
}

class _ProfileContentSelectorState extends State<ProfileContentSelector> {
  @override
  Widget build(BuildContext context) {
    final content = widget.content;
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return ListenableBuilder(
      listenable: content._tracking,
      builder: (context, _) {
        final enabled = !widget.busy && content._ready;
        final selected = content.genres;
        if (!content._current)
          return NChatRegistrationError(loc.nrAccountChanged);
        if (!content._tracking.ready && !content._tracking.diskError) {
          return const Center(child: AppLoading());
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.trackingPersonalize, style: type.bodyStrong),
              subtitle: Text(
                loc.trackingRecommendationHint,
                style: type.bodySub,
              ),
              value: content.personalized,
              onChanged: enabled
                  ? (value) => setState(() => content.personalize(value))
                  : null,
            ),
            if (content._tracking.diskError) ...[
              NChatRegistrationError(loc.trackingDiskError),
              TextButton(
                onPressed: widget.busy ? null : content._tracking.sync,
                child: Text(loc.retry),
              ),
            ] else if (content.personalized) ...[
              const SizedBox(height: AppSpacing.md),
              Text(loc.trackingGenres, style: type.bodyStrong),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final genre in {
                    ...catalog.genres.where((tag) => tag != 'Ecchi'),
                    ...selected,
                  })
                    FluentChip(
                      label: genre,
                      selected: selected.contains(genre),
                      enabled:
                          enabled &&
                          (selected.length < 24 || selected.contains(genre)),
                      onTap: () => setState(() => content.toggleGenre(genre)),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
