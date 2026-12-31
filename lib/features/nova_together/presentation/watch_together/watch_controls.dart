part of 'together_stage.dart';

extension _ControlLayout on _TogetherStageState {
  Widget _button(
    Object icon,
    String label,
    VoidCallback? onPressed, {
    bool accent = false,
    bool danger = false,
  }) => AppIconButton(
    icon: icon,
    tooltip: label,
    onPressed: onPressed,
    size: 48,
    backgroundColor: danger
        ? AppColors.dark.danger
        : accent
        ? NChatTokens.accent
        : Colors.transparent,
    color: accent ? NChatTokens.onAccent : AppTokens.overlayIcon,
  );

  void _jump(int seconds) {
    final player = session.player;
    if (player != null && _host) {
      unawaited(
        session.seek(
          player.controls.snapshot.position + Duration(seconds: seconds),
        ),
      );
    }
  }

  Widget _header(CatalogSession? player, bool full, bool narrow) {
    final state = session.state;
    final waiting = state?.playing == false;
    final buffer = state?.buffering.length ?? 0;
    final subtitle = [
      if (player != null && !narrow) watchUnitLabel(l, player.unit),
      if (waiting && !call.moderator) l.ntWatchWaiting,
      if (state != null && (waiting || buffer > 0))
        buffer > 0
            ? '${l.ntWatchBuffering} · $buffer'
            : '${l.ntWatchReady} · ${state.ready.length}/${call.members.length + 1}',
    ].join(' · ');
    return ColoredBox(
      color: NChatTokens.mediaScrim,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            _button(AppIcons.arrowDown01, l.grMinimize, _minimize),
            Expanded(
              child: InkWell(
                onTap: () => session.open(context, call),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        player?.item.title ?? l.ntWatchTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppColors.dark.typography.bodyStrong,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppColors.dark.typography.caption.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (player != null && session.prepared) ...[
              if (!_cinema)
                _button(AppIcons.settings01, l.ntWatchOptions, _settings),
              _button(
                _cinema ? AppIcons.userGroup : AppIcons.film01,
                _cinema ? l.ntWatchExitCinema : l.ntWatchCinema,
                _cinemaMode,
              ),
              _button(
                full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                full ? l.ntWatchExitFullscreen : l.ntWatchFullscreen,
                player.controls.toggleFullscreen,
              ),
            ] else
              _button(AppIcons.cancel01, l.ntWatchReturn, session.leave),
          ],
        ),
      ),
    );
  }

  Widget _transport(bool narrow) => Material(
    color: NChatTokens.mediaScrim,
    borderRadius: BorderRadius.circular(NChatTokens.pillRadius),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (call.moderator) ...[
            _button(
              AppIcons.previous,
              l.ntWatchPrevious,
              _host && session.hasPrevious
                  ? () => session.stepEpisode(-1)
                  : null,
            ),
            _button(
              Icons.replay_10_rounded,
              l.ntWatchRewind,
              _host ? () => _jump(-10) : null,
            ),
            _button(
              session.state!.playing ? AppIcons.pause : AppIcons.play,
              session.state!.playing ? l.ntWatchPause : l.ntWatchPlay,
              _host ? session.toggle : null,
              accent: true,
            ),
            _button(
              Icons.forward_10_rounded,
              l.ntWatchForward,
              _host ? () => _jump(10) : null,
            ),
            _button(
              AppIcons.next,
              session.state!.queue.isEmpty ? l.ntWatchNext : l.ntWatchAdvance,
              _host && session.hasNext ? () => session.stepEpisode(1) : null,
            ),
          ] else
            _button(AppIcons.refresh, l.ntWatchSync, session.resync),
          if (!_cinema && !narrow && call.moderator && !session.state!.playing)
            _button(
              AppIcons.timer01,
              l.ntWatchCountdown,
              _host ? () => session.play(countdown: 3) : null,
            ),
        ],
      ),
    ),
  );

  Widget _rail() => SizedBox(
    height: 56,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _button(
            AppIcons.videoReplay,
            l.ntWatchTitle,
            call.ready ? () => session.open(context, call) : null,
          ),
          RoomMicrophone(
            enabled: call.ready && !call.presence.restricted && !call.deafened,
            muted: !call.mic,
            talking: call.talking,
            deafened: call.deafened,
            toggle: call.toggleMic,
            hold: call.pushToTalk,
          ),
          _button(
            call.camera ? AppIcons.video01 : AppIcons.videoOff,
            call.camera ? l.grStopVideo : l.grStartVideo,
            call.ready && !call.sharing && !call.changingVideo ? _camera : null,
          ),
          _button(AppIcons.bubbleChat, l.ntWatchChat, widget.chat),
          _button(AppIcons.userMultiple, l.grParticipants, widget.participants),
          _button(
            AppIcons.callEnd01,
            l.grLeave,
            call.lease.leave,
            danger: true,
          ),
          if (widget.invite != null)
            _button(AppIcons.link01, l.grInvite, widget.invite),
          if (call.canShare || call.sharing)
            _button(
              AppIcons.tv01,
              call.sharing ? l.grStopPresent : l.grPresent,
              call.ready && !call.changingVideo ? widget.share : null,
              accent: call.sharing,
            ),
          if (call.supportsControls)
            _button(
              AppIcons.thumbsUp,
              l.spReact,
              call.ready && !call.controlling ? _react : null,
            ),
          _button(
            _people ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            _people ? l.ntWatchHide : l.ntWatchBubbles,
            _togglePeople,
          ),
          if (session.prepared)
            _button(
              AppIcons.closedCaption,
              l.pcSubtitles,
              () => session.player!.showMenu(context, PlayerMenu.subtitles),
            ),
          _button(AppIcons.arrowLeft01, l.ntWatchReturn, session.leave),
        ],
      ),
    ),
  );
}

