import 'dart:math' as math;

enum OutputPrecision {
  pcm16,
  float32,
}

enum BitPerfectState {
  off,
  active,
  unavailable,
}

enum SpatialAudioState {
  off,
  active,
  unavailable,
}

enum DolbyAtmosState {
  off,
  active,
  unavailable,
}

enum AutomixPerformanceMode {
  batterySaver(maxWorkers: 1, lookAheadSeconds: 10, allowMetered: false),
  balanced(maxWorkers: 2, lookAheadSeconds: 20, allowMetered: false),
  highPerformance(maxWorkers: 4, lookAheadSeconds: 35, allowMetered: true);

  const AutomixPerformanceMode({
    required this.maxWorkers,
    required this.lookAheadSeconds,
    required this.allowMetered,
  });

  final int maxWorkers;
  final int lookAheadSeconds;
  final bool allowMetered;
}

enum AutomixModelStatus {
  missing,
  downloading,
  verifying,
  installed,
  blocked,
  error,
}

enum AudioRouteType {
  speaker,
  bluetooth,
  wired,
  usb,
  unknown,
}

class AudioRouteSnapshot {
  const AudioRouteSnapshot({
    required this.deviceName,
    required this.routeType,
    this.isPhoneSpeaker = false,
    this.isUsbDac = false,
    this.verifiedSampleRateHz,
    this.verifiedEncoding,
    this.supportsFloat32Pcm = false,
    this.supportsBitPerfect = false,
    this.supportsSpatializer = false,
    this.supportsAtmosDecoder = false,
    this.supportsAtmosPassthrough = false,
  });

  const AudioRouteSnapshot.unknown()
      : deviceName = 'Unknown',
        routeType = AudioRouteType.unknown,
        isPhoneSpeaker = false,
        isUsbDac = false,
        verifiedSampleRateHz = null,
        verifiedEncoding = null,
        supportsFloat32Pcm = false,
        supportsBitPerfect = false,
        supportsSpatializer = false,
        supportsAtmosDecoder = false,
        supportsAtmosPassthrough = false;

  final String deviceName;
  final AudioRouteType routeType;
  final bool isPhoneSpeaker;
  final bool isUsbDac;
  final int? verifiedSampleRateHz;
  final String? verifiedEncoding;
  final bool supportsFloat32Pcm;
  final bool supportsBitPerfect;
  final bool supportsSpatializer;
  final bool supportsAtmosDecoder;
  final bool supportsAtmosPassthrough;
}

class EffectivePlaybackState {
  const EffectivePlaybackState({
    required this.requestedOutputPrecision,
    required this.effectiveOutputPrecision,
    required this.bitPerfectRequested,
    required this.bitPerfectState,
    required this.spatialAudioRequested,
    required this.spatialAudioState,
    required this.dolbyAtmosRequested,
    required this.dolbyAtmosState,
    required this.eqRequested,
    required this.eqActive,
    required this.loudnessRequested,
    required this.loudnessActive,
    required this.skipSilenceRequested,
    required this.skipSilenceActive,
    required this.fadesRequested,
    required this.fadesActive,
    required this.requestedCrossfadeSeconds,
    required this.crossfadeActive,
    required this.effectiveCrossfadeSeconds,
    required this.automixRequested,
    required this.automixActive,
    this.outputPrecisionReason,
    this.bitPerfectReason,
    this.spatialAudioReason,
    this.dolbyAtmosReason,
    this.eqReason,
    this.loudnessReason,
    this.skipSilenceReason,
    this.fadesReason,
    this.crossfadeReason,
    this.automixReason,
    this.suspensionReasons = const <String, String>{},
  });

  final OutputPrecision requestedOutputPrecision;
  final OutputPrecision effectiveOutputPrecision;
  final bool bitPerfectRequested;
  final BitPerfectState bitPerfectState;
  final bool spatialAudioRequested;
  final SpatialAudioState spatialAudioState;
  final bool dolbyAtmosRequested;
  final DolbyAtmosState dolbyAtmosState;
  final bool eqRequested;
  final bool eqActive;
  final bool loudnessRequested;
  final bool loudnessActive;
  final bool skipSilenceRequested;
  final bool skipSilenceActive;
  final bool fadesRequested;
  final bool fadesActive;
  final double requestedCrossfadeSeconds;
  final bool crossfadeActive;
  final double effectiveCrossfadeSeconds;
  final bool automixRequested;
  final bool automixActive;

