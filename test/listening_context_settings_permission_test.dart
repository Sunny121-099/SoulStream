import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/listening_context.dart';
import 'package:soulstream/widgets/listening_context_settings.dart';

void main() {
  testWidgets('Weather reflects a permission granted after Soul startup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var granted = false;
    final listening = ListeningContext(locationPermissionCheck: () async => granted);
    addTearDown(listening.dispose);
    await listening.ready;
    expect(listening.useLocation, isFalse);
    // Location was allowed in another screen while listening context was loaded.
    granted = true;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ListeningContextSettings(listening: listening),
    )));
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(SwitchListTile, 'Weather, air quality and terrain');
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect((await SharedPreferences.getInstance()).containsKey('listening_context_location'), isFalse);
    await listening.setUseLocation(false);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ListeningContextSettings(listening: listening),
    )));
    await tester.pumpAndSettle();
    // Opening Recommendations again cannot override an explicit weather opt-out.
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
