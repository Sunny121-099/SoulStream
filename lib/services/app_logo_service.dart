import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoulStreamLogoOption {
  final String id;
  final String name;
  final String androidAliasName;
  final Color bgColor;
  final Color headphoneColor;
  final Color cushionColor;
  final Color waveColor;

  const SoulStreamLogoOption({
    required this.id,
    required this.name,
    required this.androidAliasName,
    required this.bgColor,
    required this.headphoneColor,
    required this.cushionColor,
    required this.waveColor,
  });
}

class AppLogoService {
  static const String _prefKey = 'soulstream_selected_logo_id';
  static const MethodChannel _channel = MethodChannel('com.soulstream.app/app_icon');

  static const List<SoulStreamLogoOption> options = [
    SoulStreamLogoOption(
      id: 'coral',
      name: 'Obsidian Coral',
      androidAliasName: '.MainActivityCoral',
      bgColor: Color(0xFF141518),
      headphoneColor: Color(0xFFFF5648),
      cushionColor: Color(0xFFCC372B),
      waveColor: Color(0xFFFF5648),
    ),
    SoulStreamLogoOption(
      id: 'amber',
      name: 'Obsidian Amber',
      androidAliasName: '.MainActivityAmber',
      bgColor: Color(0xFF141518),
      headphoneColor: Color(0xFFF59E1B),
      cushionColor: Color(0xFFC27408),
      waveColor: Color(0xFFF59E1B),
    ),
    SoulStreamLogoOption(
      id: 'mint',
      name: 'Obsidian Mint',
      androidAliasName: '.MainActivityMint',
      bgColor: Color(0xFF111519),
      headphoneColor: Color(0xFF27DA96),
      cushionColor: Color(0xFF159E6A),
      waveColor: Color(0xFF27DA96),
    ),
    SoulStreamLogoOption(
      id: 'bold_coral',
      name: 'Bold Coral',
      androidAliasName: '.MainActivityBoldCoral',
      bgColor: Color(0xFFE84D42),
      headphoneColor: Color(0xFF202228),
      cushionColor: Color(0xFF111216),
      waveColor: Color(0xFFFFFFFF),
    ),
  ];