  final String? outputPrecisionReason;
  final String? bitPerfectReason;
  final String? spatialAudioReason;
  final String? dolbyAtmosReason;
  final String? eqReason;
  final String? loudnessReason;
  final String? skipSilenceReason;
  final String? fadesReason;
  final String? crossfadeReason;
  final String? automixReason;
  final Map<String, String> suspensionReasons;
}

class PlaybackConflictResolver {
  const PlaybackConflictResolver._();

  static const String bitPerfectSuspensionReason =
      'Suspended while Bit-Perfect output is active';
  static const String dolbyAtmosSuspensionReason =
      'Suspended while direct Dolby Atmos stream is active';
  static const String loudnessSpeakerReason = 'Disabled on phone speaker';
  static const double minAutomixBeatConfidence = 0.65;

  static EffectivePlaybackState resolve({
    required AudioRouteSnapshot route,
    OutputPrecision requestedOutputPrecision = OutputPrecision.pcm16,
    bool bitPerfectRequested = false,
    bool spatialAudioRequested = false,
    bool dolbyAtmosRequested = false,
    bool bitPerfectConfirmed = false,
    bool authorizedAtmosStream = false,
    bool verifiedAtmosPath = false,
    bool spatialConfirmed = false,
    String? outputFailure,
    String? spatialFailure,
    String? eqFailure,
    String? loudnessFailure,
    String? silenceFailure,
    String? atmosFailure,
    bool eqEnabled = false,
    bool loudnessEnabled = false,
    bool disableOnSpeaker = true,
    bool skipSilenceEnabled = false,
    bool fadesEnabled = false,
    double manualCrossfadeSeconds = 0.0,
    bool automixEnabled = false,
    bool automixModelInstalled = false,
    double beatConfidence = 0.0,
  }) {
    final reasons = <String, String>{};

    // 1. Output precision
    OutputPrecision effectiveOutputPrecision = requestedOutputPrecision;
    String? outputPrecisionReason;
    if (requestedOutputPrecision == OutputPrecision.float32 &&
        !route.supportsFloat32Pcm) {
      effectiveOutputPrecision = OutputPrecision.pcm16;
      outputPrecisionReason =
          'Float32 PCM is unavailable on the current audio route';
      reasons['outputPrecision'] = outputPrecisionReason;
    }

    // 2. Bit-Perfect state
    final BitPerfectState bitPerfectState;
    String? bitPerfectReason;
    if (!bitPerfectRequested) {
      bitPerfectState = BitPerfectState.off;
    } else if (!route.supportsBitPerfect || !bitPerfectConfirmed) {
      bitPerfectState = BitPerfectState.unavailable;
      bitPerfectReason = outputFailure ??
          'Bit-Perfect output is unavailable on the current audio route';
      reasons['bitPerfect'] = bitPerfectReason;
    } else {
      bitPerfectState = BitPerfectState.active;
    }

    // 3. Dolby Atmos state
    final DolbyAtmosState dolbyAtmosState;
    String? dolbyAtmosReason;
    if (!dolbyAtmosRequested) {
      dolbyAtmosState = DolbyAtmosState.off;
    } else if (bitPerfectState == BitPerfectState.active) {
      dolbyAtmosState = DolbyAtmosState.unavailable;
      dolbyAtmosReason = bitPerfectSuspensionReason;
      reasons['dolbyAtmos'] = dolbyAtmosReason;
    } else if (!authorizedAtmosStream || !verifiedAtmosPath ||
        !(route.supportsAtmosDecoder || route.supportsAtmosPassthrough)) {
      dolbyAtmosState = DolbyAtmosState.unavailable;
      dolbyAtmosReason = atmosFailure ?? (!authorizedAtmosStream
          ? 'Not available for this track'
          : !route.supportsAtmosDecoder && !route.supportsAtmosPassthrough
              ? 'Unsupported on this output' : 'Couldn’t verify');
      reasons['dolbyAtmos'] = dolbyAtmosReason;
    } else {
      dolbyAtmosState = DolbyAtmosState.active;
    }

    // 4. Spatial Audio state
    final SpatialAudioState spatialAudioState;
    String? spatialAudioReason;
    if (!spatialAudioRequested) {
      spatialAudioState = SpatialAudioState.off;
    } else if (bitPerfectState == BitPerfectState.active) {
      spatialAudioState = SpatialAudioState.unavailable;
      spatialAudioReason = bitPerfectSuspensionReason;
      reasons['spatialAudio'] = spatialAudioReason;
    } else if (dolbyAtmosState == DolbyAtmosState.active) {
      spatialAudioState = SpatialAudioState.unavailable;
      spatialAudioReason = dolbyAtmosSuspensionReason;
      reasons['spatialAudio'] = spatialAudioReason;
    } else if (!route.supportsSpatializer || !spatialConfirmed) {
      spatialAudioState = SpatialAudioState.unavailable;
      spatialAudioReason = spatialFailure ??
          'Spatial audio is unavailable on the current audio route';
      reasons['spatialAudio'] = spatialAudioReason;
    } else {
      spatialAudioState = SpatialAudioState.active;
    }

    // 5. PCM DSP features (EQ, Loudness, Skip Silence, Fades, Crossfade, Automix)
    final sanitizedCrossfadeSeconds =
        manualCrossfadeSeconds.isFinite && manualCrossfadeSeconds > 0.0
            ? manualCrossfadeSeconds
            : 0.0;

    bool eqActive = eqEnabled;
    String? eqReason;
    bool loudnessActive = loudnessEnabled;
    String? loudnessReason;
    bool skipSilenceActive = skipSilenceEnabled;
    String? skipSilenceReason;
    bool fadesActive = fadesEnabled;
    String? fadesReason;
    bool automixActive = false;
    String? automixReason;
    bool crossfadeActive = false;
    double effectiveCrossfadeSeconds = 0.0;
    String? crossfadeReason;

    if (bitPerfectState == BitPerfectState.active) {
      if (eqEnabled) {
        eqActive = false;
        eqReason = bitPerfectSuspensionReason;
        reasons['eq'] = eqReason;
      }
      if (loudnessEnabled) {
        loudnessActive = false;
        loudnessReason = bitPerfectSuspensionReason;
        reasons['loudness'] = loudnessReason;
      }
      if (skipSilenceEnabled) {
        skipSilenceActive = false;
        skipSilenceReason = bitPerfectSuspensionReason;
        reasons['skipSilence'] = skipSilenceReason;
      }
      if (fadesEnabled) {
        fadesActive = false;
        fadesReason = bitPerfectSuspensionReason;
        reasons['fades'] = fadesReason;
      }
      if (sanitizedCrossfadeSeconds > 0.0) {
        crossfadeActive = false;
        effectiveCrossfadeSeconds = 0.0;
        crossfadeReason = bitPerfectSuspensionReason;
        reasons['crossfade'] = crossfadeReason;
      }
      if (automixEnabled) {
        automixActive = false;
        automixReason = bitPerfectSuspensionReason;
        reasons['automix'] = automixReason;
      }
    } else if (dolbyAtmosState == DolbyAtmosState.active) {
      if (eqEnabled) {
        eqActive = false;
        eqReason = dolbyAtmosSuspensionReason;
        reasons['eq'] = eqReason;
      }
      if (loudnessEnabled) {
        loudnessActive = false;
        loudnessReason = dolbyAtmosSuspensionReason;
        reasons['loudness'] = loudnessReason;
      }
      if (skipSilenceEnabled) {
        skipSilenceActive = false;
        skipSilenceReason = dolbyAtmosSuspensionReason;
        reasons['skipSilence'] = skipSilenceReason;
      }
      if (fadesEnabled) {
        fadesActive = false;
        fadesReason = dolbyAtmosSuspensionReason;
        reasons['fades'] = fadesReason;
      }
      if (sanitizedCrossfadeSeconds > 0.0) {
        crossfadeActive = false;
        effectiveCrossfadeSeconds = 0.0;
        crossfadeReason = dolbyAtmosSuspensionReason;
        reasons['crossfade'] = crossfadeReason;
      }
      if (automixEnabled) {
        automixActive = false;
        automixReason = dolbyAtmosSuspensionReason;
        reasons['automix'] = automixReason;
      }
    } else {
      // Loudness speaker check
      if (loudnessEnabled && disableOnSpeaker && route.isPhoneSpeaker) {
        loudnessActive = false;
        loudnessReason = loudnessSpeakerReason;
        reasons['loudness'] = loudnessReason;
      }

      // Automix vs manual crossfade
      final canAutomix = automixEnabled &&
          automixModelInstalled &&
          beatConfidence >= minAutomixBeatConfidence;
      if (canAutomix) {
        automixActive = true;
        crossfadeActive = false;
        effectiveCrossfadeSeconds = 0.0;
        if (sanitizedCrossfadeSeconds > 0.0) {
          crossfadeReason = 'Overridden while Automix transition is active';
          reasons['crossfade'] = crossfadeReason;
        }
      } else {
        if (automixEnabled) {
          if (!automixModelInstalled) {
            automixReason = 'Automix model is not installed';
          } else {
            automixReason =
                'Beat match confidence below $minAutomixBeatConfidence; using fallback';
          }
          reasons['automix'] = automixReason;
        }
        if (sanitizedCrossfadeSeconds > 0.0) {
          crossfadeActive = true;
          effectiveCrossfadeSeconds = sanitizedCrossfadeSeconds;
        }
      }
    }

    if (eqActive && eqFailure != null) {
      eqActive = false;
      reasons['eq'] = eqReason = eqFailure;
    }
    if (loudnessActive && loudnessFailure != null) {
      loudnessActive = false;
      reasons['loudness'] = loudnessReason = loudnessFailure;
    }
    if (skipSilenceActive && silenceFailure != null) {
      skipSilenceActive = false;
      reasons['skipSilence'] = skipSilenceReason = silenceFailure;
    }
    return EffectivePlaybackState(
      requestedOutputPrecision: requestedOutputPrecision,
      effectiveOutputPrecision: effectiveOutputPrecision,
      bitPerfectRequested: bitPerfectRequested,
      bitPerfectState: bitPerfectState,
      spatialAudioRequested: spatialAudioRequested,
      spatialAudioState: spatialAudioState,
      dolbyAtmosRequested: dolbyAtmosRequested,
      dolbyAtmosState: dolbyAtmosState,
      eqRequested: eqEnabled,
      eqActive: eqActive,
      loudnessRequested: loudnessEnabled,
      loudnessActive: loudnessActive,
      skipSilenceRequested: skipSilenceEnabled,
      skipSilenceActive: skipSilenceActive,
      fadesRequested: fadesEnabled,
      fadesActive: fadesActive,
      requestedCrossfadeSeconds: sanitizedCrossfadeSeconds,
      crossfadeActive: crossfadeActive,
      effectiveCrossfadeSeconds: effectiveCrossfadeSeconds,
      automixRequested: automixEnabled,
      automixActive: automixActive,
      outputPrecisionReason: outputPrecisionReason,
      bitPerfectReason: bitPerfectReason,
      spatialAudioReason: spatialAudioReason,
      dolbyAtmosReason: dolbyAtmosReason,
      eqReason: eqReason,
      loudnessReason: loudnessReason,
      skipSilenceReason: skipSilenceReason,
      fadesReason: fadesReason,
      crossfadeReason: crossfadeReason,
      automixReason: automixReason,
      suspensionReasons: Map<String, String>.unmodifiable(reasons),
    );
  }
}

