import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

ImageProvider? fluentImageProvider(String? value) {
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('https://ucarecdn.com/')) return null;
  if (value.startsWith('data:')) {
    try {
      return MemoryImage(base64Decode(value.split(',').last));
    } on FormatException {
      return null;
    }
  }
  if (value.startsWith('http')) return CachedNetworkImageProvider(value);
  return null;
}
