import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/files/media_image.dart';
import '../core/theme/app_theme.dart';
import '../state/settings_controller.dart';

class _GradientBackgroundScope extends InheritedWidget {
  const _GradientBackgroundScope({required super.child});

  @override
  bool updateShouldNotify(_GradientBackgroundScope oldWidget) => false;
}

class GradientBackground extends StatelessWidget {
  const GradientBackground({required this.child, super.key});

  final Widget child;

  static bool isPresent(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<
            _GradientBackgroundScope>() !=
        null;
  }

  @override
  Widget build(BuildContext context) {
    if (isPresent(context)) return child;

    final SettingsController settings = context.watch<SettingsController>();
    final ThemeData theme = Theme.of(context);
    final String? imagePath = settings.settings.backgroundImagePath;
    final bool hasImage = imagePath != null && imagePath.isNotEmpty;

    final Color base = theme.brightness == Brightness.dark
        ? const Color(0xFF101018)
        : theme.colorScheme.surface;
    final Color top = theme.colorScheme.primary;

    return _GradientBackgroundScope(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: base),
          if (hasImage)
            Opacity(
              opacity: settings.settings.backgroundOpacity.clamp(0.0, 1.0),
              child: Image(
                image: mediaImageProvider(imagePath),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  withOpacity(top, 0.14),
                  const Color(0x00000000),
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
