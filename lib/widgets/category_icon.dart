import 'package:flutter/material.dart';

import '../data/models/category.dart';

/// Exibe a figurinha escolhida para a categoria ou, na ausência dela, o ícone.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(
    this.category, {
    this.size = 20,
    this.color,
    super.key,
  });

  final Category? category;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final String sticker = category?.sticker.trim() ?? '';
    if (sticker.isNotEmpty) {
      return Text(
        sticker,
        style: TextStyle(fontSize: size),
        textAlign: TextAlign.center,
      );
    }
    return Icon(
      category?.icon ?? Icons.help_outline,
      size: size,
      color: color ?? category?.color,
    );
  }
}
