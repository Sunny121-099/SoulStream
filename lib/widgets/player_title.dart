import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import '../services/app_haptics.dart';

/// Leave readable pauses at each end of the title. Only animate overflowing text.
class PlayerTitle extends StatefulWidget {
  const PlayerTitle(this.title, {super.key, required this.style});
  final String title;
  final TextStyle style;

  @override
  State<PlayerTitle> createState() => _PlayerTitleState();
}

class _PlayerTitleState extends State<PlayerTitle> with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(vsync: this);
  double _travel = 0;

  @override
  void didUpdateWidget(PlayerTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) _travel = -1;
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final scaler = MediaQuery.textScalerOf(context);
    final motion = !MediaQuery.disableAnimationsOf(context) && AppHaptics().fluidMotion;
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(text: TextSpan(text: widget.title, style: style),
          maxLines: 1, textDirection: direction, textScaler: scaler)..layout();
      final distance = (painter.width - box.maxWidth).clamp(0.0, double.infinity);
      painter.dispose();
      final travel = motion ? distance : 0.0;
      if (travel != _travel) {
        _travel = travel;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || travel != _travel) return;
          _progress.reset();
          if (travel > 0) {
            _progress.duration = Duration(milliseconds: (travel * 30 + 2300).round());
            _progress.repeat(reverse: true);
          }
        });
      }
      if (travel == 0) {
        return Text(widget.title, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
      }
      return RepaintBoundary(child: ClipRect(child: AnimatedBuilder(
        animation: _progress,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart, maxWidth: double.infinity,
          fit: OverflowBoxFit.deferToChild,
          child: Text(widget.title, style: style, maxLines: 1, softWrap: false),
        ),
        builder: (_, child) {
          final offset = ((_progress.value - .15) / .7).clamp(0.0, 1.0) * travel;
          return Transform.translate(
            offset: Offset(direction == TextDirection.ltr ? -offset : offset, 0), child: child);
        },
      )));
    });
  }
}
