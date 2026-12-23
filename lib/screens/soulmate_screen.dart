// Private gated Room UI. No analytics initialization, no automatic sign-in.
import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';
import 'package:flutter/services.dart';

import '../services/player_manager.dart';
import '../services/soulmate_firebase_transport.dart';
import '../services/soulmate_room_controller.dart';
import '../services/youtube_music_auth.dart';
import '../services/soulmate_session.dart';
import '../services/soulmate_name_preferences.dart';
import '../widgets/soulstream_logo.dart';
import '../widgets/player_cover.dart';

class SoulmateScreen extends StatefulWidget {
  const SoulmateScreen({super.key, required this.controller});
  final SoulmateRoomController controller;
  @override State<SoulmateScreen> createState()=>_SoulmateScreenState();
}
class _SoulmateScreenState extends State<SoulmateScreen> {
  SoulmateRoomController get controller=>widget.controller;
  PlayerManager get player=>controller.player;
  FirebaseSoulmateTransport? get transport=>controller.transport;
  SoulmateRoom? get room=>controller.room;
  String? get token=>controller.token;
  bool get host=>controller.host;
  bool get busy=>controller.busy;
  String get status=>controller.status;

  Future<({String name,int capacity})?> _chooseName({required bool hosting}) async {
    final auth=YouTubeMusicAuth();
    try { await auth.ensureLoaded(); } catch (_) {}
    if(!mounted) return null;
    return showSoulmateNameSheet(context, hosting:hosting, signedIn:auth.isSignedIn,
      accountName: auth.isSignedIn && auth.listenerName != 'you' ? auth.listenerName : '');
  }

  Future<void> _createRoom() async {
    final chosen=await _chooseName(hosting:true);
    if(chosen!=null && mounted) await controller.start(
      hosting:true,name:chosen.name,capacity:chosen.capacity);
  }

  Future<void> _enterCode() async {
    final code = await showSoulGlassSheet<String>(
      context: context, isScrollControlled: true,
      backgroundColor: const Color(0xff171a20),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => const SoulmateCodeSheet(),
    );
    if (code != null && mounted) await controller.start(hosting:false, code:code, chooseJoinName:() async {
      if (!mounted) return null;
      return (await _chooseName(hosting:false))?.name;
    });
  }

