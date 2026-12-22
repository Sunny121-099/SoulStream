import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/playback_engine_config.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/settings_registry.dart';
import 'package:soulstream/services/youtube_api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Playback (1-13) deterministic logic', () {
    test('EqualPowerCrossfade.gains preserves equal-power energy across t', () {
      for (final t in <double>[0.0, 0.25, 0.5, 0.75, 1.0]) {
        final g = EqualPowerCrossfade.gains(t);
        final powerSum = g.outgoing * g.outgoing + g.incoming * g.incoming;
        expect(powerSum, closeTo(1.0, 1e-6));
      }
      final start = EqualPowerCrossfade.gains(0.0);
      expect(start.outgoing, closeTo(1.0, 1e-6));
      expect(start.incoming, closeTo(0.0, 1e-6));

      final end = EqualPowerCrossfade.gains(1.0);
      expect(end.outgoing, closeTo(0.0, 1e-6));
      expect(end.incoming, closeTo(1.0, 1e-6));
    });

    test('LoudnessNormalizer.computeGainDb handles null, clamp, and peak protection', () {
      expect(
        LoudnessNormalizer.computeGainDb(trackLoudnessLufs: null),
        0.0,
      );
      expect(
        LoudnessNormalizer.computeGainDb(trackLoudnessLufs: double.nan),
        0.0,
      );

      expect(
        LoudnessNormalizer.computeGainDb(trackLoudnessLufs: 5.0),
        -12.0,
      );
      expect(
        LoudnessNormalizer.computeGainDb(trackLoudnessLufs: -30.0),
        6.0,
      );
      expect(
        LoudnessNormalizer.computeGainDb(trackLoudnessLufs: -18.0),
        4.0,
      );

      final nearFullScale = LoudnessNormalizer.computeGainDb(
        trackLoudnessLufs: -20.0,
        trackPeakLinear: 0.99,
      );
      final maxSafeDb = 20.0 * (math.log(1.0 / 0.99) / math.ln10);
      expect(nearFullScale, lessThanOrEqualTo(maxSafeDb + 1e-6));
      expect(nearFullScale, lessThan(6.0));

      expect(
        LoudnessNormalizer.computeGainDb(
          trackLoudnessLufs: -20.0,
          trackPeakLinear: 1.0,
        ),
        closeTo(0.0, 1e-6),
      );
    });

    test('SleepTimerFade.gainForRemaining ramps smoothly over final 30s', () {
      expect(
        SleepTimerFade.gainForRemaining(const Duration(seconds: 45)),
        1.0,
      );
      expect(
        SleepTimerFade.gainForRemaining(const Duration(seconds: 15)),
        closeTo(0.5, 1e-6),
      );
      expect(
        SleepTimerFade.gainForRemaining(Duration.zero),
        0.0,
      );
    });

    test('SevenBandEqConfig exposes 7 bands, tone contribution, headroom clamp, and Flat preset', () {
      expect(SevenBandEqConfig.centerFrequenciesHz.length, 7);
      expect(SevenBandEqConfig.presets['Flat'], List<double>.filled(7, 0.0));

      final flat = SevenBandEqConfig();
      expect(flat.presetName, 'Flat');
      expect(flat.bandsDb.length, 7);
      expect(flat.effectiveBandGainsDb(), List<double>.filled(7, 0.0));

      final toned = SevenBandEqConfig(bassDb: 4.0, trebleDb: 4.0);
      final tonedGains = toned.effectiveBandGainsDb();
      expect(tonedGains[0], closeTo(4.0, 1e-6));
      expect(tonedGains[1], closeTo(2.8, 1e-6));
      expect(tonedGains[2], closeTo(1.2, 1e-6));
      expect(tonedGains[3], closeTo(0.0, 1e-6));
      expect(tonedGains[4], closeTo(1.2, 1e-6));
      expect(tonedGains[5], closeTo(2.8, 1e-6));
      expect(tonedGains[6], closeTo(4.0, 1e-6));

      final boosted = SevenBandEqConfig(
        bandsDb: const <double>[10.0, 10.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        bassDb: 6.0,
      );
      final clamped = boosted.effectiveBandGainsDb(maxBoostClamp: 12.0);
      for (final g in clamped) {
        expect(g, lessThanOrEqualTo(12.0 + 1e-6));
        expect(g, greaterThanOrEqualTo(-12.0 - 1e-6));
      }
      expect(clamped[0], closeTo(12.0, 1e-6));
    });

    test('SilenceDetector.findSustainedSilenceRanges detects 1500ms gap with margin and preserves 400ms pause', () {
      final envelope = <double>[
        ...List<double>.filled(5, 0.25),
        ...List<double>.filled(15, 0.0001),
        ...List<double>.filled(5, 0.25),
        ...List<double>.filled(4, 0.0001),
        ...List<double>.filled(5, 0.25),
      ];

      final ranges = SilenceDetector.findSustainedSilenceRanges(
        envelope,
        frameMs: 100,
        thresholdDb: -48.0,
        minSilenceMs: 1000,
        marginMs: 120,
      );

      expect(ranges.length, 1);
      expect(ranges.first.start, const Duration(milliseconds: 620));
      expect(ranges.first.end, const Duration(milliseconds: 1880));
    });

    test('AutomixAnalyzer.analyzeEnvelope returns low confidence on flat/silent envelope without faking beat match', () {
      final silent = List<double>.filled(64, 0.0);
      final silentResult = AutomixAnalyzer.analyzeEnvelope(silent, frameMs: 20);
      expect(silentResult.confidence, lessThan(0.65));
      expect(silentResult.bpm, isNull);
      expect(silentResult.exitPoint, isNull);
      expect(silentResult.entryPoint, isNull);

      final flat = List<double>.filled(64, 0.5);
      final flatResult = AutomixAnalyzer.analyzeEnvelope(flat, frameMs: 20);
      expect(flatResult.confidence, lessThan(0.65));
      expect(flatResult.bpm, isNull);
      expect(flatResult.exitPoint, isNull);
      expect(flatResult.entryPoint, isNull);
    });
  });

  group('PlaybackConflictResolver.resolve arbitration', () {
    const capableRoute = AudioRouteSnapshot(
      deviceName: 'USB Hi-Fi DAC',
      routeType: AudioRouteType.usb,
      isUsbDac: true,
      supportsFloat32Pcm: true,
      supportsBitPerfect: true,
      supportsSpatializer: true,
      supportsAtmosDecoder: true,
    );

    const speakerRoute = AudioRouteSnapshot(
      deviceName: 'Phone Speaker',
      routeType: AudioRouteType.speaker,
      isPhoneSpeaker: true,
    );

    const bluetoothRoute = AudioRouteSnapshot(
      deviceName: 'Bluetooth Headphones',
      routeType: AudioRouteType.bluetooth,
      supportsSpatializer: true,
    );

    test('Bit-Perfect Active suspends EQ, loudness, skip silence, fades, crossfade, Automix, and spatial, and restores when Off', () {
      final bitPerfectOn = PlaybackConflictResolver.resolve(
        route: capableRoute,
        bitPerfectRequested: true,
        bitPerfectConfirmed: true,
        spatialAudioRequested: true,
        spatialConfirmed: true,
        eqEnabled: true,
        loudnessEnabled: true,
        skipSilenceEnabled: true,
        fadesEnabled: true,
        manualCrossfadeSeconds: 5.0,
        automixEnabled: true,
        automixModelInstalled: true,
        beatConfidence: 0.9,
      );

      expect(bitPerfectOn.bitPerfectState, BitPerfectState.active);
      expect(bitPerfectOn.eqActive, isFalse);
      expect(bitPerfectOn.eqReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.loudnessActive, isFalse);
      expect(bitPerfectOn.loudnessReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.skipSilenceActive, isFalse);
      expect(bitPerfectOn.skipSilenceReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.fadesActive, isFalse);
      expect(bitPerfectOn.fadesReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.crossfadeActive, isFalse);
      expect(bitPerfectOn.effectiveCrossfadeSeconds, 0.0);
      expect(bitPerfectOn.crossfadeReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.automixActive, isFalse);
      expect(bitPerfectOn.automixReason, PlaybackConflictResolver.bitPerfectSuspensionReason);
      expect(bitPerfectOn.spatialAudioState, SpatialAudioState.unavailable);
      expect(bitPerfectOn.spatialAudioReason, PlaybackConflictResolver.bitPerfectSuspensionReason);

      final bitPerfectOff = PlaybackConflictResolver.resolve(
        route: capableRoute,
        bitPerfectRequested: false,
        spatialAudioRequested: true,
        spatialConfirmed: true,
        eqEnabled: true,
        loudnessEnabled: true,
        skipSilenceEnabled: true,
        fadesEnabled: true,
        manualCrossfadeSeconds: 5.0,
        automixEnabled: false,
      );

      expect(bitPerfectOff.bitPerfectState, BitPerfectState.off);
      expect(bitPerfectOff.eqActive, isTrue);
      expect(bitPerfectOff.eqReason, isNull);
      expect(bitPerfectOff.loudnessActive, isTrue);
      expect(bitPerfectOff.loudnessReason, isNull);
      expect(bitPerfectOff.skipSilenceActive, isTrue);
      expect(bitPerfectOff.skipSilenceReason, isNull);
      expect(bitPerfectOff.fadesActive, isTrue);
      expect(bitPerfectOff.fadesReason, isNull);
      expect(bitPerfectOff.crossfadeActive, isTrue);
      expect(bitPerfectOff.effectiveCrossfadeSeconds, 5.0);
      expect(bitPerfectOff.crossfadeReason, isNull);
      expect(bitPerfectOff.spatialAudioState, SpatialAudioState.active);
      expect(bitPerfectOff.spatialAudioReason, isNull);
    });

    test('Phone-speaker exception disables loudness on speaker and enables on Bluetooth/USB', () {
      final onSpeaker = PlaybackConflictResolver.resolve(
        route: speakerRoute,
        loudnessEnabled: true,
        disableOnSpeaker: true,
      );
      expect(onSpeaker.loudnessActive, isFalse);
      expect(onSpeaker.loudnessReason, PlaybackConflictResolver.loudnessSpeakerReason);

      final onBluetooth = PlaybackConflictResolver.resolve(
        route: bluetoothRoute,
        loudnessEnabled: true,
        disableOnSpeaker: true,
      );
      expect(onBluetooth.loudnessActive, isTrue);
      expect(onBluetooth.loudnessReason, isNull);

      final onUsb = PlaybackConflictResolver.resolve(
        route: capableRoute,
        loudnessEnabled: true,
        disableOnSpeaker: true,
      );
      expect(onUsb.loudnessActive, isTrue);
      expect(onUsb.loudnessReason, isNull);
    });

    test('A preference and decoder cannot verify an active Dolby or USB stream', () {
      final state = PlaybackConflictResolver.resolve(route: capableRoute,
        dolbyAtmosRequested: true, bitPerfectRequested: true, eqEnabled: true,
        automixEnabled: true, manualCrossfadeSeconds: 4, skipSilenceEnabled: true);
      expect(state.dolbyAtmosState, DolbyAtmosState.unavailable);
      expect(state.bitPerfectState, BitPerfectState.unavailable);
      expect(state.eqActive, isTrue);
      expect(state.skipSilenceActive, isTrue);
      expect(state.automixReason, contains('model'));
      expect(state.effectiveCrossfadeSeconds, 4);
      final rejected = PlaybackConflictResolver.resolve(route: capableRoute,
        spatialAudioRequested: true, dolbyAtmosRequested: true, authorizedAtmosStream: true,
        eqEnabled: true, eqFailure: 'Rejected by audio session');
      expect(rejected.spatialAudioState, SpatialAudioState.unavailable);
      expect(rejected.dolbyAtmosState, DolbyAtmosState.unavailable);
      expect(rejected.eqActive, isFalse);
      expect(rejected.eqReason, 'Rejected by audio session');
    });

    test('Dolby Atmos Active suspends secondary spatial audio', () {
      final state = PlaybackConflictResolver.resolve(
        route: capableRoute,
        dolbyAtmosRequested: true,
        authorizedAtmosStream: true,
        verifiedAtmosPath: true,
        spatialAudioRequested: true,
        spatialConfirmed: true,
      );
      expect(state.dolbyAtmosState, DolbyAtmosState.active);
      expect(state.spatialAudioState, SpatialAudioState.unavailable);
      expect(state.spatialAudioReason, PlaybackConflictResolver.dolbyAtmosSuspensionReason);
    });

    test('Automix falls back to manual crossfade when model is not installed', () {
      final state = PlaybackConflictResolver.resolve(
        route: bluetoothRoute,
        automixEnabled: true,
        automixModelInstalled: false,
        beatConfidence: 0.95,
        manualCrossfadeSeconds: 4.0,
      );
      expect(state.automixActive, isFalse);
      expect(state.automixReason, isNotNull);
      expect(state.crossfadeActive, isTrue);
      expect(state.effectiveCrossfadeSeconds, 4.0);
    });
  });

  group('Content Preferences (14-19) & SettingsRegistry', () {
    test('PlayerManager.isLikelyMusicVideo & isSafeAudioVersionMatch', () {
      final musicVideo = Song(
        id: 'yt_vid1',
        title: 'Midnight City (Official Music Video)',
        artist: 'M83',
        album: 'Hurry Up, Were Dreaming',
        imageUrl: '',
        audioUrl: Uri.https('music.' 'youtube.com', '/watch', <String, String>{'v': 'vid1'}).toString(),
        duration: const Duration(minutes: 4, seconds: 3),
        youtubeVideoId: 'vid1',
      );
      expect(PlayerManager.isLikelyMusicVideo(musicVideo), isTrue);

      const safeAudio = YouTubeVideoItem(
        videoId: 'vid2',
        title: 'Midnight City',
        channelTitle: 'M83',
        thumbnailUrl: '',
        duration: Duration(minutes: 4, seconds: 1),
      );
      expect(PlayerManager.isSafeAudioVersionMatch(musicVideo, safeAudio), isTrue);

      const liveVariant = YouTubeVideoItem(
        videoId: 'vid3',
        title: 'Midnight City (Live)',
        channelTitle: 'M83',
        thumbnailUrl: '',
        duration: Duration(minutes: 4, seconds: 5),
      );
      expect(PlayerManager.isSafeAudioVersionMatch(musicVideo, liveVariant), isFalse);

      const remixVariant = YouTubeVideoItem(
        videoId: 'vid4',
        title: 'Midnight City (Remix)',
        channelTitle: 'M83',
        thumbnailUrl: '',
        duration: Duration(minutes: 4, seconds: 2),
      );
      expect(PlayerManager.isSafeAudioVersionMatch(musicVideo, remixVariant), isFalse);
    });

    test('AppPreferences defaults safely (hideFindYourMood=true) and persists across init()', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = AppPreferences.instance;
      await prefs.init();

      expect(prefs.hideFindYourMood, isTrue);
      expect(prefs.outputPrecision, 'pcm16');
      expect(prefs.preferUsbDac, isFalse);
      expect(prefs.bitPerfectOutput, isFalse);
      expect(prefs.loudnessNormalization, isFalse);
      expect(prefs.disableLoudnessOnSpeaker, isTrue);
      expect(prefs.automixEnabled, isFalse);
      expect(prefs.automixPerformance, 'balanced');
      expect(prefs.spatialAudio, isFalse);
      expect(prefs.dolbyAtmos, isFalse);
      expect(prefs.eqEnabled, isFalse);
      expect(prefs.eqPreset, 'Flat');
      expect(prefs.eqBassDb, 0.0);
      expect(prefs.eqTrebleDb, 0.0);
      expect(prefs.eqBalance, 0.0);
      expect(prefs.preferMusicOnlyVersion, isTrue);
      expect(prefs.hideRecents, isFalse);
      expect(prefs.hideVideosFromHome, isTrue);
      expect(prefs.hideTopPicks, isFalse);
      expect(prefs.squareVideoThumbnails, isFalse);

      await prefs.setHideFindYourMood(false);
      await prefs.setBitPerfectOutput(true);
      await prefs.setOutputPrecision('float32');
      await prefs.setSquareVideoThumbnails(true);
      await prefs.setPreferMusicOnlyVersion(false);
      await prefs.setHideVideosFromHome(false);

      await prefs.init();
      expect(prefs.hideFindYourMood, isFalse);
      expect(prefs.bitPerfectOutput, isTrue);
      expect(prefs.outputPrecision, 'float32');
      expect(prefs.squareVideoThumbnails, isTrue);
      expect(prefs.preferMusicOnlyVersion, isFalse);
      expect(prefs.hideVideosFromHome, isFalse);
    });

    test('SettingsRegistry.search finds all key Playback and Content Preferences controls', () {
      for (final query in ['Sources', 'Data saver', 'Streaming quality', 'Download quality']) {
        expect(SettingsRegistry.search(query).first.category, SettingsCategory.playback);
      }
      expect(
        SettingsRegistry.search('crossfade').map((e) => e.id),
        contains('playback_crossfade'),
      );
      expect(
        SettingsRegistry.search('bit-perfect').map((e) => e.id),
        contains('playback_bit_perfect'),
      );
      expect(
        SettingsRegistry.search('USB DAC').map((e) => e.id),
        contains('playback_prefer_usb_dac'),
      );
      expect(
        SettingsRegistry.search('equalizer').map((e) => e.id),
        contains('playback_equalizer'),
      );
      expect(
        SettingsRegistry.search('dolby atmos').map((e) => e.id),
        contains('playback_dolby_atmos'),
      );
      expect(
        SettingsRegistry.search('automix').map((e) => e.id),
        contains('playback_automix'),
      );
      expect(
        SettingsRegistry.search('find your mood').map((e) => e.id),
        contains('content_hide_find_your_mood'),
      );
      expect(
        SettingsRegistry.search('square').map((e) => e.id),
        contains('content_square_video_thumbnails'),
      );
    });
  });
}
