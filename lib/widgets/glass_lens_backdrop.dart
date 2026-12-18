import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

const glassLensAsset = 'shaders/glass_lens.frag';

/// One bounded GPU sample of the real page, before painting any child controls.
/// This never captures the screen into a Dart image or runs a frame timer.
class GlassLensBackdrop extends StatefulWidget {
  const GlassLensBackdrop({
    super.key,
    required this.progressive,
    required this.fallback,
  });

  final bool progressive;
  final Widget fallback;

  static bool get supported => ui.ImageFilter.isShaderFilterSupported;

  @override
  State<GlassLensBackdrop> createState() => _GlassLensBackdropState();
}

class _GlassLensBackdropState extends State<GlassLensBackdrop> {
  static Future<ui.FragmentProgram>? _program;
  ui.FragmentShader? _clearShader;
  ui.FragmentShader? _frostedShader;
  ui.ImageFilter? _clearFilter;
  ui.ImageFilter? _frostedFilter;

  @override
  void initState() {
    super.initState();
    if (GlassLensBackdrop.supported) _load();
  }

  Future<void> _load() async {
    try {
      final program = await (_program ??= ui.FragmentProgram.fromAsset(glassLensAsset));
      if (!mounted) return;
      _clearShader = program.fragmentShader()..setFloat(2, 0);
      _frostedShader = program.fragmentShader()..setFloat(2, 1);
      final clear = ui.ImageFilter.shader(_clearShader!,
          filterQuality: ui.FilterQuality.low);
      final frosted = ui.ImageFilter.shader(_frostedShader!,
          filterQuality: ui.FilterQuality.low);
      setState(() {
        _clearFilter = clear;
        _frostedFilter = frosted;
      });
    } catch (_) {
      // If runtime shader setup fails, use the existing glass treatment.
    }
  }

  @override
  void dispose() {
    _clearShader?.dispose();
    _frostedShader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = widget.progressive ? _frostedFilter : _clearFilter;
    if (filter == null) return widget.fallback;
    return ClipRect(
      child: BackdropFilter(
        key: const ValueKey('glass-refraction-backdrop'),
        filter: filter,
        child: const SizedBox.expand(),
      ),
    );
  }
}