class EqualPowerCrossfade {
  const EqualPowerCrossfade._();

  static ({double outgoing, double incoming}) gains(double t) {
    final clamped = t.isNaN ? 0.0 : t.clamp(0.0, 1.0).toDouble();
    final angle = clamped * (math.pi / 2.0);
    final outgoing = math.cos(angle).clamp(0.0, 1.0).toDouble();
    final incoming = math.sin(angle).clamp(0.0, 1.0).toDouble();
    return (outgoing: outgoing, incoming: incoming);
  }
}

class LoudnessNormalizer {
  const LoudnessNormalizer._();

  static const double minGainDb = -12.0;
  static const double maxGainDb = 6.0;

  static double computeGainDb({
    double? trackLoudnessLufs,
    double? trackPeakLinear,
    double targetLufs = -14.0,
  }) {
    if (trackLoudnessLufs == null || trackLoudnessLufs.isNaN) {
      return 0.0;
    }

    var gainDb = (targetLufs - trackLoudnessLufs).clamp(minGainDb, maxGainDb);
    if (trackPeakLinear != null &&
        trackPeakLinear.isFinite &&
        trackPeakLinear > 0.0) {
      final maxSafeGainDb = 20.0 * (math.log(1.0 / trackPeakLinear) / math.ln10);
      if (gainDb > maxSafeGainDb) {
        gainDb = maxSafeGainDb.clamp(minGainDb, maxGainDb);
      }
    }
    return gainDb.toDouble();
  }
}

