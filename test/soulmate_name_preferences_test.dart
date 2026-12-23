import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/soulmate_name_preferences.dart';
import 'package:soulstream/services/spotify_cookie_service.dart';
import 'package:soulstream/services/youtube_music_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.soulstream.app/local_audio');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final auth = YouTubeMusicAuth();
  late int modelCalls;
  late int networkCalls;

  http.Client spotifyClient({String? profile='Spotify Alice', bool fail=false}) =>
      MockClient((req) async {
        networkCalls++;
        if (req.url.host == 'open.spotify.com' && req.url.path == '/get_access_token') {
          expect(req.headers['cookie'], startsWith('sp_dc=fixture-'));
          return fail ? http.Response('', 403) : http.Response(jsonEncode({
            'isAnonymous':false, 'accessToken':'fixture-bound-token',
            'accessTokenExpirationTimestampMs':DateTime.now().millisecondsSinceEpoch+3600000,
          }), 200);
        }
        if (req.url.host == 'api.spotify.com' && req.url.path == '/v1/me') {
          expect(req.headers['authorization'], 'Bearer fixture-bound-token');
          return fail ? http.Response('', 403) : http.Response(jsonEncode({
            'display_name': profile,
          }), 200);
        }
        return failUnexpected(req.url);
      });

  setUp(() async {
    modelCalls=0;
    networkCalls=0;
    SharedPreferences.setMockInitialValues({});
    await auth.signOut();
    // setUp runs before the widget's fake clock; complete the singleton
    // initialization there instead of inside a real-async widget callback.
    await auth.ensureLoaded();
    messenger.setMockMethodCallHandler(channel,(call) async {
      if (call.method=='getSoulmatePhoneModel') {
        modelCalls++;
        return 'SM-A325F';
      }
      throw PlatformException(code:'unexpected');
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel,null));

  test('YTM valid name wins; generic and email names never become a room label', () async {
    expect(await SoulmateNamePreferences.initial(signedIn:true,accountName:'Sunny Das'),'Sunny');
    for (final raw in ['you','Listener','User','Google User','Spotify account',
      'user@example.com','unknown','Guest','null']) {
      expect(SoulmateNamePreferences.accountLabel(raw),isNull,reason:raw);
    }
    expect(await SoulmateNamePreferences.initial(signedIn:true,accountName:'user@example.com'),'Galaxy A32');
    expect(modelCalls,1);
  });

  test('Both accounts connected: valid YouTube name wins without Spotify profile I/O', () async {
    await auth.saveSession(cookie:'SAPISID=fixture-youtube',accountName:'Sunny Das');
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    final result=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient());
    expect(result,(signedIn:true,name:'Sunny'));
    expect(networkCalls,0);
    expect(modelCalls,0);
  });

  test('YTM-only, Spotify-only and missing YouTube name when both are connected', () async {
    await auth.saveSession(cookie:'SAPISID=fixture-youtube',accountName:'Sunny Das');
    expect(await SoulmateNamePreferences.current(),(signedIn:true,name:'Sunny'));
    await auth.signOut();
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    final spotifyOnly=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Alice Das'));
    expect(spotifyOnly,(signedIn:true,name:'Alice'));
    expect(networkCalls,2);
    await auth.saveSession(cookie:'SAPISID=fixture-youtube',accountName:'Google Account');
    final both=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Should Not Fetch'));
    expect(both,(signedIn:true,name:'Alice'));
    expect(networkCalls,2,reason:'same connected session uses its verified cached profile');
    expect(modelCalls,0);
  });

  test('Legacy raw name and token are not evidence of the current account', () async {
    final prefs=await SharedPreferences.getInstance();
    await prefs.setString('spotify_sp_dc_token','fixture-new-account');
    await prefs.setString('spotify_cached_profile_name','Former User');
    await prefs.setString('spotify_web_access_token','fixture-stale-bearer');
    await prefs.setInt('spotify_web_token_expiry',DateTime.now().millisecondsSinceEpoch+3600000);
    final result=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Current Listener'));
    expect(result,(signedIn:true,name:'Current'));
    expect(networkCalls,2,reason:'refresh for current connected cookie rather than unbound old token');
    await SpotifyCookieService.saveSpDc('fixture-second-account',clearToken:false);
    final next=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(fail:true));
    expect(next,(signedIn:true,name:'Galaxy A32'));
    expect(networkCalls,3);
    await SpotifyCookieService.disconnect();
    expect(await SoulmateNamePreferences.current(),(signedIn:false,name:'Galaxy A32'));
  });

  test('Captured current-session access token can verify profile with no refresh', () async {
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    await SpotifyCookieService.saveAccessToken('fixture-bound-token',capturedCookie:'fixture-spotify');
    final result=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Alice Das'));
    expect(result,(signedIn:true,name:'Alice'));
    expect(networkCalls,1);
  });

  test('Late profile response cannot cross an account change', () async {
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    await SpotifyCookieService.saveAccessToken('fixture-bound-token',capturedCookie:'fixture-spotify');
    final entered=Completer<void>();
    final delayed=Completer<http.Response>();
    final lookup=http.runWithClient(SpotifyCookieService.soulmateProfileName,
      () => MockClient((req) async {
        expect(req.url.path,'/v1/me');
        entered.complete();
        return delayed.future;
      }));
    await entered.future;
    await SpotifyCookieService.saveSpDc('fixture-new',clearToken:false);
    delayed.complete(http.Response(jsonEncode({'display_name':'Former Name'}),200));
    expect(await lookup,isNull);
    final result=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Current Name'));
    expect(result,(signedIn:true,name:'Current'));
  });

  test('Missing or invalid names use model for signed-in and guest; then Listener', () async {
    expect(await SoulmateNamePreferences.current(),(signedIn:false,name:'Galaxy A32'));
    await auth.saveSession(cookie:'SAPISID=fixture-youtube',accountName:'unknown');
    expect(await SoulmateNamePreferences.current(),(signedIn:true,name:'Galaxy A32'));
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    final invalid=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(profile:'Spotify account'));
    expect(invalid,(signedIn:true,name:'Galaxy A32'));
    messenger.setMockMethodCallHandler(channel,(_) async => null);
    final fallback=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient(fail:true));
    expect(fallback,(signedIn:true,name:'Listener'));
    expect(SoulmateNamePreferences.phoneLabel('SM-A326B'),'Galaxy A32');
    expect(SoulmateNamePreferences.phoneLabel('SM-S911B'),'Galaxy S23');
    expect(SoulmateNamePreferences.phoneLabel('Pixel 7'),'Pixel 7');
    expect(SoulmateNamePreferences.phoneLabel('unknown'),isNull);
  });

  test('Remembered account and guest labels are separate and outrank all suggestions', () async {
    await SoulmateNamePreferences.rememberEdit(signedIn:false,initialName:'Galaxy A32',chosenName:'Guest custom');
    await SoulmateNamePreferences.rememberEdit(signedIn:true,initialName:'Alice',chosenName:'Account custom');
    expect(await SoulmateNamePreferences.current(),(signedIn:false,name:'Guest custom'));
    await auth.saveSession(cookie:'SAPISID=fixture-youtube',accountName:'Sunny Das');
    await SpotifyCookieService.saveSpDc('fixture-spotify');
    final result=await http.runWithClient(SoulmateNamePreferences.current,
      () => spotifyClient());
    expect(result,(signedIn:true,name:'Account custom'));
    expect(networkCalls,0);
    expect(modelCalls,0);
  });


}

Never failUnexpected(Uri url) => throw StateError('Unexpected test route: ${url.host}${url.path}');
