import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/listening_dashboard_screen.dart';
import 'package:soulstream/services/listening_insights.dart';
import 'package:soulstream/services/usage_tracker.dart';

void main() {
  testWidgets('dashboard routes to correct metric, filters ranges, ranks known counts without playing anything', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const song = Song(id: 'a', title: 'Favorite track', artist: 'Favorite artist',
        album: 'Favorite album', imageUrl: '', audioUrl: '/', duration: Duration(minutes: 3));
    final usage = UsageTracker();
    tester.view.physicalSize = const Size(320, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => ListeningDashboardScreen(
          initialMetric: ListeningMetric.songs, usage: usage,
          knownPlayCounts: () => {song: 7},
        ),
      )), child: const Text('Open top song')),
    ))));
    await tester.tap(find.text('Open top song'));
    await tester.pumpAndSettle();
    expect(find.text('Your listening experience'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(find.text('Favorite track'), findsOneWidget);
    expect(find.text('7 plays • Time not recorded'), findsOneWidget);
    expect(find.text('Listening History'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('listening_range_today')));
    await tester.tap(find.byKey(const ValueKey('listening_range_today')));
    await tester.pumpAndSettle();
    expect(find.text('Favorite track'), findsNothing, reason: 'Legacy all-time counts do not imply today');
    await tester.ensureVisible(find.byKey(const ValueKey('listening_metric_time')));
    await tester.tap(find.byKey(const ValueKey('listening_metric_time')));
    await tester.pumpAndSettle();
    expect(find.text('Listening History'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
