import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/soul_chat_screen.dart';
import 'package:soulstream/services/listening_context.dart';
import 'package:soulstream/services/soul_chat_history.dart';
import 'package:soulstream/services/youtube_api_service.dart';

class _TestListening extends ListeningContext {
  _TestListening({this.failure}) : super(
    backendUrl: 'https://soul.example.test',
    locationPermissionCheck: () async => false,
  );
  final SoulAiOutcome? failure;
  final received = <({String input, List<String> previous, String? query})>[];

  @override
  Future<SoulChatAnswer> chatAboutMusicResult(
    String input, {
    required Iterable<String> artists,
    required Iterable<String> previous,
    String? lastQuery,
    bool Function()? stillRelevant,
  }) async {
    received.add((input: input, previous: previous.toList(), query: lastQuery));
    if (failure != null) {
      return SoulChatAnswer(SoulAiRequestStatus(failure!, httpStatus: 429));
    }
    return SoulChatAnswer(
      const SoulAiRequestStatus(SoulAiOutcome.success),
      text: 'Would you prefer calm songs or brighter ones about $input?',
      query: '',
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  // PlayerManager's existing Android-only listeners do not exist in a widget
  // test runtime. Simulate a subscribed stream, not a platform failure.
  setUp(() {
    for (final channel in ['com.soulstream.app/call_mode', 'com.soulstream.app/audio_route']) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel), (_) async => null);
    }
  });
  tearDown(() {
    for (final channel in ['com.soulstream.app/call_mode', 'com.soulstream.app/audio_route']) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });

  ListeningContext makeContext({Future<void> Function(Duration)? delay}) {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': true});
    final context = ListeningContext(
      backendUrl: 'https://soul.example.test',
      locationPermissionCheck: () async => false,
      retryDelay: delay ?? (_) async {},
    );
    addTearDown(context.dispose);
    return context;
  }

  test('empty prior conversational query becomes null; newest valid context is bounded', () async {
    final context = makeContext();
    await context.ready;
    final prior = List.filled(200, 'क').join();
    final result = await http.runWithClient(
      () => context.chatAboutMusicResult('Thanks', artists: [], previous: [
        'old ignored', '', 'Recent', prior, 'ล่าสุด'
      ], lastQuery: '  '),
      () => MockClient((request) async {
        final body = jsonDecode(request.body) as Map;
        expect(body['last_query'], isNull);
        expect(body['previous'], ['Recent', String.fromCharCodes(prior.runes.take(160)), 'ล่าสุด']);
        expect(request.followRedirects, isFalse);
        return http.Response('{"reply":"Glad to help.","query":""}', 200);
      }),
    );
    expect(result.success, isTrue);
    expect(result.query, '');
  });

  test('transient failure retries only once then records true success with attempts', () async {
    final delays = <Duration>[];
    final context = makeContext(delay: (duration) async => delays.add(duration));
    await context.ready;
    context.recordGeminiActivity(true, includeDiagnostics: false);
    var calls = 0;
    final result = await http.runWithClient(
      () => context.chatAboutMusicResult('Hi', artists: [], previous: []),
      () => MockClient((request) async {
        calls++;
        return calls == 1
            ? http.Response('{}', 502)
            : http.Response('{"reply":"How is your day?","query":""}', 200);
      }),
    );
    expect(calls, 2);
    expect(delays, [const Duration(milliseconds: 700)]);
    expect(result.success, isTrue);
    expect(context.geminiActivity.value.exchanges.single.requestStatus.attempts, 2);
    expect(context.geminiActivity.value.exchanges.single.requestStatus.label, 'Success · 2 attempts');
  });

  test('invalid input and long rate limit are not retried', () async {
    final context = makeContext();
    await context.ready;
    for (final code in [422, 424, 429]) {
      var calls = 0;
      final result = await http.runWithClient(
        () => context.chatAboutMusicResult('Hello', artists: [], previous: ['one']),
        () => MockClient((_) async {
          calls++;
          return http.Response('{}', code, headers: {'retry-after': '60'});
        }),
      );
      expect(calls, 1);
      expect(result.success, isFalse);
      expect(result.status.httpStatus, code);
      expect(result.status.attempts, 1);
    }
  });

  test('short Retry-After is honored; cancellation prevents the second attempt', () async {
    var relevant = true;
    final delays = <Duration>[];
    final context = makeContext(delay: (delay) async {
      delays.add(delay);
      relevant = false;
    });
    await context.ready;
    var calls = 0;
    final result = await http.runWithClient(
      () => context.chatAboutMusicResult(
        'Hello', artists: [], previous: [], stillRelevant: () => relevant),
      () => MockClient((_) async {
        calls++;
        return http.Response('{}', 429, headers: {'retry-after': '2'});
      }),
    );
    expect(delays, [const Duration(seconds: 2)]);
    expect(calls, 1);
    expect(result.status.outcome, SoulAiOutcome.cancelled);
  });

  test('malformed HTTP 200 result does not report successful AI', () async {
    final context = makeContext();
    await context.ready;
    context.recordGeminiActivity(true, includeDiagnostics: false);
    var calls = 0;
    final result = await http.runWithClient(
      () => context.chatAboutMusicResult('Hello', artists: [], previous: []),
      () => MockClient((_) async {
        calls++;
        return http.Response('{"reply":"Missing query"}', 200);
      }),
    );
    expect(calls, 1);
    expect(result.success, isFalse);
    expect(result.status.outcome, SoulAiOutcome.invalidResponse);
    expect(context.geminiActivity.value.exchanges.single.reply, isNull);
  });

  test('legacy history migrates, safely resolves interrupted request, then deletes locally', () async {
    SharedPreferences.setMockInitialValues({
      SoulChatStore.legacyKey: [
        '{"request":"Old chat","reply":"Hello","query":""}',
        '{"request":"Interrupted","reply":null}',
      ],
    });
    final archive = await SoulChatStore().load();
    final legacy = archive.conversations.single;
    expect(legacy.turns.length, 2);
    expect(legacy.turns.last.reply, contains('interrupted'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(SoulChatStore.legacyKey), isFalse);
    await SoulChatStore().save((conversations: [], selectedId: null));
    expect((await SoulChatStore().load()).conversations, isEmpty);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('chat history and keyboard text remain distinct; no forced search for conversation', (tester) async {
    SharedPreferences.setMockInitialValues({
      'listening_context_enabled': true,
      SoulChatStore.legacyKey: ['{"request":"Old chat","reply":"Hello","query":""}'],
    });
    final context = _TestListening();
    addTearDown(context.dispose);
    await context.ready;
    var searches = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.light(),
      home: SoulChatScreen(listening: context, searchCatalog: (_) async {
        searches++;
        return const YouTubeSearchResult();
      }),
    ));
    await settle(tester);
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(input.enabled, isTrue);
    final scheme = Theme.of(tester.element(find.byType(TextField))).colorScheme;
    expect(input.style?.color, scheme.onSurface);
    expect(input.decoration?.fillColor, scheme.surfaceContainer);
    expect(input.style?.color, isNot(input.decoration?.fillColor));
    await tester.tap(find.byTooltip('New chat'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Fresh chat');
    await tester.tap(find.byTooltip('Send message'));
    await settle(tester);
    expect(context.received.single.previous, isEmpty);
    expect(find.textContaining('Would you prefer'), findsOneWidget);
    expect(searches, 0);
    await tester.tap(find.byTooltip('Chat history'));
    await settle(tester);
    await tester.tap(find.text('Old chat'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Still here?');
    await tester.tap(find.byTooltip('Send message'));
    await settle(tester);
    expect(context.received.last.previous, ['Old chat']);
    expect(context.received.last.query, isNull);
    expect(searches, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    final restored = (await tester.runAsync(() => SoulChatStore().load()))!;
    expect(restored.conversations.length, 2);
    expect(restored.conversations.where((c) => c.id == 'legacy').single.turns.length, 2);
  });

  testWidgets('AI error does not autosearch; explicit direct search is offered in dark mode', (tester) async {
    SharedPreferences.setMockInitialValues({'listening_context_enabled': true});
    final context = _TestListening(failure: SoulAiOutcome.rateLimited);
    addTearDown(context.dispose);
    await context.ready;
    var searches = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: SoulChatScreen(listening: context, searchCatalog: (_) async {
        searches++;
        return const YouTubeSearchResult();
      }),
    ));
    await settle(tester);
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(input.enabled, isTrue);
    final scheme = Theme.of(tester.element(find.byType(TextField))).colorScheme;
    expect(input.style?.color, scheme.onSurface);
    await tester.enterText(find.byType(TextField), 'I had a difficult day');
    await tester.tap(find.byTooltip('Send message'));
    await settle(tester);
    expect(find.textContaining('too many requests'), findsOneWidget);
    expect(searches, 0);
    await tester.tap(find.text('Search YouTube Music'));
    await settle(tester);
    expect(searches, 1);
    expect(find.text('No playable matches were found in YouTube Music.'), findsOneWidget);
  });

  testWidgets('opens at latest and jump button returns to newest message', (tester) async {
    SharedPreferences.setMockInitialValues({
      SoulChatStore.legacyKey: List.generate(20, (i) =>
        jsonEncode({'request': 'Earlier chat $i', 'reply': 'A reply to $i'})),
    });
    final context = _TestListening();
    addTearDown(context.dispose);
    await context.ready;
    await tester.pumpWidget(MaterialApp(home: SoulChatScreen(listening: context)));
    await settle(tester);
    expect(find.text('Earlier chat 19'), findsOneWidget);
    final controller = tester.widget<ListView>(find.byType(ListView)).controller!;
    expect(controller.offset, 0);
    controller.jumpTo(400);
    await settle(tester);
    expect(find.byTooltip('Jump to latest'), findsOneWidget);
    await tester.tap(find.byTooltip('Jump to latest'));
    await settle(tester);
    expect(controller.offset, 0);
    expect(find.byTooltip('Jump to latest'), findsNothing);
  });
}
