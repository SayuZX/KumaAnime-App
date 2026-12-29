class KumaAnimeEnvironment {
  static const String simklClientId = String.fromEnvironment("SIMKL_CLIENT_ID");
  static const String simklClientSecret =
      String.fromEnvironment("SIMKL_CLIENT_SECRET");
  static const String commentumApiUrl =
      String.fromEnvironment("COMMENTUM_API_URL");
  static const String subIndoBaseUrl = String.fromEnvironment(
    "SUBINDO_BASE_URL",
    defaultValue: "https://otakudesu.show",
  );
  static const String tenorApiKey = String.fromEnvironment("TENOR_API_KEY");
  static const String telegramBotToken =
      String.fromEnvironment("TELEGRAM_BOT_TOKEN");
  static const String lk21BaseUrl = String.fromEnvironment(
    "LK21_BASE_URL",
    defaultValue: "https://lk21.de",
  );
  static const String pencuriBaseUrl = String.fromEnvironment(
    "PENCURI_BASE_URL",
    defaultValue: "https://ww44.pencurimovie.baby",
  );
  static const String cyberfortBaseUrl = String.fromEnvironment(
    "CYBERFORT_BASE_URL",
    defaultValue: "https://cyberfortsoftware.com",
  );
}