  Future<void> _copyCode() async {
    final code = transport?.roomCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text:code));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('Room code copied.')));
  }

  Future<void> _shareCode() async {
    final code = transport?.roomCode;
    if (code == null) return;
    final message = 'Listen with me on SoulStream 🎧\nSoulmate code: $code';
    try {
      await const MethodChannel('com.soulstream.app/local_audio')
          .invokeMethod<void>('shareTrack',{'text':message});
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text:message));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Invitation copied.')));
    } on PlatformException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Sharing unavailable. Copy the code instead.')));
    }
  }

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xff171a20),
      border: Border.all(color: const Color(0xff303641)),
      borderRadius: BorderRadius.circular(22),
    ), child: child,
  );

  Widget _statusText() => Text(status,
    textAlign:TextAlign.center, style:const TextStyle(color:Colors.white70));

  Widget _entrance() => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const SizedBox(height:38),
    Center(child:Container(width:148,height:148,
      decoration:BoxDecoration(shape:BoxShape.circle,
        gradient:const RadialGradient(colors:[Color(0xff304e5e),Color(0xff11171e)]),
        border:Border.all(color:const Color(0xff597d8d)),
        boxShadow:const [BoxShadow(color:Color(0x554b9cac),blurRadius:38)]),
      child:const Center(child:SoulStreamLogo(size:86,mood:SoulMascotMood.listening)))),
    const SizedBox(height:30),
    const Text('Music sounds better together', textAlign:TextAlign.center,
      style:TextStyle(fontSize:26,fontWeight:FontWeight.w700,letterSpacing:-0.7)),
    const SizedBox(height:12),
    const Text('Start a private room for up to five listeners. Every phone plays its own music.',
      textAlign:TextAlign.center,style:TextStyle(fontSize:14,color:Colors.white70,height:1.5)),
    const SizedBox(height:32),
    FilledButton.icon(
      key:const ValueKey('soulmate-generate'), onPressed:busy?null:_createRoom,
      icon:const Icon(Icons.add_rounded),
      label:const Text('Generate Code'),
      style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:Colors.black,
        minimumSize:const Size.fromHeight(56),textStyle:const TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
    const SizedBox(height:12),
    OutlinedButton.icon(
      key:const ValueKey('soulmate-join'),onPressed:busy?null:_enterCode,
      icon:const Icon(Icons.keyboard_alt_outlined),label:const Text('Join Code'),
      style:OutlinedButton.styleFrom(foregroundColor:Colors.white,
        minimumSize:const Size.fromHeight(56),side:const BorderSide(color:Colors.white24))),
    if (busy) const Padding(padding:EdgeInsets.only(top:20),
      child:Center(child:CircularProgressIndicator())),
    if (status.isNotEmpty) Padding(padding:const EdgeInsets.only(top:18),child:_statusText()),
    const SizedBox(height:24),
    const Text('Approved members can control playback together. New guests need host approval. '
      'Room details and track timing are shared only during the session.',
      textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,fontSize:12,height:1.5)),
  ]);

  String _time(Duration value) {
    final seconds=value.inSeconds.clamp(0,86400).toInt();
    return '${seconds~/60}:${(seconds%60).toString().padLeft(2,'0')}';
  }

  Widget _nowPlaying() => ListenableBuilder(listenable:player,builder:(context,_) {
    if(room?.playback.isIdle==true) return _card(const Text('Room ready. Waiting for a song.'));
    final song=player.currentSong;
    if(song?.youtubeVideoId!=room?.playback.trackId) return _card(const Text('Synchronizing room track…'));
    return _card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Now Playing',style:TextStyle(color:Colors.white70,fontSize:13)),
      const SizedBox(height:12),
      Row(children:[
        SizedBox.square(dimension:48,child:ClipRRect(
          borderRadius:BorderRadius.circular(10),
          child:song == null
            ? const ColoredBox(color:Color(0xff283744),
                child:Center(child:Icon(Icons.music_note_rounded,color:Colors.white70)))
            : PlayerCover(artwork:player.artwork,song:song,
                placeholder:const ColoredBox(color:Color(0xff283744),
                  child:Center(child:Icon(Icons.music_note_rounded,color:Colors.white70)))),
        )),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(song?.title ?? 'Waiting for a track',maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:17,fontWeight:FontWeight.w600)),
          Text(song?.artist ?? '',maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:Colors.white60)),
        ])),
      ]),
      const SizedBox(height:12),
      ValueListenableBuilder<Duration>(valueListenable:player.positionListenable,
        builder:(context,position,_) {
          final duration = player.duration;
          final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
          final progress=position.inMilliseconds.clamp(0,maxMs).toDouble()/maxMs;
          return Column(children:[
            LinearProgressIndicator(value:progress),
            const SizedBox(height:8),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              Text(_time(position),style:const TextStyle(color:Colors.white60)),
              Text(_time(duration),style:const TextStyle(color:Colors.white60)),
            ]),
          ]);
        }),
      if (host || room?.sharedControls==true) ...[
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          TextButton(onPressed:player.isLoadingTrack?null:(){
            unawaited(player.seek(player.positionListenable.value-const Duration(seconds:10)));
          },child:const Text('−10s')),
          IconButton(onPressed:player.isLoadingTrack?null:(){
            unawaited(player.togglePlayPause());
          },iconSize:38,icon:Icon(player.isPlaying?Icons.pause_circle:Icons.play_circle)),
          if(host) IconButton(onPressed:player.canSkipToNext?(){unawaited(player.playNext());}:null,
            icon:const Icon(Icons.skip_next, size:30)),
          TextButton(onPressed:player.isLoadingTrack?null:(){
            unawaited(player.seek(player.positionListenable.value+const Duration(seconds:10)));
          },child:const Text('+10s')),
        ]),
      ],
    ]));
  });

  Widget _activeRoom() {
    final code=transport?.roomCode;
    final members=room?.participants ?? const <String,String>{};
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (code != null) _card(Column(children:[
        const Text('Room code',style:TextStyle(color:Colors.white60,fontSize:14)),
        const SizedBox(height:10),
        SelectableText(code,style:const TextStyle(fontSize:38,fontWeight:FontWeight.w700,letterSpacing:7)),
        if (host) ...[
          const SizedBox(height:16),
          Row(children:[
            Expanded(child:OutlinedButton.icon(onPressed:busy?null:_copyCode,
              icon:const Icon(Icons.copy_rounded),label:const Text('Copy'))),
            const SizedBox(width:12),
            Expanded(child:FilledButton.icon(onPressed:busy?null:_shareCode,
              icon:const Icon(Icons.ios_share_rounded),label:const Text('Share'))),
          ]),
        ],
      ])),
      const SizedBox(height:14),
      _card(Row(children:[
        Icon(transport?.connected==true?Icons.wifi_rounded:Icons.wifi_off_rounded,
          color:transport?.connected==true?const Color(0xff8ee1bb):Colors.white60),
        const SizedBox(width:10),
        Expanded(child:Text(status,style:const TextStyle(fontWeight:FontWeight.w600))),
      ])),
      const SizedBox(height:14),
      if (room != null) ...[
        _nowPlaying(),
        const SizedBox(height:14),
        _card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Members • ${members.length}/${room!.capacity}',style:const TextStyle(fontWeight:FontWeight.bold)),
          for (final member in members.entries) Padding(
            padding:const EdgeInsets.only(top:12),
            child:Row(children:[CircleAvatar(child:Icon(member.key==room!.hostUid?Icons.person:Icons.person_outline)),
              const SizedBox(width:10),Expanded(child:Text(member.value)),
              if(member.key==room!.hostUid) const Text('Host',style:TextStyle(color:Colors.white60)),
              if(member.key==transport?.uid) const Text(' · You',style:TextStyle(color:Colors.white60)),
            ])),
          const SizedBox(height:12),
          Text(room!.sharedControls ? 'Shared playback controls' : 'Host controls playback',
            key: const ValueKey('soulmate-controls-status'), style: const TextStyle(color:Colors.white60)),
        ])),
        const SizedBox(height:14),
      ],
      if (host && room != null)
        for (final pending in room!.pendingParticipants.entries) ...[
          _card(Column(children:[
            Text('${pending.value} wants to join. Approve only if you shared the code.'),
            const SizedBox(height:12),
            Row(children:[
              Expanded(child:FilledButton(onPressed:busy?null:()=>controller.approve(pending.key,true),child:const Text('Approve'))),
              const SizedBox(width:12),
              Expanded(child:OutlinedButton(onPressed:busy?null:()=>controller.approve(pending.key,false),child:const Text('Decline'))),
            ]),
          ])),
          const SizedBox(height:14),
        ],
      if (busy) const Center(child:CircularProgressIndicator()),
      OutlinedButton(onPressed:busy?null:()=>controller.leave(),child:Text(host?'End room':'Leave room')),
    ]);
  }

  @override Widget build(BuildContext context) {
    if (!soulmateReleaseGate) return Scaffold(appBar:AppBar(title:const Text('Soulmate')),
      body:const Center(child:Text('Unavailable until room security and sync tests pass.')));
    return Scaffold(backgroundColor:const Color(0xff101218),
      appBar:AppBar(backgroundColor:const Color(0xff101218),title:const Text('Soulmate')),
      body: ListenableBuilder(listenable:controller,builder:(context,_)=>SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(22,12,22,28),children:[
        room == null && (transport == null || token == null) ? _entrance() : _activeRoom(),
      ]))),
    );
  }
}

