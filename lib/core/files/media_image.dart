import 'package:flutter/material.dart';

import 'media_image_io.dart' if (dart.library.html) 'media_image_web.dart';

/// Carrega uma imagem de fundo a partir de um caminho de arquivo (mobile/desktop)
/// ou de uma data URL / blob URL (web).
ImageProvider<Object> mediaImageProvider(String path) =>
    platformMediaImageProvider(path);
