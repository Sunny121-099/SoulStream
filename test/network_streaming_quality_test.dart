import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/network_streaming_quality.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('separate saved ceilings, conservative unknown network and Data Saver cap', () async {
    SharedPreferences.setMockInitialValues({'soulstream_stream_quality_v2': 'medium'});
    var store = NetworkStreamingQualityStore(await SharedPreferences.getInstance());
    expect(store.load().wifi, StreamingTier.medium);
    expect(store.load().mobile, StreamingTier.medium);
    expect(await store.save(StreamingNetwork.wifi, StreamingTier.lossless), isTrue);
    expect(await store.save(StreamingNetwork.mobile, StreamingTier.low), isTrue);
    store = NetworkStreamingQualityStore(await SharedPreferences.getInstance());
    final config = store.load();
    expect(config.ceiling(StreamingNetwork.wifi, dataSaver: false), StreamingTier.lossless);
    expect(config.ceiling(StreamingNetwork.unknown, dataSaver: false), StreamingTier.low);
    expect(config.ceiling(StreamingNetwork.wifi, dataSaver: true), StreamingTier.low);
    expect(store.load().wifi, StreamingTier.lossless);
  });

  test('tries chosen tier first and never exceeds it', () {
    const config = NetworkStreamingQuality(wifi: StreamingTier.lossless, mobile: StreamingTier.high);
    expect(config.fallbackOrder(StreamingNetwork.wifi, dataSaver: false),
        [StreamingTier.lossless, StreamingTier.high, StreamingTier.medium, StreamingTier.low]);
    expect(config.fallbackOrder(StreamingNetwork.mobile, dataSaver: false),
        [StreamingTier.high, StreamingTier.medium, StreamingTier.low]);
    expect(config.choose(<StreamingTier?>[null, StreamingTier.medium, StreamingTier.lossless], (v) => v,
        network: StreamingNetwork.mobile, dataSaver: false), StreamingTier.medium);
    expect(config.choose([StreamingTier.high], (v) => v,
        network: StreamingNetwork.mobile, dataSaver: true), isNull);
    expect(NetworkStreamingQuality.estimatedAudioMBPerHour(49), closeTo(22.05, .01));
  });
}
