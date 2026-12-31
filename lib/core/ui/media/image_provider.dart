import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

final _uploadcareId = RegExp(
  r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$',
);

ImageProvider? fluentImageProvider(String? value) {
  value = value?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('data:')) {
    try {
      return MemoryImage(base64Decode(value.split(',').last));
    } on FormatException {
      return null;
    }
  }
  if (!value.startsWith('http')) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty)
    return null;
  if (uri.host == 'ucarecdn.com' &&
      (uri.scheme != 'https' ||
          uri.pathSegments.isEmpty ||
          !_uploadcareId.hasMatch(uri.pathSegments.first)))
    return null;
  return CachedNetworkImageProvider(value);
}
