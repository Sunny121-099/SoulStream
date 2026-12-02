import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/playlist.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/app_haptics.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/music_service.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/scrobble_service.dart';
import 'package:soulstream/services/usage_tracker.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/services/youtube_music_auth.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  group('Song', () {
    test('detects bundled asset tracks, source, and round-trips JSON', () {
      const song = Song(
        id: '1',
        title: 'Rainy Window',
        artist: 'SoulStream Acoustic',
        album: 'Offline Vibe Pack',
        imageUrl: '',
        audioUrl: 'assets/audio/rainy_window.wav',
        duration: Duration(seconds: 12),
        moodTag: 'Rainy Day Acoustic',
        sourceName: 'Offline Vibe Pack',
      );

      expect(song.isAsset, isTrue);
      expect(song.displaySource, 'Offline Vibe Pack');

      final decoded = Song.fromJson(song.toJson());
      expect(decoded.id, '1');
      expect(decoded.title, 'Rainy Window');
      expect(decoded.duration, const Duration(seconds: 12));
      expect(decoded.moodTag, 'Rainy Day Acoustic');
      expect(decoded.sourceName, 'Offline Vibe Pack');
      expect(decoded.isAsset, isTrue);
      expect(decoded.isLiveRadio, isFalse);
    });

    test('serializes UserPlaylist with songs and live radio flag', () {
      const radio = Song(
        id: 'radio_1',
        title: 'Lo-Fi 24/7',
        artist: 'Global • 128kbps',
        album: 'Live Radio',
        imageUrl: '',
        audioUrl: 'https://example.com/stream.mp3',
        duration: Duration.zero,
        isLiveRadio: true,
      );
      expect(radio.displaySource, 'Live Radio');

      final playlist = UserPlaylist(
        id: 'pl_1',
        name: 'Late Night Focus',
        songs: const [radio],
        createdAt: DateTime(2026, 11, 30),
      );
      final restored = UserPlaylist.fromJson(playlist.toJson());
      expect(restored.name, 'Late Night Focus');
      expect(restored.songs.length, 1);
      expect(restored.songs.first.isLiveRadio, isTrue);
    });
  });

  group('WeatherData', () {
    test('maps weather code and time of day into mood and greeting', () {
      final morningSunny = WeatherData.fromWmoCode(
        temperature: 26.5,
        code: 0,
        cityName: 'Silchar',
        now: DateTime(2026, 11, 30, 9),
      );
      expect(morningSunny.timePeriod, 'Morning');
      expect(morningSunny.timeGreeting, 'Good Morning');
      expect(morningSunny.recommendedMood, 'Morning • Sunny & Upbeat');

      final lateNightRain = WeatherData.fromWmoCode(
        temperature: 19.0,
        code: 63,
        cityName: 'Mumbai',
        now: DateTime(2026, 11, 30, 23),
      );
      expect(lateNightRain.timePeriod, 'Late Night');
      expect(lateNightRain.timeGreeting, 'Late Night Vibes');
      expect(lateNightRain.conditionName, 'Rain / Drizzle');
      expect(lateNightRain.recommendedMood, 'Late Night • Rainy Day Acoustic');
    });
  });

  group('MusicService offline catalog', () {
    test('prioritizes matching offline tracks for mood query', () {
      final service = MusicService();
      final rainyFirst = service.getOfflineSongs('rainy acoustic');
      expect(rainyFirst, isNotEmpty);
      expect(rainyFirst.first.id, 'offline_rainy_window');
      expect(rainyFirst.every((s) => s.isAsset), isTrue);
    });
  });

  group('LyricsService', () {
    test('parses absolute word timing and preserves incomplete lyric lines', () {
      final result = LyricsService.parseLyricsPlus({
        'lyrics': [
          {
            'time': 4200,
            'text': 'A full line',
            'syllabus': [
              {'time': 4200, 'text': 'A '},
            ],
          },
          {
            'time': 1250,
            'text': 'First words',
            'syllabus': [
              {'time': 1250, 'text': 'First '},
              {'time': 1630, 'text': 'words'},
            ],
          },
          {'time': null, 'text': 'Invalid timestamp'},
        ],
      });

      expect(result.isSynced, isTrue);
      expect(result.syncedLines.map((line) => line.text),
          ['First words', 'A full line']);
      expect(result.syncedLines.first.words.last.timestamp,
          const Duration(milliseconds: 1630));
      expect(result.syncedLines.last.words, isEmpty);
      expect(LyricsService.parseLyricsPlus({'lyrics': 'invalid'}).isEmpty, isTrue);
    });

    test('parses LRC timestamps and resolves active line index', () {
      const lrc = '[00:05.50] First line\n[00:12.00] Second line\n[00:25.25] Third line';
      final lines = LyricsService.parseLrc(lrc);
      expect(lines.length, 3);
      expect(lines[0].text, 'First line');
      expect(lines[1].timestamp, const Duration(seconds: 12));

      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 3)), -1);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 8)), 0);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 15)), 1);
      expect(LyricsService.activeLineIndex(lines, const Duration(seconds: 30)), 2);
    });
  });

  group('ArtworkPaletteService', () {
    test('extracts vibrant colors from RGBA pixel buffer', () {
      // 4 bright teal pixels (R=40, G=200, B=190, A=255)
      final rgba = <int>[
        40, 200, 190, 255,
        40, 200, 190, 255,
        40, 200, 190, 255,
        40, 200, 190, 255,
      ];
      final colors = ArtworkPaletteService.extractFromRgbaBytes(rgba, pixelCount: 4);
      expect(colors.primary, isNot(ArtworkColors.defaultTheme.primary));
    });
  });

  group('UsageTracker formatting', () {
    test('formats seconds, minutes, and hours cleanly', () {
      expect(UsageTracker.formatDurationSeconds(42), '42s');
      expect(UsageTracker.formatDurationSeconds(185), '3m');
      expect(UsageTracker.formatDurationSeconds(3725), '1h 2m');
    });
  });

  testWidgets('SoulStreamLogo renders at requested size', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SoulStreamLogo(size: 48)),
      ),
    );
    expect(find.byType(SoulStreamLogo), findsOneWidget);
  });

  group('YouTubeApiService', () {
    test('catalog parser deduplicates songs and skips other video types', () {
      Map<String, Object> row(String id, String type, {bool unavailable = false}) => {
        'musicResponsiveListItemRenderer': {
          'playlistItemData': {'videoId': id},
          if (unavailable)
            'musicItemRendererDisplayPolicy': 'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT',
          'overlay': {
            'musicItemThumbnailOverlayRenderer': {
              'content': {
                'musicPlayButtonRenderer': {
                  'playNavigationEndpoint': {
                    'watchEndpoint': {
                      'watchEndpointMusicSupportedConfigs': {
                        'watchEndpointMusicConfig': {'musicVideoType': type},
                      },
                    },
                  },
                },
              },
            },
          },
          'flexColumns': [
            for (final value in ['Test song', 'Test artist'])
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {'runs': [{'text': value}]},
                },
              },
          ],
        },
      };
      final songs = YouTubeApiService.parseCatalogTracks({
        'contents': [
          row('AbCdEfGhI01', 'MUSIC_VIDEO_TYPE_ATV'),
          row('AbCdEfGhI01', 'MUSIC_VIDEO_TYPE_ATV'),
          row('AbCdEfGhI02', 'MUSIC_VIDEO_TYPE_UGC'),
          row('AbCdEfGhI03', 'MUSIC_VIDEO_TYPE_ATV', unavailable: true),
        ],
      });
      expect(songs.single.title, 'Test song');
      expect(songs.single.channelTitle, 'Test artist');
      expect(songs.single.toSong().isYouTubeMusic, isTrue);
    });

    test('extracts 11-char video IDs from YouTube & YT Music URLs', () {
      expect(YouTubeApiService.extractVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(
        YouTubeApiService.extractVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        YouTubeApiService.extractVideoId('https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RD1'),
        'dQw4w9WgXcQ',
      );
      expect(
        YouTubeApiService.extractVideoId('https://youtu.be/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(YouTubeApiService.extractVideoId('lofi chill beats'), isNull);
    });

    test('converts YouTubeVideoItem to and from Song with isYouTube flag', () {
      const item = YouTubeVideoItem(
        videoId: 'dQw4w9WgXcQ',
        title: 'Test Track',
        channelTitle: 'Test Channel',
        thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      final song = item.toSong();
      expect(song.isYouTube, isTrue);
      expect(song.displaySource, 'YouTube Music');
      expect(song.isYouTubeMusic, isTrue);

      final restoredSong = Song.fromJson(song.toJson());
      expect(restoredSong.isYouTube, isTrue);
      expect(restoredSong.youtubeVideoId, 'dQw4w9WgXcQ');

      final roundTrippedItem = YouTubeVideoItem.fromSong(restoredSong);
      expect(roundTrippedItem.videoId, 'dQw4w9WgXcQ');
      expect(roundTrippedItem.title, 'Test Track');
    });
  });

  group('Local device audio & ListenBrainz', () {
    test('detects MediaStore content URI and builds ListenBrainz payload', () {
      const localSong = Song(
        id: 'local_42',
        title: 'Midnight Drive',
        artist: 'Local Artist',
        album: 'Downloads',
        imageUrl: 'content://media/external/audio/albumart/9',
        audioUrl: 'content://media/external/audio/media/42',
        duration: Duration(minutes: 3),
      );
      expect(localSong.isLocalDevice, isTrue);
      expect(localSong.displaySource, 'Device Music');

      final payload = ScrobbleService.buildListenPayload(localSong, listenedAtSec: 1700000000);
      expect(payload['listen_type'], 'single');
      final entries = payload['payload'] as List;
      expect(entries.first['listened_at'], 1700000000);
      expect(entries.first['track_metadata']['track_name'], 'Midnight Drive');
    });
  });

  group('YouTubeMusicAuth & Home shelves', () {
    test('extracts SAPISID and builds valid SAPISIDHASH header', () {
      const cookie = 'PREF=tz=Asia.Kolkata; SAPISID=abc123XYZ; SID=sidval';
      expect(YouTubeMusicAuth.extractSapisid(cookie), 'abc123XYZ');
      final header = YouTubeMusicAuth.buildSapisidHashHeader(
        sapisid: 'abc123XYZ',
        timestampSeconds: 1700000000,
      );
      expect(header, startsWith('SAPISIDHASH 1700000000_'));
      expect(header.split('_').last.length, 40);
      expect(YouTubeMusicAuth.extractSapisid('PREF=1'), isNull);
    });

    test('parses FEmusic_home carousel shelves with two-row items', () {
      final data = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [{'text': 'Quick picks'}]
                                }
                              }
                            },
                            'contents': [
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [{'text': 'Kesariya'}]
                                  },
                                  'subtitle': {
                                    'runs': [{'text': 'Arijit Singh'}]
                                  },
                                  'navigationEndpoint': {
                                    'watchEndpoint': {'videoId': 'BddP6PYo2gs'}
                                  },
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };
      final shelves = YouTubeApiService.parseHomeShelves(data);
      expect(shelves.length, 1);
      expect(shelves.first.title, 'Quick picks');
      expect(shelves.first.items.single.videoId, 'BddP6PYo2gs');
      expect(shelves.first.items.single.title, 'Kesariya');
      expect(shelves.first.items.single.channelTitle, 'Arijit Singh');
    });

    test('parses search suggestions and Up Next song mix', () {
      final suggestionsData = {
        'contents': [
          {
            'searchSuggestionsSectionRenderer': {
              'contents': [
                {
                  'searchSuggestionRenderer': {
                    'suggestion': {
                      'runs': [
                        {'text': 'arijit '},
                        {'text': 'singh'},
                      ]
                    }
                  }
                }
              ]
            }
          }
        ]
      };
      final parsedSuggestions =
          YouTubeApiService.parseSearchSuggestions(suggestionsData);
      expect(parsedSuggestions.queries, ['arijit singh']);

      final nextData = {
        'contents': {
          'singleColumnMusicWatchNextResultsRenderer': {
            'playlist': {
              'playlistPanelRenderer': {
                'contents': [
                  {
                    'playlistPanelVideoRenderer': {
                      'videoId': 'AbCdEfGhI01',
                      'title': {
                        'runs': [{'text': 'Seed Song'}]
                      },
                      'longBylineText': {
                        'runs': [{'text': 'Artist A'}]
                      }
                    }
                  },
                  {
                    'playlistPanelVideoRenderer': {
                      'videoId': 'XyZ12345678',
                      'title': {
                        'runs': [{'text': 'Mix Track 1'}]
                      },
                      'longBylineText': {
                        'runs': [{'text': 'Artist B'}]
                      }
                    }
                  }
                ]
              }
            }
          }
        }
      };
      final mix =
          YouTubeApiService.parseUpNextMix(nextData, excludeId: 'AbCdEfGhI01');
      expect(mix.length, 1);
      expect(mix.first.videoId, 'XyZ12345678');
      expect(mix.first.title, 'Mix Track 1');
      expect(mix.first.channelTitle, 'Artist B');
    });
  });

  group('Search recent plays & AppHaptics settings', () {
    test('keeps at most 10 deduplicated songs played from Search', () async {
      SharedPreferences.setMockInitialValues({});
      final manager = PlayerManager();
      manager.clearSearchPlays();
      for (var i = 1; i <= 12; i++) {
        manager.recordSearchPlay(Song(
          id: 'yt_$i',
          title: 'Track $i',
          artist: 'Artist $i',
          album: '',
          imageUrl: '',
          audioUrl: 'https://music.youtube.com/watch?v=id_$i',
          duration: Duration.zero,
          youtubeVideoId: 'id_$i',
        ));
      }
      expect(manager.recentSearchPlays.length, 10);
      expect(manager.recentSearchPlays.first.id, 'yt_12');
      expect(manager.recentSearchPlays.last.id, 'yt_3');

      manager.recordSearchPlay(manager.recentSearchPlays.last);
      expect(manager.recentSearchPlays.length, 10);
      expect(manager.recentSearchPlays.first.id, 'yt_3');
    });

    test('persists and updates AppHaptics preferences', () async {
      SharedPreferences.setMockInitialValues({});
      final haptics = AppHaptics();
      await haptics.setStrength(HapticStrength.strong);
      await haptics.setTabVibration(false);
      await haptics.setFluidMotion(false);
      expect(haptics.strength, HapticStrength.strong);
      expect(haptics.tabVibration, isFalse);
      expect(haptics.fluidMotion, isFalse);

      await haptics.setStrength(HapticStrength.sweet);
      await haptics.setTabVibration(true);
      await haptics.setFluidMotion(true);
    });
  });
}
