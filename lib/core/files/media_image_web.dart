import 'dart:convert';

import 'package:flutter/material.dart';

ImageProvider<Object> platformMediaImageProvider(String path) {
  if (path.startsWith('data:')) {
    final int comma = path.indexOf(',');
    if (comma > 0) {
      try {
        return MemoryImage(base64Decode(path.substring(comma + 1)));
      } catch (_) {
        return const NetworkImage('');
      }
    }
  }
  return NetworkImage(path);
}
