import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/soulmate_screen.dart';

void main() {
  testWidgets('Join accepts exactly six digits in one accessible input', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder:(context)=>TextButton(onPressed:() async {
        result=await showModalBottomSheet<String>(context:context,
          builder:(_)=>const SoulmateCodeSheet());
      },child:const Text('Open')),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final input=find.byKey(const ValueKey('soulmate-code-input'));
    final submit=find.byKey(const ValueKey('soulmate-code-submit'));
    expect(tester.widget<FilledButton>(submit).onPressed,isNull);
    await tester.enterText(input,'01234');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed,isNull);
    await tester.enterText(input,'012345');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed,isNotNull);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(result,'012345');
  });

  testWidgets('Pasted invitation extracts a real six-digit code', (tester) async {
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform,(call) async {
      if(call.method=='Clipboard.getData') return {'text':'Listen with me! Code: 001234'};
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(SystemChannels.platform,null));
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:SoulmateCodeSheet())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste code'));
    await tester.pumpAndSettle();
    final field=tester.widget<TextField>(find.byKey(const ValueKey('soulmate-code-input')));
    expect(field.controller!.text,'001234');
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('soulmate-code-submit'))).onPressed,isNotNull);
  });
}