  static final ValueNotifier<SoulStreamLogoOption> currentLogo =
      ValueNotifier<SoulStreamLogoOption>(options.first);

  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_prefKey) ?? options.first.id;
      currentLogo.value = options.firstWhere(
        (opt) => opt.id == savedId,
        orElse: () => options.first,
      );
    } catch (_) {}
  }

  static Future<bool> selectLogo(SoulStreamLogoOption option) async {
    currentLogo.value = option;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, option.id);
    } catch (_) {}

    if (kIsWeb) return false;
    try {
      await _channel.invokeMethod('setIcon', {
        'alias': option.androidAliasName,
        'allAliases': options.map((o) => o.androidAliasName).toList(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Optional face detail. The launcher and other app surfaces use the original.
enum SoulFace { original, sunny, sheltered, squint, chilly }

class SoulStreamLogoIcon extends StatelessWidget {
  final SoulStreamLogoOption option;
  final double size;
  final bool showBackdrop;
  final SoulFace face;

  const SoulStreamLogoIcon({
    super.key,
    required this.option,
    this.size = 64,
    this.showBackdrop = true,
    this.face = SoulFace.original,
  });

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _SoulStreamLogoPainter(option, showBackdrop, face),
    );
    if (!showBackdrop) return mark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: mark,
    );
  }
}

class _SoulStreamLogoPainter extends CustomPainter {
  final SoulStreamLogoOption option;
  final bool showBackdrop;
  final SoulFace face;
  _SoulStreamLogoPainter(this.option, this.showBackdrop, this.face);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 512.0;
    canvas.save();
    canvas.scale(s, s);

    if (showBackdrop) {
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 512, 512),
        Paint()..color = option.bgColor,
      );
    }

    final bandPaint = Paint()
      ..color = option.headphoneColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round;
    final bandPath = Path()
      ..moveTo(134, 228)
      ..cubicTo(134, 58, 378, 58, 378, 228);
    canvas.drawPath(bandPath, bandPaint);

    final cupPaint = Paint()..color = option.headphoneColor;
    final cushPaint = Paint()..color = option.cushionColor;

    canvas.drawRRect(RRect.fromLTRBR(114, 188, 142, 276, const Radius.circular(12)), cupPaint);
    canvas.drawRRect(RRect.fromLTRBR(140, 184, 158, 280, const Radius.circular(9)), cushPaint);
    canvas.drawRRect(RRect.fromLTRBR(370, 188, 398, 276, const Radius.circular(12)), cupPaint);
    canvas.drawRRect(RRect.fromLTRBR(354, 184, 372, 280, const Radius.circular(9)), cushPaint);

    final ghostPath = Path()
      ..moveTo(256, 138)
      ..cubicTo(194, 138, 162, 176, 162, 232)
      ..cubicTo(162, 282, 160, 316, 148, 344)
      ..cubicTo(143, 356, 154, 368, 170, 366)
      ..cubicTo(186, 364, 196, 352, 210, 354)
      ..cubicTo(226, 356, 236, 372, 256, 372)
      ..cubicTo(276, 372, 286, 356, 302, 354)
      ..cubicTo(316, 352, 326, 364, 342, 366)
      ..cubicTo(358, 368, 369, 356, 364, 344)
      ..cubicTo(352, 316, 350, 282, 350, 232)
      ..cubicTo(350, 176, 318, 138, 256, 138)
      ..close();
    canvas.drawPath(ghostPath, Paint()..color = const Color(0xFFF5F4F0));

    final facePaint = Paint()
      ..color = const Color(0xFF1A1C20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    switch (face) {
      case SoulFace.original:
        canvas.drawPath(Path()..moveTo(205, 224)..quadraticBezierTo(221, 204, 237, 224), facePaint);
        canvas.drawPath(Path()..moveTo(275, 224)..quadraticBezierTo(291, 204, 307, 224), facePaint);
        canvas.drawPath(Path()..moveTo(236, 250)..quadraticBezierTo(256, 271, 276, 250), facePaint);
      case SoulFace.sunny:
        canvas.drawPath(Path()..moveTo(203, 224)..quadraticBezierTo(221, 203, 239, 224), facePaint);
        canvas.drawPath(Path()..moveTo(273, 224)..quadraticBezierTo(291, 203, 309, 224), facePaint);
        canvas.drawPath(Path()..moveTo(233, 248)..quadraticBezierTo(256, 277, 279, 248), facePaint);
      case SoulFace.sheltered:
        canvas.drawPath(Path()..moveTo(207, 222)..quadraticBezierTo(221, 230, 235, 221), facePaint);
        canvas.drawPath(Path()..moveTo(277, 221)..quadraticBezierTo(291, 230, 305, 222), facePaint);
        canvas.drawPath(Path()..moveTo(240, 252)..quadraticBezierTo(256, 263, 272, 252), facePaint);
      case SoulFace.squint:
        canvas.drawPath(Path()..moveTo(205, 215)..lineTo(234, 222)..lineTo(214, 230), facePaint);
        canvas.drawPath(Path()..moveTo(307, 215)..lineTo(278, 222)..lineTo(298, 230), facePaint);
        canvas.drawPath(Path()..moveTo(241, 252)..quadraticBezierTo(257, 244, 273, 252), facePaint);
      case SoulFace.chilly:
        canvas.drawPath(Path()..moveTo(207, 221)..quadraticBezierTo(221, 208, 235, 221), facePaint);
        canvas.drawPath(Path()..moveTo(277, 221)..quadraticBezierTo(291, 208, 305, 221), facePaint);
        canvas.drawOval(Rect.fromCenter(center: const Offset(256, 253), width: 16, height: 12),
          facePaint..strokeWidth = 8);
    }

    final wavePaint = Paint()..color = option.waveColor;
    final w1 = Path()
      ..moveTo(184, 394)
      ..quadraticBezierTo(256, 432, 328, 394)
      ..quadraticBezierTo(256, 413, 184, 394)
      ..close();
    final w2 = Path()
      ..moveTo(202, 428)
      ..quadraticBezierTo(256, 458, 310, 428)
      ..quadraticBezierTo(256, 443, 202, 428)
      ..close();
    canvas.drawPath(w1, wavePaint);
    canvas.drawPath(w2, wavePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SoulStreamLogoPainter oldDelegate) =>
      oldDelegate.option != option || oldDelegate.showBackdrop != showBackdrop ||
      oldDelegate.face != face;
}

class AppLogoPickerSection extends StatelessWidget {
  const AppLogoPickerSection({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SoulStreamLogoOption>(
      valueListenable: AppLogoService.currentLogo,
      builder: (context, selected, _) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: AppLogoService.options.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final option = AppLogoService.options[index];
                final isSelected = option.id == selected.id;
                final borderColor = option.id == 'bold_coral'
                    ? const Color(0xFFFF5648)
                    : option.headphoneColor;

                return GestureDetector(
                  onTap: () async {
                    final updated = await AppLogoService.selectLogo(option);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          updated
                              ? 'App icon set to ${option.name}'
                              : 'Logo set to ${option.name}',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? borderColor : Colors.white24,
                            width: isSelected ? 2.5 : 1,
                          ),
                        ),
                        child: SoulStreamLogoIcon(option: option, size: 66),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        option.name,
                        style: TextStyle(
                          fontSize: 12,
                          color: isSelected ? Colors.white : Colors.white70,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