class SleepTimerFade {
  const SleepTimerFade._();

  static double gainForRemaining(
    Duration remaining, {
    Duration fadeWindow = const Duration(seconds: 30),
  }) {
    if (remaining <= Duration.zero) {
      return 0.0;
    }
    if (fadeWindow <= Duration.zero || remaining >= fadeWindow) {
      return 1.0;
    }
    final ratio = remaining.inMicroseconds / fadeWindow.inMicroseconds;
    return ratio.clamp(0.0, 1.0).toDouble();
  }
}

class SevenBandEqConfig {
  SevenBandEqConfig({
    List<double>? bandsDb,
    this.bassDb = 0.0,
    this.trebleDb = 0.0,
    this.balance = 0.0,
    this.presetName = 'Flat',
  }) : bandsDb = List<double>.unmodifiable(
          (bandsDb != null && bandsDb.length == centerFrequenciesHz.length)
              ? bandsDb
              : List<double>.filled(centerFrequenciesHz.length, 0.0),
        );

  static const List<int> centerFrequenciesHz = <int>[
    60,
    150,
    400,
    1000,
    2400,
    6000,
    15000,
  ];

  static const Map<String, List<double>> presets = <String, List<double>>{
    'Flat': <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    'Bass Boost': <double>[5.5, 4.0, 2.0, 0.0, 0.0, 0.5, 1.0],
    'Vocal': <double>[-2.0, -1.0, 1.5, 3.5, 3.0, 1.5, 0.0],
    'Acoustic': <double>[2.0, 1.5, 0.5, 1.0, 2.0, 2.5, 1.5],
    'Electronic': <double>[4.5, 3.0, 0.5, -1.0, 1.5, 3.5, 4.0],
    'Late Night': <double>[-3.0, -1.5, 0.5, 2.0, 1.5, -1.0, -2.5],
  };

