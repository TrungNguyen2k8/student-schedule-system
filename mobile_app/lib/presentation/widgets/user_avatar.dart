import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:student_schedule_app/core/theme/app_theme.dart';

class UserAvatar extends StatelessWidget {
  final String avatarUrl;
  final String displayName;
  final double radius;

  const UserAvatar({
    super.key,
    this.avatarUrl = '',
    required this.displayName,
    this.radius = 24,
  });

  static String computeInitials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    final parts =
        trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      final runes = parts.first.runes.toList();
      if (runes.isEmpty) return '?';
      return String.fromCharCode(runes.first).toUpperCase();
    }
    final first = String.fromCharCode(parts.first.runes.first);
    final last = String.fromCharCode(parts.last.runes.first);
    return '$first$last'.toUpperCase();
  }

  static const int _maxDecodedDataUrls = 8;
  static final Map<String, MemoryImage> _decodedDataUrlCache = {};

  static ImageProvider<Object>? resolveImageProvider(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('data:image/')) {
      final cached = _decodedDataUrlCache[trimmed];
      if (cached != null) return cached;
      final base64Index = trimmed.indexOf(';base64,');
      if (base64Index != -1) {
        final encoded =
            trimmed.substring(base64Index + 8).replaceAll(RegExp(r'\s+'), '');
        if (encoded.isNotEmpty) {
          try {
            final bytes = base64Decode(encoded);
            if (bytes.isNotEmpty) {
              if (_decodedDataUrlCache.length >= _maxDecodedDataUrls) {
                _decodedDataUrlCache.remove(_decodedDataUrlCache.keys.first);
              }
              final image = MemoryImage(bytes);
              _decodedDataUrlCache[trimmed] = image;
              return image;
            }
          } catch (_) {
            return null;
          }
        }
      }
      return null;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      return NetworkImage(trimmed);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final imageProvider = resolveImageProvider(avatarUrl);
    final trimmedName = displayName.trim();

    final Color bgColor;
    final Color fgColor;
    if (trimmedName.isEmpty) {
      bgColor = scheme.primaryContainer;
      fgColor = scheme.onPrimaryContainer;
    } else {
      const palette = AppTheme.coursePalette;
      bgColor = palette[trimmedName.hashCode.abs() % palette.length];
      fgColor = ThemeData.estimateBrightnessForColor(bgColor) == Brightness.dark
          ? Colors.white
          : Colors.black87;
    }

    if (imageProvider != null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: bgColor,
        foregroundColor: fgColor,
        backgroundImage: imageProvider,
        onBackgroundImageError: (_, __) {},
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: bgColor,
      foregroundColor: fgColor,
      child: Text(
        computeInitials(displayName),
        style: TextStyle(
          fontSize: radius * 0.72,
          fontWeight: FontWeight.w700,
          color: fgColor,
        ),
      ),
    );
  }
}
