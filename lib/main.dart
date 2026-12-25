import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'app.dart';
import 'services/usage_tracker.dart';
import 'services/analytics_runtime.dart';
import 'services/analytics_consent.dart';
import 'services/analytics_transport_config.dart';
import 'services/soulmate_test_config.dart';
import 'services/firebase_analytics_adapter.dart';
import 'services/app_haptics.dart';
import 'services/player_manager.dart';
import 'services/soulstream_media_handler.dart';
import 'services/youtube_music_auth.dart';
import 'services/app_logo_service.dart';
import 'services/app_preferences.dart';
import 'services/soul_color_mode.dart';
import 'services/lyrics_service.dart';
import 'services/disliked_tracks.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AnalyticsRuntime.instance.initialize();
  if (!kIsWeb) {
    try {
      await AudioService.init(
        builder: () => SoulStreamMediaHandler(PlayerManager()),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.soulstream.app.channel.audio',
          androidNotificationChannelName: 'SoulStream Playback',
          androidNotificationIcon: 'drawable/ic_soulstream_notification',
          androidNotificationOngoing: true,
        ),
      );
    } catch (_) {
      // Graceful fallback on platforms without background audio service support.
    }
  }
  await AppHaptics().ensureLoaded();
  await YouTubeMusicAuth().ensureLoaded();
  await UsageTracker().init();
  await AppLogoService.init();
  await AppPreferences.instance.init();
  await SoulColorPreference.instance.init();
  await LyricsSourcesConfig.instance.init();
  await DislikedTracks.instance.ready;
  final soulmate = await SoulmateTestConfig.load();
  runApp(SoulStreamApp(soulmateConfig: soulmate));
  if (AnalyticsTransportConfig.available) {
    FirebaseAnalyticsAdapter.configured(
      consent: AnalyticsConsent.instance,
      installSink: AnalyticsRuntime.instance.installSink,
    ).start();
  }
}
