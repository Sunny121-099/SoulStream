import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/animated_cover_catalog.dart';
import '../services/app_haptics.dart';
import '../services/app_preferences.dart';

/// A visual-only, silent layer. The existing still cover is always available
/// and remains visible until the first animation frame successfully decodes.
/// No media player, network request, audio session or transport is involved.
class AnimatedCoverArt extends StatefulWidget {
  const AnimatedCoverArt({
    super.key,
    required this.song,
    required this.visible,
    required this.still,
    this.expansion,
    this.lyricsVisible,
    this.catalog = AnimatedCoverCatalog.bundled,
  });

  final Song song;
  final bool visible;
  final Widget still;
  final Animation<double>? expansion;
  final ValueListenable<bool>? lyricsVisible;
  final AnimatedCoverCatalog catalog;

  @override
  State<AnimatedCoverArt> createState() => _AnimatedCoverArtState();
}

class _AnimatedCoverArtState extends State<AnimatedCoverArt>
    with WidgetsBindingObserver {
  bool _foreground = true;
  int _activityEpoch = 0;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground != foreground) {
      setState(() {
        _foreground = foreground;
        // A pause/resume may occur with no intervening Flutter frame.
        // Always create a fresh decoder after returning to the foreground.
        _activityEpoch++;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AppPreferences.instance,
      AppHaptics(),
      widget.expansion,
      widget.lyricsVisible,
    ]),
    builder: (context, _) {
      final enabled =
          widget.visible &&
          (widget.expansion?.value ?? 1) >= .999 &&
          !(widget.lyricsVisible?.value ?? false) &&
          _foreground &&
          (ModalRoute.isCurrentOf(context) ?? true) &&
          TickerMode.valuesOf(context).enabled &&
          AppPreferences.instance.animatedCoverArt &&
          AppHaptics().fluidMotion &&
          !MediaQuery.disableAnimationsOf(context);
      final clip = enabled ? widget.catalog.match(widget.song) : null;
      // The still subtree never moves or remounts when a clip starts/stops.
      // A fresh decoder is owned by each recording, even for album clips.
      return Stack(
        fit: StackFit.expand,
        children: [
          widget.still,
          if (clip != null)
            _LoopingCover(
              key: ValueKey((widget.song, clip.asset, _activityEpoch)),
              asset: clip.asset,
            ),
        ],
      );
    },
  );
}

class _LoopingCover extends StatefulWidget {
  const _LoopingCover({super.key, required this.asset});
  final String asset;

  @override
  State<_LoopingCover> createState() => _LoopingCoverState();
}

class _LoopingCoverState extends State<_LoopingCover>
    with WidgetsBindingObserver {
  ui.Codec? _codec;
  ui.Image? _image;
  Timer? _timer;
  bool _started = false;
  bool _decoding = false;
  bool _stopped = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Paused apps stop receiving frames, so waiting for the parent rebuild
    // to dispose this decoder would leave its Dart timer running offscreen.
    if (state != AppLifecycleState.resumed) _fail();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      unawaited(_open(DefaultAssetBundle.of(context)));
    }
  }

  Future<void> _open(AssetBundle bundle) async {
    try {
      final data = await bundle.load(widget.asset);
      if (_stopped) return;
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      if (_stopped || codec.frameCount < 2) {
        codec.dispose();
        return;
      }
      _codec = codec;
      await _nextFrame();
    } catch (_) {
      _fail();
    }
  }

  Future<void> _nextFrame() async {
    if (_stopped || _codec == null) return;
    _decoding = true;
    try {
      final frame = await _codec!.getNextFrame();
      if (_stopped) {
        frame.image.dispose();
        return;
      }
      final previous = _image;
      setState(() => _image = frame.image);
      previous?.dispose();
      // Bound the update rate even if a catalog asset has very short frames.
      final delay = frame.duration < const Duration(milliseconds: 50)
          ? const Duration(milliseconds: 50)
          : frame.duration;
      _timer = Timer(delay, () => unawaited(_nextFrame()));
    } catch (_) {
      _fail();
    } finally {
      _decoding = false;
      if (_stopped) _releaseCodec();
    }
  }

  void _releaseCodec() {
    _codec?.dispose();
    _codec = null;
  }

  void _stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    // Let any native frame decode finish before disposing its codec.
    if (!_decoding) _releaseCodec();
  }

  void _fail() {
    _stop();
    if (_image != null && mounted) {
      final previous = _image;
      setState(() => _image = null);
      previous?.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _image == null
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: RawImage(image: _image, fit: BoxFit.cover),
        );
}