  final List<double> bandsDb;
  final double bassDb;
  final double trebleDb;
  final double balance;
  final String presetName;

  double get clampedBalance => balance.clamp(-1.0, 1.0).toDouble();

  List<double> effectiveBandGainsDb({double maxBoostClamp = 12.0}) {
    const bassWeights = <double>[1.0, 0.7, 0.3, 0.0, 0.0, 0.0, 0.0];
    const trebleWeights = <double>[0.0, 0.0, 0.0, 0.0, 0.3, 0.7, 1.0];
    const minCutDb = -12.0;

    final raw = List<double>.generate(centerFrequenciesHz.length, (i) {
      return bandsDb[i] +
          (bassDb * bassWeights[i]) +
          (trebleDb * trebleWeights[i]);
    });

    double maxBoost = 0.0;
    for (final value in raw) {
      if (value > maxBoost) {
        maxBoost = value;
      }
    }

    final headroomOffset =
        maxBoost > maxBoostClamp ? (maxBoost - maxBoostClamp) : 0.0;

    return List<double>.unmodifiable(
      raw.map((value) {
        final protected = value - headroomOffset;
        return protected.clamp(minCutDb, maxBoostClamp).toDouble();
      }),
    );
  }
}

class SilenceDetector {
  const SilenceDetector._();

  static List<({Duration start, Duration end})> findSustainedSilenceRanges(
    List<double> rmsEnvelope, {
    required int frameMs,
    double thresholdDb = -48.0,
    int minSilenceMs = 1000,
    int marginMs = 120,
  }) {
    if (rmsEnvelope.isEmpty || frameMs <= 0) {
      return const <({Duration start, Duration end})>[];
    }

    final ranges = <({Duration start, Duration end})>[];
    int? runStartFrame;

    void flushRun(int endFrameExclusive) {
      if (runStartFrame == null) return;
      final startMs = runStartFrame! * frameMs;
      final endMs = endFrameExclusive * frameMs;
      final durationMs = endMs - startMs;
      if (durationMs >= minSilenceMs) {
        final trimmedStartMs = startMs + marginMs;
        final trimmedEndMs = endMs - marginMs;
        if (trimmedEndMs > trimmedStartMs) {
          ranges.add((
            start: Duration(milliseconds: trimmedStartMs),
            end: Duration(milliseconds: trimmedEndMs),
          ));
        }
      }
      runStartFrame = null;
    }

    for (var i = 0; i < rmsEnvelope.length; i++) {
      final rms = rmsEnvelope[i];
      final safeRms = rms.isFinite && rms > 1e-12 ? rms : 1e-12;
      final db = 20.0 * (math.log(safeRms) / math.ln10);
      if (db < thresholdDb) {
        runStartFrame ??= i;
      } else {
        flushRun(i);
      }
    }
    flushRun(rmsEnvelope.length);

    return List<({Duration start, Duration end})>.unmodifiable(ranges);
  }
}

