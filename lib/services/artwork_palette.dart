import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Primary and secondary colors extracted from album artwork.
class ArtworkColors {
  final Color primary;
  final Color secondary;

  const ArtworkColors({
    required this.primary,
    required this.secondary,
  });

  static const ArtworkColors defaultTheme = ArtworkColors(
    primary: Color(0xFF667EEA),
    secondary: Color(0xFF764BA2),
  );
}

/// Extracts dominant vibrant colors from network artwork with zero external packages.
class ArtworkPaletteService {
  static final Map<String, ArtworkColors> _cache = {};

  static Future<ArtworkColors> extractFromUrl(String imageUrl, {ImageProvider? provider}) async {
    if (imageUrl.isEmpty) {
      return ArtworkColors.defaultTheme;
    }
    final cached = _cache[imageUrl];
    if (cached != null) return cached;

    try {
      final image = await _loadUiImage(provider ?? NetworkImage(imageUrl));
      final pixels = image.width * image.height;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba)
          .whenComplete(image.dispose);
      if (byteData == null) {
        return ArtworkColors.defaultTheme;
      }

      final colors = extractFromRgbaBytes(
        byteData.buffer.asUint8List(),
        pixelCount: pixels,
      );
      _cache[imageUrl] = colors;
      return colors;
    } catch (_) {
      return ArtworkColors.defaultTheme;
    }
  }

  /// Computes a primary vibrant accent and secondary muted tone from raw RGBA bytes.
  static ArtworkColors extractFromRgbaBytes(
    List<int> rgba, {
    required int pixelCount,
  }) {
    if (rgba.length < 4 || pixelCount <= 0) {
      return ArtworkColors.defaultTheme;
    }

    final int step = (pixelCount ~/ 200).clamp(1, 50);
    Color? bestPrimary;
    double bestPrimaryScore = -1;
    double sumR = 0;
    double sumG = 0;
    double sumB = 0;
    int counted = 0;

    for (int i = 0; i + 3 < rgba.length; i += step * 4) {
      final int r = rgba[i];
      final int g = rgba[i + 1];
      final int b = rgba[i + 2];
      final int a = rgba[i + 3];
      if (a < 128) continue;

      final color = Color.fromARGB(255, r, g, b);
      final hsl = HSLColor.fromColor(color);

      // Skip near-black and washed-out near-white pixels for vibrant extraction.
      if (hsl.lightness > 0.14 && hsl.lightness < 0.85) {
        final score = hsl.saturation * (1.0 - (hsl.lightness - 0.5).abs());
        if (score > bestPrimaryScore) {
          bestPrimaryScore = score;
          bestPrimary = hsl
              .withLightness(hsl.lightness.clamp(0.42, 0.65))
              .withSaturation(hsl.saturation.clamp(0.45, 0.92))
              .toColor();
        }
      }

      sumR += r;
      sumG += g;
      sumB += b;
      counted++;
    }

    if (bestPrimary == null || counted == 0) {
      return ArtworkColors.defaultTheme;
    }

    final avgColor = Color.fromARGB(
      255,
      (sumR / counted).round().clamp(0, 255),
      (sumG / counted).round().clamp(0, 255),
      (sumB / counted).round().clamp(0, 255),
    );
    final secondaryHsl = HSLColor.fromColor(avgColor);
    final secondary = secondaryHsl
        .withLightness(secondaryHsl.lightness.clamp(0.18, 0.36))
        .withSaturation(secondaryHsl.saturation.clamp(0.25, 0.7))
        .toColor();

    return ArtworkColors(primary: bestPrimary, secondary: secondary);
  }

  static Future<ui.Image> _loadUiImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(const ImageConfiguration(size: Size(64, 64)));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
      },
      onError: (err, stack) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(err, stack);
        }
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(const Duration(seconds: 5), onTimeout: () {
      stream.removeListener(listener);
      throw TimeoutException("Artwork palette timeout");
    });
  }
}
