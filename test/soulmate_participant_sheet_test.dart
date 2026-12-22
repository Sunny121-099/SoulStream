import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/soulmate_screen.dart';

void main(){
  testWidgets('Host requires edited display name and bounds total capacity', (tester) async {
    ({String name,int capacity})? result;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>
      TextButton(child:const Text('Open'),onPressed:() async {
        result=await showModalBottomSheet<({String name,int capacity})>(context:context,
          isScrollControlled:true,builder:(_)=>const SoulmateParticipantSheet(hosting:true));
      })))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final submit=find.byKey(const ValueKey('soulmate-name-submit'));
    final minus=find.byKey(const ValueKey('soulmate-capacity-minus'));
    final plus=find.byKey(const ValueKey('soulmate-capacity-plus'));
    expect(tester.widget<FilledButton>(submit).onPressed,isNull);
    expect(tester.widget<IconButton>(minus).onPressed,isNull);
    for(var i=0;i<3;i++){await tester.tap(plus);await tester.pump();}
    expect(tester.widget<IconButton>(plus).onPressed,isNull);
    expect(find.text('5'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('soulmate-display-name')),' Sunny ');
    await tester.pumpAndSettle();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(result,(name:'Sunny',capacity:5));
  });
  testWidgets('Join prefills editable name, requires nonblank and never offers capacity', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:
      SoulmateParticipantSheet(hosting:false,initialName:'Google name'))));
    final input=find.byKey(const ValueKey('soulmate-display-name'));
    final submit=find.byKey(const ValueKey('soulmate-name-submit'));
    expect(tester.widget<TextField>(input).controller!.text,'Google name');
    expect(find.byKey(const ValueKey('soulmate-capacity-plus')),findsNothing);
    await tester.enterText(input,' ');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed,isNull);
    await tester.enterText(input,'Rahul');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed,isNotNull);
  });
}