/// Six visual digit cells share one accessible input for keyboard and paste.
class SoulmateCodeSheet extends StatefulWidget {
  const SoulmateCodeSheet({super.key});
  @override State<SoulmateCodeSheet> createState() => _SoulmateCodeSheetState();
}
class _SoulmateCodeSheetState extends State<SoulmateCodeSheet> {
  final controller=TextEditingController();
  @override void dispose() { controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return SingleChildScrollView(child:Padding(padding:EdgeInsets.fromLTRB(24,22,24,
        MediaQuery.viewInsetsOf(context).bottom+26),
      child:ValueListenableBuilder<TextEditingValue>(valueListenable:controller,
        builder:(context,value,_) {
          final code=value.text;
          return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Text('Join a room',style:TextStyle(fontSize:25,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),
            const Text('Enter the six-digit code your friend shared.',style:TextStyle(color:Colors.white70)),
            const SizedBox(height:22),
            SizedBox(height:62,child:Stack(children:[
              IgnorePointer(child:Row(children:List.generate(6,(i)=>Expanded(child:Container(
                margin:EdgeInsets.only(right:i==5?0:6),height:58,
                decoration:BoxDecoration(color:const Color(0xff242a33),borderRadius:BorderRadius.circular(12),
                  border:Border.all(color:i==code.length?const Color(0xff8ee1bb):Colors.white24)),
                alignment:Alignment.center,child:Text(i<code.length?code[i]:'',
                  style:const TextStyle(fontSize:25,fontWeight:FontWeight.w600)),
              ))))),
              TextField(key:const ValueKey('soulmate-code-input'),controller:controller,
                autofocus:true,keyboardType:TextInputType.number,
                textInputAction:TextInputAction.go,showCursor:false,
                style:const TextStyle(color:Colors.transparent,fontSize:25),
                enableSuggestions:false,autocorrect:false,
                inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],
                decoration:const InputDecoration(border:InputBorder.none,labelText:null,
                  hintText:'',counterText:''),
                onSubmitted:(text){if(validSoulmateCode(text)) Navigator.pop(context,text);}),
            ])),
            TextButton.icon(onPressed:() async {
              final clip=await Clipboard.getData(Clipboard.kTextPlain);
              if (!mounted) return;
              final match=RegExp(r'(?:^|[^0-9])([0-9]{6})(?:[^0-9]|$)').firstMatch(clip?.text??'');
              if(match!=null) controller.text=match.group(1)!;
            },icon:const Icon(Icons.content_paste_rounded),label:const Text('Paste code')),
            const SizedBox(height:6),
            FilledButton(key:const ValueKey('soulmate-code-submit'),
              onPressed:validSoulmateCode(code)?()=>Navigator.pop(context,code):null,
              style:FilledButton.styleFrom(minimumSize:const Size.fromHeight(52)),
              child:const Text('Verify code')),
          ]);
        }),
    ));
  }
}


