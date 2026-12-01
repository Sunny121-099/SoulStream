import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'app.dart';
import 'services/usage_tracker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.soulstream.app.channel.audio',
        androidNotificationChannelName: 'SoulStream Playback',
        androidNotificationOngoing: true,
      );
    } catch (_) {
      // Graceful fallback on platforms without background audio service support.
    }
  }
  await UsageTracker().init();
  runApp(const SoulStreamApp());
}
