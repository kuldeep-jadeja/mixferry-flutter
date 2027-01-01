import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mixferry/core/playlist_link.dart';

typedef FakeSong = ({String id, String title, String artist, int seconds});

const playlistId = '37i9dQZF1DXcBWIGoYBM5M';
const playlistLink = 'https://open.spotify.com/playlist/$playlistId';
const spotifyList = PlaylistLink(Source.spotify, playlistId);
const youtubeList = PlaylistLink(Source.youtube, 'PLMC9KNkIncKtPzgY-5rmhvj7fax8fdxoj');
const songs = <FakeSong>[
  (id: 'aaaaaaaaaaa', title: 'Yellow', artist: 'Coldplay', seconds: 267),
  (id: 'bbbbbbbbbbb', title: 'Clocks', artist: 'Coldplay', seconds: 307),
  (id: 'ccccccccccc', title: 'Halo', artist: 'Beyoncé', seconds: 261),
];

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

Map<String, Object?> _run(String text, [String? page]) => {
  'text': text,
  if (page != null)
    'navigationEndpoint': {
      'browseEndpoint': {
        'browseEndpointContextSupportedConfigs': {
          'browseEndpointContextMusicConfig': {'pageType': page},
        },
      },
    },
};

Map<String, Object?> _column(List<Object> runs) => {
  'musicResponsiveListItemFlexColumnRenderer': {
    'text': {'runs': runs},
  },
};

/// Spotify and YouTube, in the shapes that they really answer.
class FakeSites {
  /// The songs of the Spotify playlist. Null: it is private.
  List<FakeSong>? playlist = songs;

  /// The songs that YouTube Music knows.
  List<FakeSong> music = songs;

  /// The pages of the YouTube playlist. Null: it is private.
  List<List<FakeSong>>? youtubePages = [songs];

  /// What YouTube says about the number of its entries.
  int youtubeTotal = songs.length;

  /// An album has no name of its own in the answer.
  bool youtubeAlbum = false;

  /// The ordinary videos that YouTube knows.
  List<FakeSong> videos = const [];

  /// The status of the next answers from YouTube's search.
  int youtubeStatus = 200;
  bool offline = false;

  /// Videos that YouTube does not allow in other apps.
  final blocked = <String>{};
  int searches = 0;

  http.Response _youtubePlaylist(Map<String, dynamic> body) {
    final pages = youtubePages;
    if (pages == null) return _json({'responseContext': <String, Object?>{}});
    final at = int.parse(body['continuation'] as String? ?? '0');
    final entries = [
      for (final s in pages[at])
        {
          'musicResponsiveListItemRenderer': {
            // A removed video is still an entry, without a video.
            if (s.seconds > 0) 'playlistItemData': {'videoId': s.id},
            'flexColumns': [
              _column([_run(s.title)]),
              _column([_run(s.artist)]),
              _column([_run('Parachutes', 'MUSIC_PAGE_TYPE_ALBUM')]),
            ],
            'fixedColumns': [
              if (s.seconds > 0)
                {
                  'musicResponsiveListItemFixedColumnRenderer': {
                    'text': {
                      'runs': [_run('${s.seconds ~/ 60}:${(s.seconds % 60).toString().padLeft(2, '0')}')],
                    },
                  },
                },
            ],
          },
        },
      if (at + 1 < pages.length)
        {
          'continuationItemRenderer': {
            'continuationEndpoint': {
              'continuationCommand': {'token': '${at + 1}'},
            },
          },
        },
    ];
    if (at > 0) {
      return _json({
        'onResponseReceivedActions': [
          {
            'appendContinuationItemsAction': {'continuationItems': entries},
          },
        ],
      });
    }
    return _json({
      'contents': [
        if (!youtubeAlbum)
          {
            'musicResponsiveHeaderRenderer': {
              'title': {
                'runs': [_run('Road trip')],
              },
              'facepile': {
                'avatarStackViewModel': {
                  'text': {'content': 'Ada'},
                },
              },
              'secondSubtitle': {
                'runs': [_run('1,204 views'), _run(' • '), _run('$youtubeTotal tracks')],
              },
            },
          },
        {
          'musicPlaylistShelfRenderer': {'contents': entries},
        },
      ],
    });
  }

  late final client = MockClient((request) async {
    if (offline) throw http.ClientException('offline');
    switch (request.url.host) {
      case 'open.spotify.com':
        final entity = playlist == null
            ? <String, Object?>{}
            : {
                'name': 'My mix',
                'subtitle': 'Kai',
                'trackList': [
                  for (final s in playlist!)
                    {
                      'uri': 'spotify:track:${s.id}',
                      'title': s.title,
                      'subtitle': s.artist,
                      'duration': s.seconds * 1000,
                      'entityType': 'track',
                    },
                ],
              };
        final state = {
          'props': {
            'pageProps': {
              'state': {
                'data': {'entity': entity},
              },
            },
          },
        };
        final page = '<script id="__NEXT_DATA__" type="application/json">${jsonEncode(state)}</script>';
        return http.Response.bytes(utf8.encode(page), 200);
      case 'music.youtube.com':
        if (request.url.path.endsWith('/browse')) {
          if (youtubeStatus != 200) return http.Response('', youtubeStatus);
          return _youtubePlaylist(jsonDecode(request.body) as Map<String, dynamic>);
        }
        searches++;
        if (youtubeStatus != 200) return http.Response('', youtubeStatus);
        final query = (jsonDecode(request.body)['query'] as String).toLowerCase();
        return _json({
          'contents': [
            for (final s in music)
              if (query.contains(s.title.toLowerCase()) || query.contains(s.artist.toLowerCase()))
                {
                  'musicResponsiveListItemRenderer': {
                    'playlistItemData': {'videoId': s.id},
                    'flexColumns': [
                      _column([_run(s.title)]),
                      _column([
                        _run(s.artist, 'MUSIC_PAGE_TYPE_ARTIST'),
                        _run(' • '),
                        _run('Album', 'MUSIC_PAGE_TYPE_ALBUM'),
                        _run(' • '),
                        _run('${s.seconds ~/ 60}:${(s.seconds % 60).toString().padLeft(2, '0')}'),
                      ]),
                    ],
                  },
                },
          ],
        });
      default:
        if (request.url.path == '/oembed') {
          final isBlocked = blocked.any(request.url.queryParameters['url']!.contains);
          return http.Response('{}', isBlocked ? 401 : 200);
        }
        return _json({
          'contents': [
            for (final v in videos)
              {
                'videoRenderer': {
                  'videoId': v.id,
                  'title': {
                    'runs': [_run(v.title)],
                  },
                  'ownerText': {
                    'runs': [_run(v.artist)],
                  },
                  'lengthText': {
                    'simpleText': '${v.seconds ~/ 60}:${(v.seconds % 60).toString().padLeft(2, '0')}',
                  },
                },
              },
          ],
        });
    }
  });
}