class _WatchProgress extends StatefulWidget {
  const _WatchProgress(this.session, {required this.enabled});
  final TogetherSession session;
  final bool enabled;
  @override
  State<_WatchProgress> createState() => _WatchProgressState();
}

class _WatchProgressState extends State<_WatchProgress> {
  double? _scrub;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.session.player!.controls.timeline,
    builder: (context, timeline, _) {
      final total = math.max(1, timeline.duration.inMilliseconds).toDouble();
      final position = (_scrub ?? timeline.position.inMilliseconds.toDouble())
          .clamp(0.0, total);
      final l = AppLocalizations.of(context);
      Widget label(Duration duration) => SizedBox(
        width: 66,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatNovaTimecode(duration),
            style: AppColors.dark.typography.caption.copyWith(
              color: Colors.white,
            ),
          ),
        ),
      );
      return SizedBox(
        height: 48,
        child: Row(
          children: [
            label(Duration(milliseconds: position.round())),
            Expanded(
              child: Semantics(
                label: widget.enabled ? l.ntWatchControls : l.ntWatchRestricted,
                child: Slider(
                  activeColor: NChatTokens.accent,
                  inactiveColor: Colors.white38,
                  value: position,
                  max: total,
                  secondaryTrackValue: timeline.buffered.inMilliseconds
                      .toDouble()
                      .clamp(position, total),
                  semanticFormatterCallback: (value) =>
                      formatNovaTimecode(Duration(milliseconds: value.round())),
                  onChanged: !widget.enabled
                      ? null
                      : (value) => setState(() => _scrub = value),
                  onChangeEnd: !widget.enabled
                      ? null
                      : (value) {
                          setState(() => _scrub = null);
                          unawaited(
                            widget.session.seek(
                              Duration(milliseconds: value.round()),
                            ),
                          );
                        },
                ),
              ),
            ),
            label(timeline.duration),
          ],
        ),
      );
    },
  );
}

class _WatchSettings extends StatelessWidget {
  const _WatchSettings(this.session, this.call);
  final TogetherSession session;
  final RoomCall call;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final player = session.player;
        if (!session.prepared || player == null) return Text(l.ntWatchLoading);
        final state = session.state!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.ntWatchLocal, style: context.appColors.typography.bodySub),
            ListTile(
              title: Text(l.ntWatchVolume),
              trailing: Text('${(session.volume * 100).round()}%'),
            ),
            Semantics(
              label: l.ntWatchVolume,
              child: Slider(
                value: session.volume,
                onChanged: session.setVolume,
              ),
            ),
            SwitchListTile.adaptive(
              title: Text(l.ntWatchDucking),
              value: session.ducking,
              onChanged: session.setDucking,
            ),
            for (final option in {
              PlayerMenu.subtitles: l.pcSubtitles,
              PlayerMenu.quality: l.pcQuality,
              if (player.audioTracks.length > 1)
                PlayerMenu.audio: l.pcAudioTracks,
              PlayerMenu.fit: l.pcFit,
            }.entries)
              AppSheetOption(
                label: option.value,
                selected: false,
                onTap: () => Navigator.pop(context, option.key),
              ),
            AppSheetOption(
              label: l.ntWatchSync,
              icon: AppIcons.refresh,
              selected: false,
              onTap: () {
                session.resync();
                Navigator.pop(context);
              },
            ),
            if (call.moderator) ...[
              const Divider(),
              Text(
                l.bcPlaybackSpeed,
                style: context.appColors.typography.bodyStrong,
              ),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final speed in const <double>[
                    .5,
                    .75,
                    1,
                    1.25,
                    1.5,
                    1.75,
                    2,
                  ])
                    ChoiceChip(
                      label: Text('$speed×'),
                      selected: state.speed == speed,
                      onSelected: session.busy
                          ? null
                          : (_) => session.command('speed', {'speed': speed}),
                    ),
                ],
              ),
              if (call.host)
                SwitchListTile.adaptive(
                  title: Text(l.ntWatchAuto),
                  value: session.automatic,
                  onChanged: session.setAutomatic,
                ),
              if (!state.playing)
                AppButton.secondary(
                  icon: AppIcons.timer01,
                  label: l.ntWatchCountdown,
                  onPressed: session.busy
                      ? null
                      : () {
                          Navigator.pop(context);
                          unawaited(session.play(countdown: 3));
                        },
                ),
            ] else
              Text(l.ntWatchRestricted),
          ],
        );
      },
    );
  }
}
