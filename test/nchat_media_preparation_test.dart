import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/file_open.dart';
import 'package:kumaanime/features/nchat/media/editor/review_item.dart';
import 'package:kumaanime/features/nchat/media/editor/video_edit.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _ReviewPaths extends PathProviderPlatform {
  _ReviewPaths(this.directory);
  final Directory directory;
  @override
  Future<String?> getTemporaryPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory staging;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('nchat-codec-');
    staging = Directory('${root.path}/stage');
  });
  tearDown(() => root.delete(recursive: true));

  const photo = ChatMessage(id: 'picture', senderId: 'sender', type: MessageType.image);
  Future<File> prep(File source, Map<String, dynamic> metadata, {bool original = false, ChatMessage message = photo, bool Function()? active}) =>
    MediaPreparation.prepare(source, staging, message, original: original, room: 'room', metadata: metadata, active: active ?? () => true);

  test('standard and HD use the encoded dimensions and preserve portrait proportions; original remains byte-identical', () async {
    final frame = image.Image(width: 360, height: 1440);
    image.fill(frame, color: image.ColorRgb8(192, 23, 48));
    final bytes = image.encodePng(frame);
    final source = await File('${root.path}/camera.bin').writeAsBytes(bytes);
    final metadata = <String, dynamic>{'mediaQuality': 'standard', 'albumId': 'a', 'width': 99};
    final preview = await MediaPreparation.previewMetadata(source, photo.type);
    expect(preview, {'width': frame.width, 'height': frame.height});
    final sd = await prep(source, metadata);
    expect(sd.parent.path, staging.path);
    expect(metadata, containsPair('fileSize', await sd.length()));
    expect(metadata, containsPair('mime', 'image/jpeg'));
    expect(metadata, containsPair('fileName', 'camera.jpg'));
    expect(metadata['albumId'], 'a');
    final decoded = image.decodeJpg(await sd.readAsBytes())!;
    expect([metadata['width'], metadata['height']], [decoded.width, decoded.height]);
    expect(decoded.width / decoded.height, closeTo(.25, .001));
    expect(decoded.height, lessThan(frame.height));
    expect(decoded.getPixel(0, 0).r, closeTo(192, 3));
    final hd = <String, dynamic>{'mediaQuality': 'hd'};
    final large = image.decodeJpg(await (await prep(source, hd)).readAsBytes())!;
    expect(large.height, greaterThan(decoded.height));
    expect(large.height, lessThanOrEqualTo(frame.height));
    expect(large.width / large.height, closeTo(.25, .001));
    final original = await prep(source, metadata, original: true);
    expect(original.path, source.path);
    expect(await original.readAsBytes(), bytes);
    expect(metadata['mediaQuality'], 'original');
    expect(metadata['mime'], 'image/png');
    expect(metadata['width'], frame.width);
    expect(metadata['height'], frame.height);
    expect(metadata['fileSize'], bytes.length);
  });

  test('a preview strips camera metadata and never upscales a small source', () async {
    final frame = image.Image(width: 120, height: 60);
    frame.exif.imageIfd.make = 'Private camera';
    final source = await File('${root.path}/source.jpg').writeAsBytes(image.encodeJpg(frame));
    final small = await MediaPreparation.thumbnail(source, photo, 60);
    final decoded = image.decodeJpg(small!)!;
    expect([decoded.width, decoded.height], [60, 30]);
    expect(decoded.exif.imageIfd.make, isNull);
    final preview = await MediaPreparation.thumbnail(source, photo, 480);
    expect(image.decodeJpg(preview!)!.width, frame.width);
    expect(image.decodeJpgExif(await source.readAsBytes())!.imageIfd.make, 'Private camera');
  });

  test('animated files retain their frames and extension even when picked as a photo', () async {
    final frame = image.Image(width: 20, height: 12);
    image.fill(frame.addFrame(), color: image.ColorRgb8(250, 30, 10));
    final bytes = image.encodeGif(frame);
    final source = await File('${root.path}/picked.jpg').writeAsBytes(bytes);
    final values = <String, dynamic>{};
    expect((await prep(source, values)).path, source.path);
    expect(values['mime'], 'image/gif');
    expect(values['fileName'], 'picked.gif');
    expect(image.decodeGif(await source.readAsBytes())!.numFrames, 2);
  });

  test('cancellation during image processing does not expose a derivative or publish partial metadata', () async {
    final frame = image.Image(width: 24, height: 48);
    final source = await File('${root.path}/picked.png').writeAsBytes(image.encodePng(frame));
    final metadata = <String, dynamic>{'albumId': 'album'};
    await expectLater(prep(source, metadata, active: () => !staging.existsSync()),
      throwsA(isA<NovaMemberException>().having((e) => e.code, 'code', 'cancelled')));
    expect(metadata, {'albumId': 'album'});
    expect(await source.exists(), isTrue);
    expect(await staging.list().isEmpty, isTrue);
  });

  test('opaque document source uses original filename, payload size and MIME; preflight refuses a spoofed or executable target', () async {
    const message = ChatMessage(id: 'doc', senderId: 'sender', type: MessageType.file,
      extras: {'fileName': '../meeting notes.txt', 'fileSize': 1});
    final source = await File('${root.path}/outbox').writeAsString('Notes for Friday');
    final values = <String, dynamic>{};
    expect((await prep(source, values, message: message)).path, source.path);
    expect(values['fileName'], 'meeting notes.txt');
    expect(values['fileSize'], await source.length());
    expect(values['mime'], 'text/plain');
    final safe = await source.copy('${root.path}/asset.txt');
    expect((await inspectAttachment(safe, 'txt'))?.preview, 'Notes for Friday');
    final fake = await source.copy('${root.path}/asset.pdf');
    expect(await inspectAttachment(fake, 'pdf'), isNull);
    final executable = await source.copy('${root.path}/asset.exe');
    expect(await inspectAttachment(executable, 'txt'), isNull);
    expect(await inspectAttachment(executable, 'exe'), isNull);
    final link = await Link('${root.path}/link.txt').create(safe.path);
    expect(await inspectAttachment(File(link.path), 'txt'), isNull);
  });

  test('reviewed HD bytes survive the outbox copy without a second JPEG encode', () async {
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _ReviewPaths(root);
    addTearDown(() => PathProviderPlatform.instance = paths);
    final pixels = image.Image(width: 36, height: 48);
    for (final pixel in pixels) {
      pixel.setRgb(pixel.x * 7, pixel.y * 5, (pixel.x * pixel.y) % 255);
    }
    final bytes = image.encodePng(pixels);
    final original = await File('${root.path}/kuma_edit_999.png').writeAsBytes(bytes);
    final item = ReviewItem(original.path, ChatMediaKind.image);
    await item.preparePreview(owner: photo.senderId, room: 'room', quality: 'hd', active: () => true);
    final edits = <String, Map<String, dynamic>>{};
    final preview = File(item.take(edits));
    final expected = await preview.readAsBytes();
    final outbox = await preview.copy('${root.path}/attachment');
    await releaseReviewFile(preview.path);
    expect(await preview.parent.exists(), isFalse);
    await releaseReviewFile(original.path);
    expect(await original.readAsBytes(), bytes);
    final metadata = edits[preview.path]!;
    final output = await prep(outbox, metadata, message: ChatMessage(
      id: photo.id, type: photo.type, senderId: photo.senderId, extras: metadata,
    ));
    expect(await output.readAsBytes(), expected);
    expect(metadata['fileName'], 'kuma_edit_999.jpg');
    expect(metadata['mediaQuality'], 'hd');
    expect(metadata.containsKey('mediaPrepared'), isFalse);
    expect(await staging.exists(), isFalse);
  });

  test('a cancelled review removes its private derivatives but never the picked file', () async {
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _ReviewPaths(root);
    addTearDown(() => PathProviderPlatform.instance = paths);
    final bytes = image.encodePng(image.Image(width: 28, height: 64));
    final file = await File('${root.path}/source.png').writeAsBytes(bytes);
    final item = ReviewItem(file.path, ChatMediaKind.image);
    await expectLater(item.preparePreview(owner: 'sender', room: 'room',
      quality: 'standard', active: () => false), throwsA(isA<NovaMemberException>()));
    expect(await root.list().map((entry) => entry.path).toList(), [file.path]);
    expect(await file.readAsBytes(), bytes);
  });

  test('reviewed mute and trim survive staging with an exclusive end and fractional tail', () {
    final item = ReviewItem('camera.mov', ChatMediaKind.video)
      ..clip = const VideoEdit(start: 3, end: 8, muted: true);
    final edits = <String, Map<String, dynamic>>{};
    final key = item.take(edits);
    final pending = ChatMessage(id: 'clip', senderId: 'sender', type: MessageType.video,
        extras: edits[key]!);
    final restored = VideoEdit.read(ChatMessage.fromMap(pending.toMap(), pending.id).extras);
    expect(restored.durationMs(12028), 5000);
    expect(restored.start, 3);
    expect(restored.muted, isTrue);
    expect(const VideoEdit(start: 3).durationMs(12028), 9028);
    expect(() => restored.durationMs(7800), throwsFormatException);
    expect(() => VideoEdit.read({'videoStart': 6, 'videoEnd': 4}), throwsFormatException);
  });

  test('inconsistent pending edits never publish untrimmed source bytes', () async {
    final file = await File('${root.path}/source.mov').writeAsString('original');
    const movie = ChatMessage(id: 'video', senderId: 'sender', type: MessageType.video);
    for (final options in [
      {'mediaQuality': 'original', 'videoMuted': true},
      {'mediaPrepared': true, 'videoStart': 4},
      {'mediaQuality': 'hd', 'videoEnd': -1},
    ]) {
      await expectLater(prep(file, Map<String, dynamic>.from(options), message: movie), throwsFormatException);
    }
    expect(await file.readAsString(), 'original');
  });

  test('a linked staging target cannot replace the source', () async {
    final bytes = image.encodePng(image.Image(width: 80, height: 48));
    final file = await File('${root.path}/image.png').writeAsBytes(bytes);
    await staging.create();
    await Link('${staging.path}/photo.jpg').create(file.path);
    await expectLater(prep(file, {'mediaQuality': 'hd'}), throwsFormatException);
    expect(await file.readAsBytes(), bytes);
  });

  test('invalid photo bytes never produce a trusted preview', () async {
    final file = await File('${root.path}/invalid.jpg').writeAsBytes([1,2,3]);
    expect(await MediaPreparation.previewMetadata(file, photo.type), isEmpty);
    expect(await MediaPreparation.thumbnail(file, photo, 320), isNull);
    await expectLater(prep(file, {}), throwsA(isA<Exception>()));
  });
}
