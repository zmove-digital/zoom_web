import 'package:flutter/material.dart';

import '../core/files/media_image.dart';

/// Avatar circular do usuário.
///
/// Exibe a imagem enviada por upload (data URL no web, arquivo local no app)
/// recortada no formato circular; quando não há foto, mostra a inicial do nome.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.imagePath,
    this.radius = 18,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String name;
  final String? imagePath;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  bool get hasImage =>
      imagePath != null && imagePath!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final String initial =
        (name.trim().isEmpty ? 'Z' : name.trim().substring(0, 1)).toUpperCase();
    final ImageProvider<Object>? provider =
        hasImage ? mediaImageProvider(imagePath!.trim()) : null;

    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      backgroundImage: provider,
      child: provider == null
          ? Text(
              initial,
              style: TextStyle(
                color: foregroundColor,
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );
  }
}
