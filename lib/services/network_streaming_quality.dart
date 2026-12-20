import 'package:shared_preferences/shared_preferences.dart';

/// User preference, not a claim about the stream that actually played.
enum StreamingTier { low, medium, high, lossless }

enum StreamingNetwork { wifi, mobile, unknown }

class NetworkStreamingQuality {
  const NetworkStreamingQuality({required this.wifi, required this.mobile});
  final StreamingTier wifi;
  final StreamingTier mobile;

  StreamingTier ceiling(
    StreamingNetwork network, {
    required bool dataSaver,
  }) {
    if (dataSaver) return StreamingTier.low;
    return network == StreamingNetwork.wifi ? wifi : mobile;
  }

  List<StreamingTier> fallbackOrder(
    StreamingNetwork network, {
    required bool dataSaver,
  }) =>
      StreamingTier.values
          .take(ceiling(network, dataSaver: dataSaver).index + 1)
          .toList(growable: false)
          .reversed
          .toList(growable: false);

  /// Filters *existing resolved* audio descriptors. Never contacts a provider,
  /// treats an unknown source as Lossless, or falls upward past the ceiling.
  T? choose<T>(
    Iterable<T> available,
    StreamingTier? Function(T) classification, {
    required StreamingNetwork network,
    required bool dataSaver,
  }) {
    final firstForTier = <StreamingTier, T>{};
    for (final stream in available) {
      final tier = classification(stream);
      if (tier != null) firstForTier.putIfAbsent(tier, () => stream);
    }
    for (final tier in fallbackOrder(network, dataSaver: dataSaver)) {
      final stream = firstForTier[tier];
      if (stream != null) return stream;
    }
    return null;
  }

  /// Decimal MB/hour of audio only. Never a measurement of total mobile usage.
  static double estimatedAudioMBPerHour(double kbps) => kbps * .45;
}

class NetworkStreamingQualityStore {
  NetworkStreamingQualityStore(this._prefs);
  final SharedPreferences _prefs;

  static const wifiKey = 'soulstream_wifi_stream_quality_v1';
  static const mobileKey = 'soulstream_mobile_stream_quality_v1';
  static const _legacy = 'soulstream_stream_quality_v2';

  StreamingTier? _read(String key) {
    final value = _prefs.getString(key);
    for (final quality in StreamingTier.values) {
      if (quality.name == value) return quality;
    }
    return null;
  }

  NetworkStreamingQuality load() {
    final old = _read(_legacy);
    return NetworkStreamingQuality(
      wifi: _read(wifiKey) ?? old ?? StreamingTier.high,
      mobile: _read(mobileKey) ?? old ?? StreamingTier.low,
    );
  }

  Future<bool> save(StreamingNetwork network, StreamingTier quality) {
    final key = switch (network) {
      StreamingNetwork.wifi => wifiKey,
      StreamingNetwork.mobile => mobileKey,
      StreamingNetwork.unknown => throw ArgumentError.value(network, 'network'),
    };
    return _prefs.setString(key, quality.name);
  }
}
