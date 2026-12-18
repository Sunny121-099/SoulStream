import 'package:flutter/material.dart';

import 'design_effects.dart';

/// Unframed artwork at the top of an album or playlist detail page.
class PageCoverArt extends StatelessWidget {
  const PageCoverArt({
    super.key,
    required this.url,
    required this.seed,
    this.fallbackIcon = Icons.album_outlined,
  });

  final String url;
  final String seed;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = width.clamp(0.0, MediaQuery.sizeOf(context).height * .44)
          .toDouble();
      return SizedBox(
        width: width,
        height: height,
        child: ProgressiveArtworkImage(
          url: url,
          seed: seed,
          width: width,
          height: height,
          fallbackIcon: fallbackIcon,
        ),
      );
    });
  }
}
