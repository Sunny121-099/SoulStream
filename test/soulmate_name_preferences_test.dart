import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/soulmate_screen.dart';
import 'package:soulstream/services/soulmate_name_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.soulstream.app/local_audio');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late int modelCalls;
  setUp(() {
    modelCalls = 0;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel,(call) async {
      if (call.method=='getSoulmatePhoneModel') {
        modelCalls++;
        return 'SM-A325F';
      }
      throw PlatformException(code:'unexpected');
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel,null));

  test('Google account label is sanitized and never reads phone model', () async {
    expect(await SoulmateNamePreferences.initial(signedIn:true,accountName:'Sunny Das'),'Sunny');
    expect(await SoulmateNamePreferences.initial(signedIn:true,accountName:'user@example.com'),'Listener');
    expect(modelCalls,0);
  });

  test('model families and unavailable model fallback', () async {
    expect(SoulmateNamePreferences.phoneLabel('SM-A326B'),'Galaxy A32');
    expect(SoulmateNamePreferences.phoneLabel('SM-S911B'),'Galaxy S23');
    expect(SoulmateNamePreferences.phoneLabel('Pixel 7'),'Pixel 7');
    expect(SoulmateNamePreferences.phoneLabel('unknown'),isNull);
    messenger.setMockMethodCallHandler(channel,(_) async => null);
    expect(await SoulmateNamePreferences.initial(signedIn:false),'Listener');
  });

  testWidgets('Generate and Join share editable prefill; confirmed edit persists', (tester) async {
    ({String name,int capacity})? chosen;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>Column(children:[
      TextButton(child:const Text('Generate'),onPressed:() async {
        chosen=await showSoulmateNameSheet(context,hosting:true,signedIn:false);
      }),
      TextButton(child:const Text('Join'),onPressed:() async {
        chosen=await showSoulmateNameSheet(context,hosting:false,signedIn:false);
      }),
    ])))));
    final input=find.byKey(const ValueKey('soulmate-display-name'));
    final submit=find.byKey(const ValueKey('soulmate-name-submit'));
    await tester.tap(find.text('Generate'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text,'Galaxy A32');
    expect(tester.widget<FilledButton>(submit).onPressed,isNotNull);
    await tester.enterText(input,'Sunny');
    await tester.pumpAndSettle();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(chosen,(name:'Sunny',capacity:2));
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text,'Sunny');
    expect(find.byKey(const ValueKey('soulmate-capacity-plus')),findsNothing);
    await tester.enterText(input,'Discard me');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await SoulmateNamePreferences.initial(signedIn:false),'Sunny');
    expect(await SoulmateNamePreferences.initial(signedIn:true,accountName:'Google User'),'Google');
  });
}
