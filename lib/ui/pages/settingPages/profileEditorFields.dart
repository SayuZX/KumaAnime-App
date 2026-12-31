part of 'editProfile.dart';

extension _ProfileEditorFields on _EditProfilePageState {
  static const _countries = {
    'ID': 'Indonesia',
    'MY': 'Malaysia',
    'SG': 'Singapore',
    'JP': 'Japan',
    'US': 'United States',
    'GB': 'United Kingdom',
    'DE': 'Germany',
    'FR': 'France',
    'IN': 'India',
    'PH': 'Philippines',
    'VN': 'Vietnam',
    'TH': 'Thailand',
    'BR': 'Brazil',
    'Other': 'Other',
  };

  void _textChanged(TextEditingController field, {bool controls = false}) {
    final value = field.text.trim();
    if (field == _name) {
      _draft.displayName = DisplayNamePolicy.sanitize(value);
    } else if (field == _username) {
      _draft.username = UsernamePolicy.normalize(value);
      _rename = value.toLowerCase() != _original.username.trim().toLowerCase();
      if (_draft.username != _takenHandle) _takenHandle = null;
    } else if (field == _bio) {
      _draft.bio = value;
    } else if (field == _status) {
      _draft.customStatus = value;
    } else if (field == _pronouns) {
      _draft.pronouns = value;
    } else {
      _draft.socialLinks = [
        for (final link in _links)
          if (link.text.trim() case final text when text.isNotEmpty) text,
      ];
    }
    _refresh(controls: controls);
  }

  String _cooldown(AppLocalizations loc) {
    final days = _social.usernameCooldownDaysLeft;
    return days <= 1
        ? loc.ncUsernameCooldownSoon
        : loc.ncUsernameCooldown(days);
  }

  void _validate(AppLocalizations loc) {
    _errors.clear();
    final name = DisplayNamePolicy.validate(_name.text);
    if (!name.ok) {
      _errors[_name] = switch (name.issue) {
        DisplayNameIssue.empty ||
        DisplayNameIssue.tooShort => loc.epDisplayNameEmpty,
        DisplayNameIssue.tooLong => loc.epDisplayNameTooLong,
        DisplayNameIssue.inappropriate => loc.epDisplayNameInappropriate,
        _ => loc.epDisplayNameInvalid,
      };
    }
    if (_rename) {
      final check = UsernamePolicy.validateFormat(_draft.username);
      if (_draft.username == _takenHandle) {
        _errors[_username] = loc.usernameTaken;
      } else if (_original.username.isNotEmpty && !_social.canChangeUsername) {
        _errors[_username] = _cooldown(loc);
      } else if (!check.ok ||
          _username.text.trim().toLowerCase() != _draft.username) {
        _errors[_username] = switch (check.issue) {
          UsernameIssue.tooLong => loc.usernameTooLong,
          UsernameIssue.empty || UsernameIssue.tooShort => loc.usernameTooShort,
          UsernameIssue.reserved => loc.usernameReserved,
          UsernameIssue.inappropriate => loc.usernameInappropriate,
          _ => loc.usernameInvalidChars,
        };
      }
    }
    for (final (field, limit) in [
      (_status, 120),
      (_bio, 500),
      (_pronouns, 20),
    ]) {
      if (field.text.trim().runes.length > limit)
        _errors[field] = loc.epTextTooLong;
    }
    final seen = <Uri>{};
    for (final link in _links) {
      final value = link.text.trim();
      if (value.isEmpty) continue;
      final uri = ProfileLinks.parse(value);
      if (uri == null) {
        _errors[link] = loc.epLinkInvalid;
      } else if (!seen.add(uri.path.isEmpty ? uri.replace(path: '/') : uri)) {
        _errors[link] = loc.epLinkDuplicate;
      }
    }
  }

