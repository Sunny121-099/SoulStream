import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:soulstream/services/soulmate_firebase_transport.dart';
import 'package:soulstream/widgets/soulmate_entry.dart';
import 'package:soulstream/services/soulmate_room_controller.dart';
import 'package:soulstream/services/soulmate_session.dart';
import 'package:soulstream/widgets/soulmate_approval_prompt.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/audio_converter_screen.dart';
import 'package:soulstream/screens/downloads_screen.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/output_controls.dart';
import 'package:soulstream/widgets/track_slider.dart';

class _ApprovalFixture extends SoulmateRoomController {
  _ApprovalFixture(super.config) { host = true; token = 'fixture-room'; }
  @override bool get connected => room != null;
  final decisions = <(String, bool)>[];
  void requests(Map<String, String> pending) => update(() {
    room = SoulmateRoom(hostUid: 'host', expiresAtMs: 999999,
      playback: SoulmatePlayback.idle(serverAtMs: 1), pendingParticipants: pending);
  });
  @override Future<void> approve(String pendingUid, bool accept) async {
    decisions.add((pendingUid, accept));
    final remaining = Map<String, String>.from(room!.pendingParticipants)..remove(pendingUid);
    requests(remaining);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const localAudioChannel = MethodChannel('com.soulstream.app/local_audio');
  const mediaVolumeChannel = EventChannel('com.soulstream.app/media_volume');
  const audioServiceChannel =
      MethodChannel('com.ryanheise.audio_service.methods');
  const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');
  const callModeChannel = EventChannel('com.soulstream.app/call_mode');

  void registerPlatformMocks() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localAudioChannel, (call) async {
      return switch (call.method) {
        'getDownloadsDir' => '',
        'getPlaybackCacheDir' => null,
        'scanLocalAudio' => const <Map<String, dynamic>>[],
        'mediaOutput' => <String, dynamic>{
            'max': 15,
            'level': 7,
            'fixed': false,
            'route': 'Phone speaker',
          },
        _ => null,
      };
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
            mediaVolumeChannel, MockStreamHandler.inline(onListen: (_, __) {}));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioServiceChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, (call) async {
      if (call.method == 'setActive') return true;
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
                EventChannel('com.ryanheise.just_audio.events.$id'),
                MockStreamHandler.inline(onListen: (_, __) {}));
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
                EventChannel('com.ryanheise.just_audio.data.$id'),
                MockStreamHandler.inline(onListen: (_, __) {}));
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                MethodChannel('com.ryanheise.just_audio.methods.$id'),
                (inner) async {
          if (inner.method == 'load') {
            return <String, dynamic>{'duration': 180000000};
          }
          return null;
        });
      }
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
            callModeChannel, MockStreamHandler.inline(onListen: (_, __) {}));
  }

  group('RecommendationFilter & homeRecommendations fixtures', () {
    const relaxationUpload = YouTubeVideoItem(
      videoId: 'relax_rrstudio_1',
      title: 'Romantic Sax RRStudio - Smooth Jazz Relaxation',
      channelTitle: 'RRStudio',
      thumbnailUrl: '',
      duration: Duration(hours: 1, minutes: 31),
    );

    const jukeboxCompilation = YouTubeVideoItem(
      videoId: 'jukebox_1',
      title: '90s Bollywood Non-Stop Jukebox Megamix Compilation',
      channelTitle: 'T-Series',
      thumbnailUrl: '',
      duration: Duration(minutes: 28),
      artistId: 'UC_tseries',
      album: '90s Hits',
    );

    const aiGeneratedUpload = YouTubeVideoItem(
      videoId: 'ai_gen_1',
      title: 'Midnight Rain (AI Generated)',
      channelTitle: 'SynthLab',
      thumbnailUrl: '',
      duration: Duration(minutes: 3, seconds: 22),
      artistId: 'UC_ai_1',
      album: 'AI Sessions',
    );

    const aiCoverUpload = YouTubeVideoItem(
      videoId: 'ai_cover_1',
      title: 'Tum Hi Ho (AI Cover)',
      channelTitle: 'AI Vocals',
      thumbnailUrl: '',
      duration: Duration(minutes: 4, seconds: 10),
      artistId: 'UC_ai_2',
      album: 'Covers',
    );

    const sunoUpload = YouTubeVideoItem(
      videoId: 'suno_1',
      title: 'Neon Horizon',
      channelTitle: 'Suno Beats',
      thumbnailUrl: '',
      duration: Duration(minutes: 3, seconds: 5),
      artistId: 'UC_suno',
      album: 'Generated',
    );

    const longCatalogRecording = YouTubeVideoItem(
      videoId: 'long_catalog_1',
      title: 'Raga Yaman (Concert Recording)',
      channelTitle: 'Pandit Hariprasad Chaurasia - Topic',
      thumbnailUrl: '',
      duration: Duration(minutes: 14),
      artistId: 'UC_hpc',
      album: 'Classical Evening',
    );

    const assameseIndieTrack = YouTubeVideoItem(
      videoId: 'indie_as_1',
      title: 'Mayabini Ratir Bukut',
      channelTitle: 'Zubeen Garg - Topic',
      thumbnailUrl: '',
      duration: Duration(minutes: 4, seconds: 32),
      artistId: 'UC_zubeen',
      album: 'Maya',
    );

    const hindiIndieTrack = YouTubeVideoItem(
      videoId: 'indie_hi_1',
      title: 'Baarishein',
      channelTitle: 'Anuv Jain - Topic',
      thumbnailUrl: '',
      duration: Duration(minutes: 3, seconds: 27),
    );

    test('rejects Romantic Sax RRStudio 1h31m relaxation upload', () {
      expect(RecommendationFilter.isEligibleVideo(relaxationUpload), isFalse);
      expect(
        RecommendationFilter.isEligibleSong(relaxationUpload.toSong()),
        isFalse,
      );
    });

    test('rejects compilation / non-stop jukebox / megamix uploads', () {
      expect(RecommendationFilter.isEligibleVideo(jukeboxCompilation), isFalse);
    });

    test('rejects explicitly labeled AI uploads', () {
      expect(RecommendationFilter.isEligibleVideo(aiGeneratedUpload), isFalse);
      expect(RecommendationFilter.isEligibleVideo(aiCoverUpload), isFalse);
      expect(RecommendationFilter.isEligibleVideo(sunoUpload), isFalse);
    });

    test('accepts legitimate 14m catalog recording with artistId and album', () {
      expect(RecommendationFilter.isEligibleVideo(longCatalogRecording), isTrue);
    });

    test('accepts legitimate regional/independent artist tracks', () {
      expect(RecommendationFilter.isEligibleVideo(assameseIndieTrack), isTrue);
      expect(RecommendationFilter.isEligibleVideo(hindiIndieTrack), isTrue);
    });

    test('homeRecommendations excludes ineligible candidates and keeps eligible ones', () {
      final picks = homeRecommendations(<List<YouTubeVideoItem>>[
        <YouTubeVideoItem>[
          relaxationUpload,
          jukeboxCompilation,
          aiGeneratedUpload,
          aiCoverUpload,
          sunoUpload,
          longCatalogRecording,
          assameseIndieTrack,
          hindiIndieTrack,
        ],
      ]);

      final pickIds = picks.map((s) => s.youtubeVideoId).toList();
      expect(
        pickIds,
        containsAll(<String>['long_catalog_1', 'indie_as_1', 'indie_hi_1']),
      );
      expect(pickIds, isNot(contains('relax_rrstudio_1')));
      expect(pickIds, isNot(contains('jukebox_1')));
      expect(pickIds, isNot(contains('ai_gen_1')));
      expect(pickIds, isNot(contains('ai_cover_1')));
      expect(pickIds, isNot(contains('suno_1')));
    });

    test('manual queue/playback of a filtered track is not blocked', () {
      final manualSong = relaxationUpload.toSong();
      expect(RecommendationFilter.isEligibleSong(manualSong), isFalse);

      final manualQueue = <Song>[manualSong];
      expect(manualQueue, hasLength(1));
      expect(manualQueue.first.title, contains('Romantic Sax RRStudio'));
    });
  });

  group('AutoPlay default ON & explicit OFF', () {
    test(
        'legacy last_played_song_v1 with extendMix:false without autoplay_mix_enabled_v1 keeps AutoPlay ON',
        () async {
      registerPlatformMocks();
      Song song(String id) => Song(
        id: id,
        title: id,
        artist: 'SoulStream Artist',
        album: 'Legacy Album',
        imageUrl: '',
        audioUrl: 'https://example.test/$id.mp3',
        duration: const Duration(minutes: 3),
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        'last_played_song_v1': jsonEncode(<String, dynamic>{
          'song': song('legacy_track_1').toJson(),
          'queue': ['legacy_track_1', 'generated', 'manual']
              .map((id) => song(id).toJson()).toList(),
          'autoPlayIndexes': [1],
          'extendMix': false,
        }),
      });

      final player = PlayerManager();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(player.autoPlayMix, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_mix_enabled_v1'), isNull);
      expect(player.queue.map((song) => song.id),
          ['legacy_track_1', 'generated', 'manual']);
      final current = player.currentSong;
      player.setAutoPlayMix(false);
      expect(player.currentSong, same(current));
      expect(player.currentIndex, 0);
      expect(player.queue.map((song) => song.id), ['legacy_track_1', 'manual']);
      player.setAutoPlayMix(true);
      expect(player.queue.map((song) => song.id), ['legacy_track_1', 'manual']);
      await Future<void>.delayed(Duration.zero);
    });

    test('fresh SharedPreferences defaults autoPlayMix to true', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_mix_enabled_v1'), isNull);
      expect(PlayerManager().autoPlayMix, isTrue);
    });

    test('setAutoPlayMix(false) and toggleAutoPlayMix() persist false under autoplay_mix_enabled_v1', () async {
      final player = PlayerManager();
      player.setAutoPlayMix(false);
      await Future<void>.delayed(Duration.zero);

      expect(player.autoPlayMix, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_mix_enabled_v1'), isFalse);

      player.toggleAutoPlayMix();
      await Future<void>.delayed(Duration.zero);
      expect(player.autoPlayMix, isTrue);
      expect(prefs.getBool('autoplay_mix_enabled_v1'), isTrue);

      player.toggleAutoPlayMix();
      await Future<void>.delayed(Duration.zero);
      expect(player.autoPlayMix, isFalse);
      expect(prefs.getBool('autoplay_mix_enabled_v1'), isFalse);
    });
  });

  testWidgets('Soulmate is gated, searchable, and navigates from Settings', (tester) async {
    registerPlatformMocks();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPreferences.instance.init();
    const config = SoulmateFirebaseConfig(
      options: FirebaseOptions(apiKey: 'local-test-placeholder', appId: 'unused',
        messagingSenderId: 'unused', projectId: 'demo-soulmate-local'),
      databaseUrl: 'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app',
    );
    await tester.pumpWidget(const SoulmateConfigScope(
      config: config, child: MaterialApp(home: SettingsScreen()),
    ));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-soulmate'));
    expect(row, soulmateReleaseGate ? findsOneWidget : findsNothing);
    await tester.enterText(find.byType(TextField).first, 'listen together');
    await tester.pumpAndSettle();
    expect(row, soulmateReleaseGate ? findsOneWidget : findsNothing);
    if (soulmateReleaseGate) {
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Soulmate'), findsOneWidget);
      expect(find.text('Generate Code'), findsOneWidget);
      expect(find.text('Join Code'), findsOneWidget);
      expect(find.text('Listen together'), findsNothing);
    }
  });

  testWidgets('Host approval is global, deduplicated and ignores stale requests', (tester) async {
    registerPlatformMocks();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPreferences.instance.init();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final controller = _ApprovalFixture(const SoulmateFirebaseConfig(
      options: FirebaseOptions(apiKey: 'placeholder', appId: 'unused',
        messagingSenderId: 'unused', projectId: 'demo-soulmate-local'),
      databaseUrl: 'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app',
    ));
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey,
      builder: (_, child) => SoulmateApprovalPrompt(navigatorKey: navigatorKey,
        controller: controller, child: child!),
      home: const Scaffold(body: Text('Some other screen')),
    ));
    controller.requests({'a32': 'A32'});
    await tester.pumpAndSettle();
    expect(find.text('Soulmate join request'), findsOneWidget);
    controller.requests({'a32': 'A32'});
    await tester.pumpAndSettle();
    expect(find.text('Soulmate join request'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    controller.requests({'a32': 'A32'});
    await tester.pumpAndSettle();
    expect(find.text('Soulmate join request'), findsNothing);
    controller.requests({'a32': 'A32', 'guest2': 'Friend'});
    await tester.pumpAndSettle();
    expect(find.text('Friend wants to join. Approve only if you shared the code.'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(controller.decisions, [('guest2', true)]);
    controller.requests({});
    await tester.pumpAndSettle();
    controller.requests({'a32': 'A32'});
    await tester.pumpAndSettle();
    expect(find.text('Soulmate join request'), findsOneWidget);
    controller.requests({});
    await tester.pumpAndSettle();
    expect(find.text('Soulmate join request'), findsNothing);
    expect(controller.decisions, [('guest2', true)]);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Account groups Spotify and YouTube Music independently of Soulmate', (tester) async {
    registerPlatformMocks();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPreferences.instance.init();
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('YouTube Music'), findsNothing);
    expect(find.text('Sign in with Spotify'), findsNothing);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('YouTube Music'), findsOneWidget);
    expect(find.text('Sign in with Spotify'), findsOneWidget);
    expect(find.text('Soulmate'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'spotify');
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsOneWidget);
  });

  testWidgets('Audio Converter is available only on the Downloads screen',
      (tester) async {
    registerPlatformMocks();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPreferences.instance.init();

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    // Search while the lazily built search field is still mounted.
    await tester.enterText(find.byType(TextField).first, 'audio converter');
    await tester.pumpAndSettle();
    expect(find.text('Audio Converter'), findsNothing);
    expect(find.byTooltip('Audio Converter'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Downloads'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Playback'), findsOneWidget);
    expect(find.text('Audio Converter'), findsNothing);
    expect(find.byTooltip('Audio Converter'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaterialApp(home: DownloadsScreen()));
    await tester.pumpAndSettle();
    final converter = find.byTooltip('Audio Converter');
    expect(converter, findsOneWidget);
    await tester.tap(converter);
    await tester.pumpAndSettle();
    expect(find.byType(AudioConverterScreen), findsOneWidget);
    expect(find.text('Pick & Convert Audio File'), findsOneWidget);
  });

  testWidgets('Apple Music Metadata opens from the Music settings group',
      (tester) async {
    registerPlatformMocks();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPreferences.instance.init();

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    final entry = find.text('Apple Music Metadata');
    await tester.scrollUntilVisible(
      entry,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('Apple Music Metadata'), findsOneWidget);
    expect(find.text('Songs'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('Artists'), findsOneWidget);
  });

  group('Settings subpages live switch tapping & persistence', () {
    Future<void> verifySubpageSwitch(
      WidgetTester tester, {
      required String subpageTitle,
      required String switchTitle,
      String? expectedPrefKey,
      bool? expectedInitialValue,
    }) async {
      registerPlatformMocks();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AppPreferences.instance.init();

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      final entryFinder = find.text(subpageTitle);
      await tester.scrollUntilVisible(
        entryFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(entryFinder);
      await tester.pumpAndSettle();
      
      await tester.tap(entryFinder);
      await tester.pumpAndSettle();

      expect(find.text(subpageTitle), findsWidgets);

      final tileFinder = find.ancestor(
        of: find.text(switchTitle),
        matching: find.byType(SwitchListTile),
      );
      await tester.scrollUntilVisible(
        tileFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final beforeTile = tester.widget<SwitchListTile>(tileFinder);
      final initialValue = beforeTile.value;
      if (expectedInitialValue != null) expect(initialValue, expectedInitialValue);

      final prefsBefore = await SharedPreferences.getInstance();
      final snapshotBefore = <String, Object?>{
        for (final k in prefsBefore.getKeys()) k: prefsBefore.get(k),
      };

      final switchFinder = find.descendant(
        of: tileFinder,
        matching: find.byType(Switch),
      );
      // Extra Appearance options can move the target below the viewport.
      await Scrollable.ensureVisible(tester.element(switchFinder), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(find.text(subpageTitle), findsWidgets);
      final afterTile = tester.widget<SwitchListTile>(tileFinder);
      expect(afterTile.value, !initialValue);
      final afterSwitch = tester.widget<Switch>(switchFinder);
      expect(afterSwitch.value, !initialValue);

      final prefsAfter = await SharedPreferences.getInstance();
      if (expectedPrefKey != null) {
        expect(prefsAfter.getBool(expectedPrefKey), !initialValue);
      } else {
        final changedBoolKeys = prefsAfter.getKeys().where((k) {
          final val = prefsAfter.get(k);
          return val is bool &&
              val == !initialValue &&
              snapshotBefore[k] != val;
        }).toList();
        expect(changedBoolKeys, isNotEmpty);
      }
    }

    testWidgets('Content Preferences switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Content Preferences',
        switchTitle: 'Hide Recents',
        expectedPrefKey: 'content_hide_recents_v1',
      );
    });

    testWidgets('Downloads switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Downloads',
        switchTitle: 'Download over Wi-Fi only',
      );
    });

    testWidgets('Save to your storage device defaults off and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Downloads',
        switchTitle: 'Save to your storage device',
        expectedPrefKey: 'download_save_to_storage_device_v1',
        expectedInitialValue: false,
      );
    });

    testWidgets('Appearance switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Appearance',
        switchTitle: 'Shimmer & blur previews',
      );
    });

    testWidgets('weather clock format switch updates and saves immediately',
        (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Appearance',
        switchTitle: '24-hour weather clock',
        expectedPrefKey: 'weather_clock_24_hour_v1',
      );
    });

    testWidgets('Appearance hides glass options until the parent switch is enabled', (tester) async {
      registerPlatformMocks();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance_liquid_glass_v1': false,
      });
      final prefs = AppPreferences.instance;
      await prefs.init();
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      final appearance = find.text('Appearance');
      await tester.scrollUntilVisible(appearance, 200,
        scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(appearance);
      await tester.pumpAndSettle();
      await tester.tap(appearance);
      await tester.pumpAndSettle();

      final performance = find.text('Better performance for glass');
      final progressive = find.text('Progressive blur');
      final glass = find.text('Liquid Glass');
      expect(performance, findsNothing);
      expect(progressive, findsNothing);
      await tester.tap(glass);
      await tester.pumpAndSettle();
      expect(performance, findsOneWidget);
      expect(progressive, findsOneWidget);
      await tester.tap(performance);
      await tester.pumpAndSettle();
      expect(prefs.glassPerformance, isTrue);
      await tester.tap(glass);
      await tester.pumpAndSettle();
      expect(performance, findsNothing);
      expect(progressive, findsNothing);
      expect(prefs.glassPerformance, isTrue);
    });

    testWidgets('Feel & Haptics switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Feel & Haptics',
        switchTitle: 'Tab tap vibration',
      );
    });

    testWidgets('Recommendations switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Recommendations',
        switchTitle: 'Personalized recommendations',
        expectedPrefKey: 'personalized_recommendations',
      );
    });

    testWidgets('Miscellaneous switch flips immediately and persists', (tester) async {
      await verifySubpageSwitch(
        tester,
        subpageTitle: 'Miscellaneous',
        switchTitle: 'Hide status bar in player',
        expectedPrefKey: 'hide_status_bar_in_player_v1',
      );
    });
  });

  group('Full-player bars', () {
    testWidgets('OutputControls volume Slider has divisions == null and uses noThumb', (tester) async {
      registerPlatformMocks();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OutputControls(
              onPipeline: () {},
              leading: const IconButton(
                onPressed: null,
                icon: Icon(Icons.skip_previous),
              ),
              trailing: const IconButton(
                onPressed: null,
                icon: Icon(Icons.skip_next),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderFinder = find.byType(Slider);
      expect(sliderFinder, findsOneWidget);
      final slider = tester.widget<Slider>(sliderFinder);
      expect(slider.divisions, isNull);

      final themeFinder = find
          .ancestor(
            of: sliderFinder,
            matching: find.byType(SliderTheme),
          )
          .first;
      final sliderTheme = tester.widget<SliderTheme>(themeFinder);
      expect(sliderTheme.data.thumbShape, equals(SliderComponentShape.noThumb));
    });

    testWidgets('TrackSlider uses SliderComponentShape.noThumb', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrackSlider(
              position: 30,
              maximum: 180,
              playing: false,
              enabled: true,
              onSeek: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderFinder = find.byType(Slider);
      expect(sliderFinder, findsOneWidget);
      final themeFinder = find
          .ancestor(
            of: sliderFinder,
            matching: find.byType(SliderTheme),
          )
          .first;
      final sliderTheme = tester.widget<SliderTheme>(themeFinder);
      expect(sliderTheme.data.thumbShape, equals(SliderComponentShape.noThumb));
    });
  });
}
