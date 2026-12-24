import 'dart:io';

import 'package:flutter/material.dart';

ImageProvider<Object> platformMediaImageProvider(String path) =>
    FileImage(File(path));
