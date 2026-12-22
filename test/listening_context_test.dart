import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/gemini_activity_screen.dart';
import 'package:soulstream/services/listening_context.dart';
import 'package:soulstream/services/recommendation_copy.dart';
import 'package:soulstream/services/youtube_api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'Recommendation copy uses unique captions and expires with the time slot',
      () {
    final copy = RecommendationCopy.instance;
    addTearDown(copy.clear);
    const first = YouTubeVideoItem(
      videoId: 'first',
      title: 'First song',
      channelTitle: 'Example',
      thumbnailUrl: '',
    );
    const second = YouTubeVideoItem(
      videoId: 'second',
      title: 'Second song',
      channelTitle: 'Example',
      thumbnailUrl: '',
    );
    final morning = DateTime(2026, 12, 3, 10);
    final afternoon = DateTime(2026, 12, 3, 14);
    copy.updateFromRanking({
      'headline': 'A quieter morning',
      'captions': [
        {'index': 0, 'line': 'A familiar melody'},
        {'index': 1, 'line': 'A familiar melody'},
      ],
    }, const [
      first,
      second
    ], morning);
    expect(copy.headline(morning), 'A quieter morning');
    expect(copy.track(first, 0, now: morning), 'A familiar melody');
    expect(copy.track(second, 1, now: morning), isNot('A familiar melody'));
    expect(copy.headline(afternoon), isNot('A quieter morning'));
    expect(copy.track(first, 0, now: afternoon), isNot('A familiar melody'));
  });

  test('Soul default on; weather follows permission until explicit opt-out', () async {
    SharedPreferences.setMockInitialValues({});
    var allowed = false;
    final context = ListeningContext(locationPermissionCheck: () async => allowed);
    addTearDown(context.dispose);
    await context.ready;
    expect(context.enabled, isTrue);
    expect(context.useLocation, isFalse);
    allowed = true;
    await context.refreshLocationPermission();
    expect(context.useLocation, isTrue);
    await context.setUseLocation(false);
    await context.refreshLocationPermission();
    expect(context.useLocation, isFalse);
    final restored = ListeningContext(locationPermissionCheck: () async => true);
    addTearDown(restored.dispose);
    await restored.ready;
    expect(restored.useLocation, isFalse);
    await context.setEnabled(false);
    final disabled = ListeningContext(locationPermissionCheck: () async => true);
    addTearDown(disabled.dispose);
    await disabled.ready;
    expect(disabled.enabled, isFalse);
  });
  test('the default mobile build connects to Soul and saves chosen artists',
      () async {
    SharedPreferences.setMockInitialValues({});
    final context = ListeningContext();
    addTearDown(context.dispose);
    await context.ready;
    expect(context.hasAiBackend, isTrue);
    await context
        .setPreferredArtists(' Asha, asha, Sid\nShreya, Anirudh, Karan');
    expect(context.preferredArtists, ['Asha', 'Sid', 'Shreya', 'Anirudh']);
    final restored = ListeningContext();
    addTearDown(restored.dispose);
    await restored.ready;
    expect(restored.preferredArtists, context.preferredArtists);
  });

  test('Soul chat sends recent context after opt-in and reads a grounded query',
      () async {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': false});
    final context = ListeningContext(backendUrl: 'https://moods.example.test');
    addTearDown(context.dispose);
    const previous = ['Hindi songs for my drive'];
    Future<({String text, String query})?> ask() => context.chatAboutMusic(
      'Make it quieter',
      artists: ['Example artist'],
      previous: previous,
      lastQuery: 'Hindi road trip',
    );
    expect(await ask(), isNull);
    await context.setEnabled(true);
    final answer = await http.runWithClient(
      ask,
      () => MockClient((request) async {
        expect(request.url.path, '/v1/auto-moods/chat');
        final body = jsonDecode(request.body) as Map;
        expect(body['previous'], previous);
        expect(body['last_query'], 'Hindi road trip');
        expect(body['artists'], ['Example artist']);
        return http.Response('{"reply":"A slower set for your drive.","query":"quiet Hindi acoustic"}', 200);
      }),
    );
    expect(answer?.text, 'A slower set for your drive.');
    expect(answer?.query, 'quiet Hindi acoustic');
  });

  test('Context ranking accepts only catalog candidates and keeps local picks',
      () async {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': false});
    const channel = MethodChannel('com.soulstream.app/local_audio');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            channel,
            (call) async => switch (call.method) {
                  'getListeningDevice' => {
                      'output': 'Phone speaker',
                      'androidApi': 37
                    },
                  _ => null,
                });
    final context = ListeningContext(backendUrl: 'https://moods.example.test');
    addTearDown(context.dispose);
    const tracks = [
      YouTubeVideoItem(
          videoId: '12345678901',
          title: 'Acoustic version',
          channelTitle: 'Favorite Artist',
          thumbnailUrl: ''),
      YouTubeVideoItem(
          videoId: '12345678902',
          title: 'Original version',
          channelTitle: 'Favorite Artist',
          thumbnailUrl: ''),
    ];
    expect(await context.recommend(tracks, ['Favorite Artist']), isNull);
    await context.setEnabled(true);
    final result = await http.runWithClient(
      () => context.recommend(tracks, ['Favorite Artist']),
      () => MockClient((request) async {
        expect(request.url.host, 'moods.example.test');
        expect(request.url.path, '/v1/auto-moods/rank');
        expect(request.followRedirects, isFalse);
        expect(request.headers, isNot(contains('x-goog-api-key')));
        expect(request.headers, isNot(contains('x-soulstream-activity')));
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload['output'], 'Phone speaker');
        expect(payload, isNot(contains('androidApi')));
        expect(payload, isNot(contains('latitude')));
        expect(payload, isNot(contains('powerSaver')));
        expect(payload, isNot(contains('heardTracks')));
        return http.Response(
            jsonEncode({
              'indices': [8, 1, 1],
            }),
            200);
      }),
    );
    expect(result?.items.map((track) => track.title),
        ['Original version', 'Acoustic version']);

    context.recordGeminiActivity(true);
    final fallback = await http.runWithClient(
      () => context.recommend(tracks, ['Another Favorite Artist']),
      () => MockClient((_) async => http.Response('{}', 502)),
    );
    expect(fallback?.items.map((track) => track.title),
        ['Acoustic version', 'Original version']);
    expect(context.geminiActivity.value.exchanges.single.statusCode, 502);
    expect(context.geminiActivity.value.exchanges.single.reply, isNull);
  });

  test('Auto Moods uses weather and favors unseen songs in Battery Saver',
      () async {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': true});
    final context = ListeningContext(backendUrl: 'https://moods.example.test');
    addTearDown(context.dispose);
    await context.ready;
    final situation = ListeningSituation(
      now: DateTime(2026, 12, 3, 19),
      output: 'Wired headphones',
      powerSaver: true,
      weather: 'Thunderstorm',
    );
    expect(situation.catalogHint, 'rainy day acoustic');
    const tracks = [
      YouTubeVideoItem(
        videoId: '12345678901',
        title: 'Acoustic session',
        channelTitle: 'Favorite Artist',
        thumbnailUrl: '',
      ),
      YouTubeVideoItem(
        videoId: '12345678902',
        title: 'Acoustic sunrise',
        channelTitle: 'Favorite Artist',
        thumbnailUrl: '',
      ),
    ];
    var rankRequests = 0;
    final result = await http.runWithClient(
      () => context.recommend(tracks, ['Favorite Artist'],
          situation: situation, heardTracks: {tracks.first.videoId}),
      () => MockClient((_) async {
        rankRequests++;
        return http.Response('{}', 502);
      }),
    );
    expect(rankRequests, 0);
    expect(result?.title, 'Rainy day picks');
    expect(result?.items.first.videoId, tracks.last.videoId);
    expect((await context.recommend(tracks, [], situation: situation))?.items,
        isNotEmpty);
  });

  testWidgets('Gemini activity shows opted-in requests and clears them',
      (tester) async {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': true});
    final context = ListeningContext(backendUrl: 'https://moods.example.test', locationPermissionCheck: () async => false);
    addTearDown(context.dispose);
    await context.ready;
    await tester.pumpWidget(
      MaterialApp(home: GeminiActivityScreen(listening: context)),
    );

    Future<String?> summarize() => http.runWithClient(
          context.summarizeDiagnostics,
          () => MockClient((request) async {
            expect(request.headers['x-soulstream-activity'], '1');
            return http.Response(
              jsonEncode({
                'summary': 'No playback failures.',
                'prompt': 'Summarize these failure counts.',
                'ignored': 'unrelated response data',
              }),
              200,
            );
          }),
        );

    await tester.tap(find.text('Record Gemini activity'));
    await tester.pump();
    expect(await summarize(), 'No playback failures.');
    await tester.pump();
    await tester.tap(find.text('Issue report summary'));
    await tester.pumpAndSettle();
    expect(find.text('Summarize these failure counts.'), findsOneWidget);
    expect(find.text('No playback failures.'), findsOneWidget);
    expect(find.text('unrelated response data'), findsNothing);

    await tester.tap(find.byTooltip('Clear activity'));
    await tester.pumpAndSettle();
    expect(find.text('Issue report summary'), findsNothing);
    expect(context.geminiActivity.value.recording, isTrue);
    await summarize();
    await tester.pump();
    await tester.tap(find.text('Record Gemini activity'));
    await tester.pumpAndSettle();
    expect(context.geminiActivity.value.recording, isFalse);
    expect(context.geminiActivity.value.exchanges, isEmpty);
  });

  test('Auto Moods accepts HTTPS and loopback debug backends only', () async {
    for (final url in [
      'http://moods.example.test',
      'https://user:password@moods.example.test',
      'https://moods.example.test?token=value',
    ]) {
      final context = ListeningContext(backendUrl: url);
      await context.ready;
      expect(context.hasAiBackend, isFalse);
      context.dispose();
    }
  });
}
