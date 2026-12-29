import 'dart:typed_data';

import 'package:kumaanime/core/app/logging.dart';
import 'package:photo_manager/photo_manager.dart';

class DeviceMediaService {
  DeviceMediaService._();

  static final DeviceMediaService instance = DeviceMediaService._();

  static const int pageSize = 60;
  static const int _thumbCacheLimit = 240;

  final List<AssetEntity> _assets = [];
  final Map<String, Uint8List> _thumbs = {};
  final List<String> _thumbOrder = [];

  PermissionState? _permission;
  AssetPathEntity? _album;
  int _page = 0;
  bool _exhausted = false;
  bool _loading = false;
  String? _lastError;

  List<AssetEntity> get assets => List.unmodifiable(_assets);

  bool get loading => _loading;

  bool get exhausted => _exhausted;

  String? get lastError => _lastError;

  bool get granted =>
      _permission == PermissionState.authorized ||
      _permission == PermissionState.limited;

  bool get limited => _permission == PermissionState.limited;

  bool get denied =>
      _permission == PermissionState.denied ||
      _permission == PermissionState.restricted;

  bool get asked => _permission != null;

  Future<bool> ensurePermission({bool force = false}) async {
    if (granted && !force) return true;
    final hadAccess = granted;
    try {
      _permission = await PhotoManager.requestPermissionExtend();
    } catch (err) {
      Logs.messages.log('device media permission failed: $err');
      _permission = PermissionState.denied;
    }
    if (granted) {
      _lastError = null;
      if (!hadAccess) invalidate();
    } else {
      _assets.clear();
      _album = null;
      _page = 0;
      _exhausted = true;
    }
    return granted;
  }

  void invalidate() {
    _assets.clear();
    _album = null;
    _page = 0;
    _exhausted = false;
    _lastError = null;
  }

  Future<List<AssetEntity>> refresh() async {
    if (_loading || !granted) return assets;
    _loading = true;
    try {
      final album = await _recentAlbum();
      if (album == null) {
        _album = null;
        _assets.clear();
        _page = 0;
        _exhausted = true;
        _lastError = null;
        return assets;
      }
      final batch = await album.getAssetListPaged(page: 0, size: pageSize);
      _album = album;
      _assets
        ..clear()
        ..addAll(batch);
      _page = batch.isEmpty ? 0 : 1;
      _exhausted = batch.length < pageSize;
      _lastError = null;
    } catch (err) {
      _lastError = err.toString();
      Logs.messages.log('device media refresh failed: $err');
    } finally {
      _loading = false;
    }
    return assets;
  }

  Future<List<AssetEntity>> loadMore() async {
    if (_loading || _exhausted) return assets;
    if (!granted) return assets;
    _loading = true;
    try {
      final album = _album ??= await _recentAlbum();
      if (album == null) {
        _exhausted = true;
        return assets;
      }
      final batch = await album.getAssetListPaged(page: _page, size: pageSize);
      if (batch.isEmpty) {
        _exhausted = true;
      } else {
        _page++;
        final known = _assets.map((a) => a.id).toSet();
        _assets.addAll(batch.where((a) => known.add(a.id)));
        if (batch.length < pageSize) _exhausted = true;
      }
      _lastError = null;
    } catch (err) {
      Logs.messages.log('device media page failed: $err');
      _lastError = err.toString();
      _exhausted = true;
    } finally {
      _loading = false;
    }
    return assets;
  }

  Future<AssetPathEntity?> _recentAlbum() async {
    final albums = await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: RequestType.common,
      filterOption: FilterOptionGroup(
        imageOption: const FilterOption(needTitle: true),
        videoOption: const FilterOption(needTitle: true),
        orders: const [
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );
    return albums.isEmpty ? null : albums.first;
  }

  Uint8List? cachedThumb(String id) => _thumbs[id];

  Future<Uint8List?> thumb(AssetEntity asset, {int size = 240}) async {
    final cached = _thumbs[asset.id];
    if (cached != null) return cached;
    try {
      final data = await asset.thumbnailDataWithSize(
        ThumbnailSize.square(size),
        quality: 80,
      );
      if (data == null) return null;
      _thumbs[asset.id] = data;
      _thumbOrder.add(asset.id);
      while (_thumbOrder.length > _thumbCacheLimit) {
        _thumbs.remove(_thumbOrder.removeAt(0));
      }
      return data;
    } catch (err) {
      Logs.messages.log('device media thumb failed: $err');
      return null;
    }
  }

  Future<String?> pathOf(AssetEntity asset) async {
    try {
      final file = asset.type == AssetType.video
          ? await asset.originFile
          : await asset.file;
      return file?.path;
    } catch (err) {
      Logs.messages.log('device media file failed: $err');
      return null;
    }
  }

  Future<void> presentLimitedPicker() async {
    try {
      await PhotoManager.presentLimited();
      invalidate();
      await loadMore();
    } catch (err) {
      Logs.messages.log('device media limited picker failed: $err');
    }
  }

  Future<void> openSettings() => PhotoManager.openSetting();
}