class AutomixAnalyzer {
  const AutomixAnalyzer._();

  static const double minConfidence = 0.65;

  static ({
    double? bpm,
    double confidence,
    Duration? exitPoint,
    Duration? entryPoint,
  }) analyzeEnvelope(
    List<double> energyFrames, {
    required int frameMs,
  }) {
    if (energyFrames.length < 8 || frameMs <= 0) {
      return (bpm: null, confidence: 0.0, exitPoint: null, entryPoint: null);
    }

    final onset = List<double>.filled(energyFrames.length, 0.0);
    double maxOnset = 0.0;
    for (var i = 1; i < energyFrames.length; i++) {
      final prev = energyFrames[i - 1].isFinite ? energyFrames[i - 1] : 0.0;
      final curr = energyFrames[i].isFinite ? energyFrames[i] : 0.0;
      final diff = curr > prev ? curr - prev : 0.0;
      onset[i] = diff;
      if (diff > maxOnset) {
        maxOnset = diff;
      }
    }

    if (maxOnset <= 1e-9) {
      return (bpm: null, confidence: 0.0, exitPoint: null, entryPoint: null);
    }

    for (var i = 0; i < onset.length; i++) {
      onset[i] /= maxOnset;
    }

    double zeroLagEnergy = 0.0;
    for (final v in onset) {
      zeroLagEnergy += v * v;
    }
    if (zeroLagEnergy <= 1e-9) {
      return (bpm: null, confidence: 0.0, exitPoint: null, entryPoint: null);
    }

    final minLag = math.max(1, (60000 / (180 * frameMs)).round());
    final maxLag = math.min(
      onset.length ~/ 2,
      (60000 / (60 * frameMs)).round(),
    );

    if (maxLag < minLag) {
      return (bpm: null, confidence: 0.0, exitPoint: null, entryPoint: null);
    }

    int? bestLag;
    double bestScore = 0.0;
    for (var lag = minLag; lag <= maxLag; lag++) {
      double dot = 0.0;
      for (var i = lag; i < onset.length; i++) {
        dot += onset[i] * onset[i - lag];
      }
      final score = (dot / zeroLagEnergy).clamp(0.0, 1.0).toDouble();
      if (score > bestScore) {
        bestScore = score;
        bestLag = lag;
      }
    }

    if (bestLag == null || bestScore < minConfidence) {
      return (
        bpm: null,
        confidence: bestScore,
        exitPoint: null,
        entryPoint: null,
      );
    }

    final bpm = 60000.0 / (bestLag * frameMs);
    var entryIdx = 0;
    for (var i = 0; i < energyFrames.length; i++) {
      if (energyFrames[i] >= 0.25) {
        entryIdx = i;
        break;
      }
    }
    var exitIdx = energyFrames.length - 1;
    for (var i = energyFrames.length - 1; i >= 0; i--) {
      if (energyFrames[i] >= 0.25) {
        exitIdx = i;
        break;
      }
    }

    return (
      bpm: bpm,
      confidence: bestScore,
      exitPoint: Duration(milliseconds: exitIdx * frameMs),
      entryPoint: Duration(milliseconds: entryIdx * frameMs),
    );
  }
}

class AutomixModelInfo {
  const AutomixModelInfo({
    required this.version,
    required this.sha256Checksum,
    required this.sizeBytes,
    this.blockerReason =
        'No licensed, redistributable Automix model artifact URL is configured yet',
  });

  static const AutomixModelInfo defaultPinned = AutomixModelInfo(
    version: '1.0.0-pinned',
    sha256Checksum: 'unconfigured',
    sizeBytes: 0,
  );

  final String version;
  final String sha256Checksum;
  final int sizeBytes;
  final String blockerReason;
}
