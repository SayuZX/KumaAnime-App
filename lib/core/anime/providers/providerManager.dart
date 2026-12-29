import 'dart:convert';

import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/core/data/providers.dart';
import 'package:http/http.dart';

class ProviderManager {
  static const String _fileBaseUrl = "https://raw.githubusercontent.com/frostnova721/provins/master/lib/providers/";

  static const String _indexUrl = "https://raw.githubusercontent.com/frostnova721/provins/master/index.json";

  final _providersPreferences = ProvidersPreferences();

  /// Get the saved(Installed) provider's code.
  Future<String?> getSavedProviderCode(String providerIdentifier) async {
    return (await _providersPreferences.getProvider(providerIdentifier))?.code;
  }

  /// Get the list of all saved providers.
  Future<List<ProviderDetails>> getSavedProviders() async {
    return await _providersPreferences.listAllProviders();
  }

  /// Save/Install a provider.
  Future<void> saveProvider(ProviderDetails provider) async {
    return await _providersPreferences.saveProvider(provider);
  }

  /// Remove/Uninstall a provider.
  Future<void> removeProvider(ProviderDetails provider) async {
    return await _providersPreferences.removeProvider(provider.identifier);
  }

  /// Fetch the code for the provider from the repo.
  Future<String?> fetchProviderCode(String providerIdentifier) async {
    final url = _fileBaseUrl + "$providerIdentifier/$providerIdentifier.dart";
    final res = await get(Uri.parse(url));
    return res.statusCode == 200 ? res.body : null;
  }

  Future<List<ProviderDetails>> fetchProvidersRepo() async {
    final response = await get(Uri.parse(_indexUrl));
    final entries = jsonDecode(response.body) as List<dynamic>;
    return [
      for (final entry in entries)
        ProviderDetails.fromMap(entry as Map<String, dynamic>),
    ];
  }
}
