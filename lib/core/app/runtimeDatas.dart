import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

const String appName = 'Nova';

//saved anilist data
UserModal? storedUserData;

//saved settings
SettingsModal? currentUserSettings;

//user prefs
UserPreferencesModal? userPreferences;

AppColors appTheme = AppColors.dark;

late String animeOnsenToken;

//low battery flag, kept updated by BatteryMonitorService
bool isLowBattery = false;