/// Resolve a local suggestion and persist only a user-confirmed edit.
Future<({String name,int capacity})?> showSoulmateNameSheet(BuildContext context,
    {required bool hosting, required bool signedIn, String accountName = ''}) async {
  final initial = await SoulmateNamePreferences.initial(signedIn:signedIn,accountName:accountName);
  if (!context.mounted) return null;
  final chosen = await showModalBottomSheet<({String name,int capacity})>(
    context:context,isScrollControlled:true,
    builder:(_)=>SoulmateParticipantSheet(hosting:hosting,initialName:initial),
  );
  if (chosen != null) {
    await SoulmateNamePreferences.rememberEdit(signedIn:signedIn,
      initialName:initial,chosenName:chosen.name);
  }
  return chosen;
}

/// Name is shared only with approved room participants; not a room title.
class SoulmateParticipantSheet extends StatefulWidget {
  const SoulmateParticipantSheet({super.key,required this.hosting, this.initialName=''});
  final bool hosting;
  final String initialName;
  @override State<SoulmateParticipantSheet> createState()=>_SoulmateParticipantSheetState();
}
class _SoulmateParticipantSheetState extends State<SoulmateParticipantSheet> {
  late final TextEditingController name;
  int capacity=2;
  bool get validName => validSoulmateDisplayName(name.text.trim());
  @override void initState(){super.initState();name=TextEditingController(text:widget.initialName.length<=40?widget.initialName:'');}
  @override void dispose(){name.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>SingleChildScrollView(
    child:Padding(padding:EdgeInsets.fromLTRB(24,24,24,MediaQuery.viewInsetsOf(context).bottom+24),
    child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.hosting?'Create a room':'Your display name',style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),
      const SizedBox(height:12),
      TextField(key:const ValueKey('soulmate-display-name'),controller:name,
        maxLength:40,onChanged:(_)=>setState((){}),
        decoration:const InputDecoration(labelText:'Display name',helperText:'Visible to this room, not your account name setting')),
      if(widget.hosting)...[
        const SizedBox(height:12),
        const Text('Room capacity (including you)'),
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(key:const ValueKey('soulmate-capacity-minus'),tooltip:'Fewer listeners',
            onPressed:capacity>2?()=>setState(()=>capacity--):null,icon:const Icon(Icons.remove_circle_outline)),
          Text('$capacity',style:const TextStyle(fontSize:22)),
          IconButton(key:const ValueKey('soulmate-capacity-plus'),tooltip:'More listeners',
            onPressed:capacity<5?()=>setState(()=>capacity++):null,icon:const Icon(Icons.add_circle_outline)),
        ]),
      ],
      const SizedBox(height:12),
      FilledButton(key:const ValueKey('soulmate-name-submit'),
        onPressed:!validName?null:
          ()=>Navigator.pop(context,(name:name.text.trim(),capacity:capacity)),
        child:Text(widget.hosting?'Generate code':'Request to join')),
    ])));
}
