enum UpdateStatus {
  current,
  available,
  checking,
  queued,
  downloading,
  paused,
  verifying,
  installing,
  restartRequired,
  success,
  failed,
  incompatible,
}

class ModuleState {
  const ModuleState({
    required this.id,
    this.installedVersion,
    this.latestVersion,
    this.minAppVersion,
    this.releaseDate,
    this.notes = '',
    this.mandatoryReason,
    this.required = false,
    this.installedSize = 0,
    this.downloadSize = 0,
    this.fullSize = 0,
    this.patchCount = 0,
    this.apkArchitecture,
    this.androidVersionCode,
    this.patchStage,
    this.progress = 0,
    this.bytesPerSecond = 0,
    this.remaining,
    this.status = UpdateStatus.current,
    this.canRollback = false,
    this.error,
    this.checksums = const {},
    this.dependencies = const {},
    this.maxAppVersion,
  });

  final String id, notes;
  final String? installedVersion,
      latestVersion,
      minAppVersion,
      maxAppVersion,
      mandatoryReason,
      error;
  final DateTime? releaseDate;
  final bool required, canRollback;
  final int installedSize, downloadSize, fullSize, patchCount;
  bool get fullApkOnly => id == 'core' && fullSize > 0 && patchCount == 0;
  final String? apkArchitecture, androidVersionCode;
  final String? patchStage;
  final double progress, bytesPerSecond;
  final Duration? remaining;
  final UpdateStatus status;
  final Map<String, String> checksums, dependencies;
}

class UpdateRecord {
  const UpdateRecord({
    required this.id,
    required this.version,
    required this.date,
    this.status = UpdateStatus.success,
    this.notes = '',
  });
  final String id, version, notes;
  final DateTime date;
  final UpdateStatus status;

  Map<String, dynamic> toJson() => {
    'id': id,
    'version': version,
    'date': date.toIso8601String(),
    'status': status.name,
    'notes': notes,
  };
  factory UpdateRecord.fromJson(Map data) => UpdateRecord(
    id: data['id'],
    version: data['version'],
    date: DateTime.parse(data['date']),
    status: UpdateStatus.values.byName(data['status']),
    notes: data['notes'],
  );
}

class UpdatePreferences {
  const UpdatePreferences({
    this.autoCheck = true,
    this.autoDownload = false,
    this.autoOptional = false,
    this.wifiOnly = true,
    bool? mobileData,
    this.chargingOnly = false,
    this.background = true,
    this.notifications = true,
    this.channel = 'stable',
    this.quality = 'standard',
  }) : mobileData = mobileData ?? !wifiOnly;

  final bool autoCheck,
      autoDownload,
      autoOptional,
      wifiOnly,
      mobileData,
      chargingOnly,
      background,
      notifications;
  final String channel, quality;

  UpdatePreferences copyWith({
    bool? autoCheck,
    bool? autoDownload,
    bool? autoOptional,
    bool? wifiOnly,
    bool? mobileData,
    bool? chargingOnly,
    bool? background,
    bool? notifications,
    String? channel,
    String? quality,
  }) => UpdatePreferences(
    autoCheck: autoCheck ?? this.autoCheck,
    autoDownload: autoDownload ?? this.autoDownload,
    autoOptional: autoOptional ?? this.autoOptional,
    wifiOnly: wifiOnly ?? (mobileData == null ? this.wifiOnly : !mobileData),
    chargingOnly: chargingOnly ?? this.chargingOnly,
    background: background ?? this.background,
    notifications: notifications ?? this.notifications,
    channel: channel ?? this.channel,
    quality: quality ?? this.quality,
  );

  Map<String, dynamic> toJson() => {
    'autoCheck': autoCheck,
    'autoDownload': autoDownload,
    'autoOptional': autoOptional,
    'wifiOnly': wifiOnly,
    'chargingOnly': chargingOnly,
    'background': background,
    'notifications': notifications,
    'channel': channel,
    'quality': quality,
  };

  factory UpdatePreferences.fromJson(Map data) =>
      const UpdatePreferences().copyWith(
        autoCheck: data['autoCheck'],
        autoDownload: data['autoDownload'],
        autoOptional: data['autoOptional'],
        wifiOnly: data['wifiOnly'],
        chargingOnly: data['chargingOnly'],
        background: data['background'],
        notifications: data['notifications'],
        channel: data['channel'],
        quality: data['quality'],
      );
}

class UpdateFailure implements Exception {
  const UpdateFailure(this.code);
  final String code;
  @override
  String toString() => 'Nova update: $code';
}
