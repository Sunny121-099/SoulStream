import 'package:flutter/material.dart';
import '../screens/soulmate_screen.dart';
import '../services/soulmate_firebase_transport.dart';
import '../services/soulmate_room_controller.dart';
import 'soulstream_logo.dart';

/// Own the room for the app lifetime, rather than the navigation route.
class SoulmateConfigScope extends StatefulWidget {
  const SoulmateConfigScope({super.key,required this.config,required this.child});
  final SoulmateFirebaseConfig? config;
  final Widget child;
  static SoulmateRoomController? maybeControllerOf(BuildContext context)=>
      context.dependOnInheritedWidgetOfExactType<_SoulmateRoomScope>()?.notifier;
  @override State<SoulmateConfigScope> createState()=>_SoulmateConfigScopeState();
}
class _SoulmateConfigScopeState extends State<SoulmateConfigScope> {
  SoulmateRoomController? controller;
  void _configure(){
    controller?.dispose();
    controller=soulmateReleaseGate && widget.config!=null?SoulmateRoomController(widget.config!):null;
  }
  @override void initState(){super.initState();_configure();}
  @override void didUpdateWidget(SoulmateConfigScope oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(widget.config,oldWidget.config)) _configure();
  }
  @override void dispose(){controller?.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>_SoulmateRoomScope(notifier:controller,child:widget.child);
}
class _SoulmateRoomScope extends InheritedNotifier<SoulmateRoomController> {
  const _SoulmateRoomScope({required super.notifier,required super.child});
}

/// Two original mascot silhouettes connected by a heart; no external image.
class SoulmatePairIcon extends StatelessWidget {
  const SoulmatePairIcon({super.key,this.size=36});
  final double size;
  @override Widget build(BuildContext context)=>SizedBox(width:size,height:size*.72,
    child:Stack(alignment:Alignment.center,children:[
      Positioned(left:0,bottom:0,child:SoulStreamLogo(size:size*.48,mood:SoulMascotMood.calm)),
      Positioned(right:0,bottom:0,child:SoulStreamLogo(size:size*.48,mood:SoulMascotMood.calm)),
      Positioned(top:0,child:Icon(Icons.favorite_rounded,size:size*.30,color:const Color(0xffff8ca3))),
    ]));
}

/// Settings account-group entry, visible only to the isolated configured test.
class SoulmateEntry extends StatelessWidget {
  const SoulmateEntry({super.key});
  static const title = 'Soulmate';
  static const subtitle = 'Share a code and enjoy the same music in sync';
  static bool matchesQuery(String query) {
    final q = query.trim().toLowerCase();
    return q.isNotEmpty && <String>[
      title, subtitle, 'listen together', 'join code', 'generate code',
      'sync music', 'play together', 'room',
    ].any((text) => text.toLowerCase().contains(q));
  }
  @override
  Widget build(BuildContext context) {
    final controller = SoulmateConfigScope.maybeControllerOf(context);
    if (controller == null) return const SizedBox.shrink();
    return ListTile(
      key: const ValueKey('settings-soulmate'),
      minVerticalPadding: 12,
      leading: const SoulmatePairIcon(),
      title: const Text(title, style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: const Text(subtitle, style: TextStyle(color: Colors.white54)),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
      onTap: () => Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(builder: (_) => SoulmateScreen(controller: controller)),
      ),
    );
  }
}

/// Reserved top-row slot; never overlays transport controls.
class SoulmateMiniBadge extends StatelessWidget {
  const SoulmateMiniBadge({super.key, this.maxWidth = 136});
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final controller = SoulmateConfigScope.maybeControllerOf(context);
    if (controller == null || !controller.connected) return const SizedBox.shrink();
    return SoulmateBadgePresentation(signal: controller.commandSignal, maxWidth: maxWidth);
  }
}

/// Idle is a heart only; retain accessible full details when text must shorten.
class SoulmateBadgePresentation extends StatelessWidget {
  const SoulmateBadgePresentation({super.key, this.signal, this.maxWidth = 136});
  final String? signal;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Color(0xffe1ffef), fontSize: 10, height: 1.1);
    final limit = maxWidth.clamp(20.0, 136.0).toDouble();
    bool fits(String text) {
      final painter = TextPainter(text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 1)..layout();
      final result = painter.width <= limit - 24;
      painter.dispose();
      return result;
    }
    String? label = signal;
    if (label != null && !fits(label)) {
      final separator = label.lastIndexOf(' · ');
      label = separator < 0 ? null : label.substring(separator + 3);
      if (label != null && !fits(label)) label = null;
    }
    return Semantics(label: signal ?? 'Soulmate room connected', excludeSemantics: true,
      child: Tooltip(message: signal ?? 'Soulmate room connected', excludeFromSemantics: true,
        child: Container(key: const ValueKey('soulmate-mini-badge'),
          constraints: BoxConstraints(maxWidth: limit),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(color: const Color(0xff25382f), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.favorite_rounded, size: 10, color: Color(0xffa6e4c7)),
            if (label != null) ...[const SizedBox(width: 4), Text(label, style: style, maxLines: 1)],
          ]),
        ),
      ),
    );
  }
}