  void _showError(TextEditingController field) {
    _switch(_links.contains(field) ? _Section.privacy : _Section.identity);
    AppNotification.warning(_errors[field]!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _focus[field];
      node?.requestFocus();
      if (node?.context case final ctx?)
        Scrollable.ensureVisible(ctx, alignment: .35);
    });
  }

  Widget _field(
    TextEditingController controller,
    String label,
    int limit, {
    String? hint,
    int lines = 1,
    bool enabled = true,
    TextInputType? type,
  }) {
    return AppTextField(
      controller: controller,
      label: label,
      hint: hint ?? label,
      maxLength: limit,
      maxLines: lines,
      keyboardType: type ?? (lines > 1 ? TextInputType.multiline : null),
      textInputAction: lines > 1
          ? TextInputAction.newline
          : TextInputAction.next,
      errorText: _errors[controller],
      focusNode: _focus.putIfAbsent(controller, FocusNode.new),
      onChanged: (_) => _textChanged(controller),
      enabled: enabled,
    );
  }

  Widget _identity(BuildContext context, AppLocalizations loc) {
    final canRename = _original.username.isEmpty || _social.canChangeUsername;
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            FluentTile(
              icon: AppIcons.sparkles,
              iconColor: colors.accent,
              title: loc.epAvatarDecoration,
              description: [
                loc.epAvatarStyle,
                loc.epProfileEffect,
                loc.epNameplate,
              ].join(' · '),
              enabled: !_busy,
              onTap: () => _choose(DecorationSlot.avatar),
              trailing: AppIcon(NovaIcons.chevronRight, color: colors.textSub),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSurface(
          padding: AppSpacing.cardInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_name, loc.epDisplayName, DisplayNamePolicy.maxLength),
              const SizedBox(height: AppSpacing.md),
              _field(
                _username,
                loc.epUsername,
                UsernamePolicy.maxLength,
                enabled: canRename,
                type: TextInputType.emailAddress,
              ),
              if (!canRename)
                Text(_cooldown(loc), style: colors.typography.caption),
              const SizedBox(height: AppSpacing.md),
              _field(_status, loc.epStatus, 120, hint: loc.epAddStatus),
              const SizedBox(height: AppSpacing.md),
              _field(_bio, loc.epBio, 500, lines: 3, hint: loc.epAboutMe),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _bio,
                builder: (_, value, _) => Text(
                  '${value.text.runes.length} / 500',
                  textAlign: TextAlign.end,
                  style: colors.typography.caption,
                ),
              ),
              _field(_pronouns, loc.epPronouns, 20),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            FluentNavTile(
              icon: AppIcons.globe,
              title: loc.epCountry,
              description: _draft.country.isEmpty
                  ? loc.epDefault
                  : _countries[_draft.country] ?? _draft.country,
              onTap: () async {
                final selected = await AppBottomSheet.choose<String>(
                  context,
                  title: loc.epCountry,
                  choices: {'': loc.epDefault, ..._countries},
                  selected: _draft.country,
                );
                if (selected == null || !_current) return;
                _draft.country = selected;
                _refresh();
              },
            ),
            const BadgeCollectionTile(),
            FluentSwitchTile(
              icon: AppIcons.mailAtSign01,
              title: loc.epLegacyUsername,
              description: loc.epLegacyUsernameDesc,
              value: _draft.legacyUsername,
              onChanged: (value) {
                _draft.legacyUsername = value;
                _refresh();
              },
            ),
          ],
        ),
      ],
    );
  }

  static final _accents = <Color?>[null, ...Colors.primaries.take(12)];

  Widget _appearance(BuildContext context, AppLocalizations loc) {
    final colors = context.appColors;
    final themes = [
      loc.epDefault,
      loc.ncThemeColorBlue,
      loc.ncThemeColorPurple,
      loc.ncThemeColorRose,
      loc.ncThemeColorAmber,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentTileGroup(
          margin: EdgeInsets.zero,
          dividerIndent: AppSpacing.lg + AppSpacing.buttonCompact + AppSpacing.md,
          children: [
            _slot(
              DecorationSlot.avatar,
              loc.epAvatarStyle,
              AppIcons.userCircle,
              loc,
            ),
            _slot(
              DecorationSlot.effect,
              loc.epProfileEffect,
              AppIcons.sparkles,
              loc,
            ),
            _slot(
              DecorationSlot.nameplate,
              loc.epNameplate,
              AppIcons.creditCard,
              loc,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            FluentNavTile(
              title: loc.profileBannerLabel,
              icon: AppIcons.image01,
              description: _draft.banner.isNotEmpty
                  ? loc.customBannerLabel
                  : loc.bannerPalette(NovaBannerGenerator.palette(
                      NovaBannerGenerator.resolve(_uid!, _draft.bannerSeed),
                    )),
              onTap: _editBanner,
            ),
            const BadgeCollectionTile(),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSurface(
          padding: AppSpacing.cardInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppIcon(AppIcons.paintBoard, color: colors.textSub),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: Text(loc.epProfileTheme, style: colors.typography.bodyStrong)),
                  AppIconButton(
                    icon: AppIcons.refresh,
                    tooltip: loc.ncResetDefault,
                    onPressed: () {
                      _draft.themeId = 1;
                      _draft.accentColor = null;
                      _draft.fontStyle = '';
                      _draft.displayNameStyle = '';
                      _refresh();
                    },
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (var i = 0; i < themes.length; i++)
                    _swatch(
                      context,
                      themes[i],
                      profileThemeColor(context, i + 1),
                      _draft.themeId == i + 1,
                      () {
                        _draft.themeId = i + 1;
                        _refresh();
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(loc.apAccentColor, style: colors.typography.bodyStrong),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final color in _accents)
                    _swatch(
                      context,
                      color == null
                          ? loc.epDefault
                          : '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                      color,
                      color?.toARGB32() == _draft.accentColor,
                      () {
                        _draft.accentColor = color?.toARGB32();
                        _refresh();
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _style(
                loc,
                loc.epFontStyle,
                const ['', 'serif', 'mono'],
                _draft.fontStyle,
                (value) => _draft.fontStyle = value,
              ),
              const SizedBox(height: AppSpacing.md),
              _style(
                loc,
                loc.epNameStyle,
                const ['', 'bold', 'gradient'],
                _draft.displayNameStyle,
                (value) => _draft.displayNameStyle = value,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            ProfileEffectSettingsTile(
              profile: _draft,
              selection: _selected,
              enabled: !_busy,
              onChanged: (settings) {
                if (!_current) return;
                _draft.profileEffect = settings;
                _refresh();
                _replayPreview();
              },
            ),
            FluentNavTile(
              title: loc.decorationPreferences,
              icon: NovaIcons.settings,
              onTap: () => Navigator.of(context).push<void>(
                customizationRoute(DecorationSettings(
                  imageUrl: _draft.avatar,
                  name: _draft.resolvedName,
                  previewId: _selected(DecorationSlot.avatar),
                )),
              ),
            ),
            if (FeatureFlags.avatarCosmeticsEnabled) ...[
              _legacySlot(
                loc.epProfileFrame,
                _draft.frame,
                legacy.profileFrames,
                CosmeticPickerKind.frame,
              ),
              _legacySlot(
                loc.epServerTag,
                _draft.serverTag,
                legacy.serverTags,
                CosmeticPickerKind.tag,
              ),
            ],
          ],
        ),
        if (DecorationSlot.values.any((slot) => _selected(slot) != 'none'))
          AppButton.subtleDanger(
            label: '${loc.epDecorations} · ${loc.ncResetDefault}',
            icon: AppIcons.refresh,
            expand: true,
            onPressed: _busy || _cosmetics.saving || !_cosmetics.canApply('none')
                ? null
                : _resetDecorations,
          ),
      ],
    );
  }

  Widget _style(
    AppLocalizations loc,
    String label,
    List<String> styles,
    String selected,
    ValueChanged<String> onSelect,
  ) {
    return AppFieldLabel(
      label: label,
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final style in styles)
            FluentChip(
              label: switch (style) {
                '' => loc.epDefault,
                'bold' => loc.msgFormatBold,
                'gradient' => loc.naGradient,
                'mono' => loc.msgFormatMonospace,
                'serif' => 'Serif',
                _ => style,
              },
              selected: style == selected,
              onTap: () {
                onSelect(style);
                _refresh();
              },
            ),
        ],
      ),
    );
  }

  Widget _swatch(
    BuildContext context,
    String label,
    Color? color,
    bool selected,
    VoidCallback onTap,
  ) {
    final colors = context.appColors;
    return Semantics(
      selected: selected,
      child: IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color ?? colors.layerAlt,
            border: Border.all(
              color: selected ? colors.text : colors.stroke,
              width: selected ? 2 : 1,
            ),
          ),
          child: color == null || selected
              ? AppIcon(
                  color == null ? AppIcons.cancel01 : AppIcons.tick02,
                  size: AppIconSize.sm,
                  color: color == null
                      ? colors.textSub
                      : AppColors.foreground(color),
                )
              : null,
        ),
      ),
    );
  }

  Widget _slot(
    DecorationSlot slot,
    String title,
    Object icon,
    AppLocalizations loc,
  ) {
    final id = _selected(slot);
    final item = _cosmetics.productFor(slot, id);
    final colors = context.appColors;
    final color = switch (slot) {
      DecorationSlot.avatar => colors.sky,
      DecorationSlot.effect => colors.iris,
      DecorationSlot.nameplate => colors.peach,
    };
    return FluentTile(
      leading: SizedBox.square(
        dimension: AppSpacing.buttonCompact,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.tint(color),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Center(child: AppIcon(icon, color: color)),
        ),
      ),
      title: title,
      description: id == 'none' ? loc.epDefault : item?.title ??
          (_cosmetics.loading ? loc.ncCheckingEllipsis : loc.plUnavailable),
      trailing: const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
      enabled: !_busy,
      onTap: () => _choose(slot),
    );
  }

  Widget _legacySlot(
    String title,
    String id,
    List<legacy.CosmeticItem> items,
    CosmeticPickerKind kind,
  ) {
    return FluentNavTile(
      icon: AppIcons.layers01,
      title: title,
      description: legacy.cosmeticById(items, id).name,
      onTap: () async {
        final selected = await showCosmeticPicker(
          context,
          title: title,
          items: items,
          selectedId: id,
          kind: kind,
        );
        if (selected == null || !_current) return;
        if (kind == CosmeticPickerKind.frame) {
          _draft.frame = selected;
        } else {
          _draft.serverTag = selected;
        }
        _refresh();
      },
    );
  }

  Widget _privacy(BuildContext context, AppLocalizations loc) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSurface(
          padding: AppSpacing.cardInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final connection in _connections)
                if (!_removedConnections.contains(connection))
                  FluentTile(
                    icon: connection.verified
                        ? AppIcons.checkmarkBadge01
                        : AppIcons.link02,
                    title: connection.label.isEmpty
                        ? connection.type
                        : connection.label,
                    description: connection.type,
                    trailing: AppIconButton(
                      icon: AppIcons.delete02,
                      tooltip: loc.friendsRemove,
                      onPressed: () {
                        _removedConnections.add(connection);
                        _refresh();
                      },
                    ),
                  ),
              Text(loc.aiSectionSocial, style: colors.typography.bodyStrong),
              Text(loc.epLinkHint, style: colors.typography.caption),
              for (var i = 0; i < _linkCount; i++)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: _field(
                          _links[i],
                          '${loc.aiSectionSocial} ${i + 1}',
                          ProfileLinks.maxLength,
                          hint: 'https://',
                          type: TextInputType.url,
                        ),
                      ),
                      AppIconButton(
                        icon: AppIcons.delete02,
                        tooltip: loc.friendsRemove,
                        onPressed: () {
                          for (var j = i; j < _links.length - 1; j++) {
                            _links[j].text = _links[j + 1].text;
                          }
                          _links.last.clear();
                          _errors.removeWhere(
                            (controller, _) => _links.contains(controller),
                          );
                          if (_linkCount > 1) _linkCount--;
                          _textChanged(_links[i], controls: true);
                        },
                      ),
                    ],
                  ),
                ),
              if (_linkCount < _links.length)
                AppButton.subtle(
                  label: loc.epAddLink,
                  icon: AppIcons.add01,
                  onPressed: () {
                    _linkCount++;
                    _refresh();
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted)
                        _focus[_links[_linkCount - 1]]?.requestFocus();
                    });
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            FluentSwitchTile(
              icon: AppIcons.link02,
              title: loc.epShowLinks,
              value: _draft.showSocialLinks,
              onChanged: (show) {
                _draft.showSocialLinks = show;
                _refresh();
              },
            ),
            if (_social.memberUid != null)
              FluentSwitchTile(
                icon: AppIcons.tv01,
                title: loc.spShareActivity,
                value: _draft.shareActivity,
                onChanged: (value) {
                  _draft.shareActivity = value;
                  _refresh();
                },
              ),
            FluentSwitchTile(
              icon: AppIcons.bubbleChat,
              title: loc.epShowStatus,
              value: _draft.showStatus,
              onChanged: (show) {
                _draft.showStatus = show;
                _refresh();
              },
            ),
          ],
        ),
        Padding(
          padding: AppSpacing.cardInsets,
          child: Text(loc.epPrivateHint, style: colors.typography.caption),
        ),
      ],
    );
  }
}
