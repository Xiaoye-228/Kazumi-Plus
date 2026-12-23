import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/api_auth_config.dart';
import 'package:kazumi/plugins/lanerc_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/plugin/lanerc_protocol.dart';
import 'package:kazumi/services/plugin/lanerc_rule_engine.dart';
import 'package:kazumi/services/plugin/plugin_credentials_store.dart';
import 'package:kazumi/services/plugin/rule_engine.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:logger/logger.dart';

import 'lanerc_fixtures.dart';

typedef _LanercHandler =
    FutureOr<LanercTransportResponse> Function(LanercTransportRequest request);

class _FakeLanercTransport implements LanercTransport {
  _FakeLanercTransport(this.handler);

  final _LanercHandler handler;
  final List<LanercTransportRequest> requests = [];

  @override
  Future<LanercTransportResponse> send(LanercTransportRequest request) async {
    requests.add(request);
    return await handler(request);
  }
}

LanercTransportResponse _jsonResponse(Object body, {int statusCode = 200}) {
  return LanercTransportResponse(
    statusCode: statusCode,
    bytes: Uint8List.fromList(utf8.encode(jsonEncode(body))),
  );
}

LanercTransportResponse _bytesResponse(Uint8List bytes) {
  return LanercTransportResponse(statusCode: 200, bytes: bytes);
}

RuleExecutionConfig _config({
  String name = 'Lanerc',
  String apiHost = 'https://api.test',
  bool directConnection = false,
}) {
  return RuleExecutionConfig(
    pluginName: name,
    baseUrl: 'https://api.test',
    usePost: false,
    searchMode: RuleMode.api,
    chapterMode: RuleMode.api,
    searchUrl: '',
    searchList: '',
    searchName: '',
    searchResult: '',
    chapterRoads: '',
    chapterResult: '',
    searchApiConfig: ApiSearchConfig(),
    chapterApiConfig: ApiChapterConfig(),
    antiCrawlerConfig: AntiCrawlerConfig.empty(),
    directConnection: directConnection,
    auth: ApiAuthConfig(enabled: true),
    lanercConfig: LanercConfig(enabled: true, apiHost: apiHost),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PluginCredentialsStore store;

  setUpAll(() {
    Logger.level = Level.off;
  });

  setUp(() {
    store = PluginCredentialsStore.fresh();
  });

  group('LanercRuleEngine', () {
    test('searches, decrypts and maps search results', () async {
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        expect(uri.path, '/app/vod/search');
        expect(uri.queryParameters['keyword'], '紫罗兰永恒花园');
        return _jsonResponse(
          encryptedEnvelope({
            'search_vods': [
              {
                'id': 59,
                'vod_name': '紫罗兰永恒花园',
                'vod_year': '2018',
                'vod_pic': 'https://example.test/cover.jpg',
              },
            ],
          }),
        );
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final trace = await engine.search(_config(), '紫罗兰永恒花园');

      expect(trace.response.pluginName, 'Lanerc');
      expect(trace.response.data.single.name, '紫罗兰永恒花园');
      expect(trace.response.data.single.src, '59');
      expect(trace.rawResponse, contains('search_vods'));
      expect(trace.matchedFragments.single, contains('"id":59'));
      expect(transport.requests.single.method, 'GET');
      expect(
        transport.requests.single.headers['user-agent'],
        lanercAppUserAgent,
      );
    });

    test('keeps exact normalized matches and filters fuzzy siblings', () async {
      final transport = _FakeLanercTransport((request) {
        expect(Uri.parse(request.url).path, '/app/vod/search');
        return _jsonResponse(
          encryptedEnvelope({
            'search_vods': [
              {'id': 6884, 'vod_name': '学生会也有洞！'},
              {'id': 929, 'vod_name': '学生会的一己之见'},
              {'id': 928, 'vod_name': '学生会的一己之见 第二季'},
              {'id': 1688, 'vod_name': '妄想学生会 剧场版'},
            ],
          }),
        );
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final exact = await engine.search(_config(), '学生会也有洞');
      expect(exact.response.data, hasLength(1));
      expect(exact.response.data.single.name, '学生会也有洞！');
      expect(exact.response.data.single.src, '6884');
      expect(exact.matchedFragments, hasLength(1));

      final partial = await engine.search(_config(), '学生会');
      expect(partial.response.data, hasLength(4));
    });

    test('maps encrypted v2 detail into roads and episode variables', () async {
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        expect(uri.path, '/app/v2/vod/59');
        return _jsonResponse(
          encryptedEnvelope({
            'video_play_info': {'id': 59, 'vod_name': '紫罗兰永恒花园'},
            'video_play_list': [
              {
                'name': 'LC - Main',
                'player': 'lcmain',
                'sort': 2000,
                'video': [
                  {
                    'title': '第01集',
                    'resource_id': 'res-main-1',
                    'can_play_without_login': true,
                  },
                ],
              },
              {
                'name': 'LC-03',
                'player': 'lc03',
                'sort': 1797,
                'video': [
                  {
                    'title': '第01集',
                    'resource_id': 'res-lc03-1',
                    'can_play_without_login': false,
                  },
                ],
              },
            ],
          }),
        );
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final trace = await engine.queryChapters(_config(), '59');

      expect(trace.roads, hasLength(2));
      expect(trace.roads.first.name, 'LC - Main');
      expect(trace.roads.first.data, ['res-main-1']);
      expect(trace.roads.first.identifier, ['第01集']);
      expect(
        trace.roads.first.episodeVariables.single['resourceId'],
        'res-main-1',
      );
      expect(trace.roads.first.episodeVariables.single['contentId'], '59');
      expect(
        trace.roads.last.episodeVariables.single['canPlayWithoutLogin'],
        isFalse,
      );
      expect(trace.rawResponse, contains('"video_play_info"'));
    });

    test('fetches, sorts and maps Lanerc danmaku', () async {
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        expect(uri.path, '/app/chat/barragev2');
        expect(uri.queryParameters['vid'], '59');
        expect(uri.queryParameters['vod'], '1');
        return _jsonResponse(
          encryptedEnvelope({
            'new_barrages': [
              {
                'id': 2,
                'bcolor': '#ffff0000',
                'position': 0,
                'second': 10,
                'content': 'later',
              },
              {
                'id': 3,
                'bcolor': '#ff00ff00',
                'position': 1,
                'second': 5,
                'content': 'top',
              },
              {
                'id': 4,
                'bcolor': '#ff0000ff',
                'position': 2,
                'second': 7,
                'content': 'bottom',
              },
            ],
            'old_barrages': [
              {
                'id': 1,
                'bcolor': 'ffffff',
                'position': 0,
                'second': 2,
                'content': 'first',
              },
            ],
          }),
        );
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final rows = await engine.fetchDanmaku(
        _config(),
        contentId: '59',
        episode: 1,
      );

      expect(rows, hasLength(4));
      expect(rows.map((entry) => entry.message), [
        'first',
        'top',
        'bottom',
        'later',
      ]);
      expect(rows.map((entry) => entry.time), [2, 5, 7, 10]);
      expect(rows.map((entry) => entry.type), [1, 5, 4, 1]);
      expect(rows[1].toJson()['p'].split(',')[2], '65280');
      expect(rows[2].toJson()['p'].split(',')[2], '255');
      expect(rows.first.source, 'Lanerc');
    });

    test('logs in with MD5 password and sends the token verbatim', () async {
      await store.saveCredentials(
        'Lanerc',
        username: 'user@example.com',
        password: 'pw',
      );
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        if (uri.path == '/app/user/login') {
          expect(jsonDecode(request.body!), {
            'account': 'user@example.com',
            'pwd': lanercMd5Hex('pw'),
          });
          expect(request.headers['authorization'], isNull);
          return _jsonResponse(
            encryptedEnvelope({
              'token': 'token-1',
              'user': {'user_id': 1},
            }),
          );
        }
        if (uri.path == '/app/v2/play') {
          expect(request.headers['authorization'], 'token-1');
          expect(jsonDecode(request.body!), {'resource_id': 'res-1'});
          return _bytesResponse(
            makeLanercPlayResponse('https://media.test/master.m3u8'),
          );
        }
        throw StateError('unexpected request ${request.url}');
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final url = await engine.resolvePlayUrl(
        _config(),
        'res-1',
        playVariables: {'resourceId': 'res-1'},
      );

      expect(url, 'https://media.test/master.m3u8');
      expect(store.tokenFor('Lanerc'), 'token-1');
      expect(store.refreshTokenFor('Lanerc'), isNull);
      expect(
        transport.requests.map((request) => Uri.parse(request.url).path),
        containsAllInOrder(['/app/user/login', '/app/v2/play']),
      );
    });

    test(
      'rejects image ad material and requires auth without credentials',
      () async {
        final transport = _FakeLanercTransport((request) {
          final uri = Uri.parse(request.url);
          if (uri.path == '/app/v2/play') {
            return _bytesResponse(
              makeLanercPlayResponse(
                'https://p2-kling.klingai.com/bs2/image-adcluemagicsite/a.png',
              ),
            );
          }
          if (uri.host == 'p2-kling.klingai.com' &&
              request.headers['range'] == 'bytes=0-511') {
            // A real PNG advertisement, not a disguised MP4.
            return _bytesResponse(
              Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a]),
            );
          }
          throw StateError('unexpected request ${request.url}');
        });
        final engine = LanercRuleEngine(
          transport: transport,
          credentials: store,
        );

        await expectLater(
          engine.resolvePlayUrl(
            _config(),
            'res-1',
            playVariables: {'resourceId': 'res-1'},
          ),
          throwsA(isA<RuleAuthRequiredException>()),
        );
        expect(transport.requests, hasLength(2));
      },
    );

    test('accepts a full MP4 disguised behind an ad-like png URL', () async {
      const disguisedUrl =
          'https://ali2.a.yximgs.com/bs2/image-adcluemagicsite/full.png';
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        if (uri.path == '/app/v2/play') {
          return _bytesResponse(makeLanercPlayResponse(disguisedUrl));
        }
        if (request.url == disguisedUrl) {
          expect(request.headers['range'], 'bytes=0-511');
          // ISO BMFF: box size + `ftyp`.
          return _bytesResponse(
            Uint8List.fromList([
              0x00,
              0x00,
              0x00,
              0x20,
              0x66,
              0x74,
              0x79,
              0x70,
              0x69,
              0x73,
              0x6f,
              0x6d,
            ]),
          );
        }
        throw StateError('unexpected request ${request.url}');
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final url = await engine.resolvePlayUrl(
        _config(),
        'res-1',
        playVariables: {'resourceId': 'res-1'},
      );

      expect(url, disguisedUrl);
      expect(store.hasToken('Lanerc'), isFalse);
    });

    test('uses a stored guest credential when v2 needs verification', () async {
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await store.saveGuestCredential(
        'Lanerc',
        credential: 'guest-1',
        expiresAt: nowSeconds + 3600,
      );
      final transport = _FakeLanercTransport((request) {
        final uri = Uri.parse(request.url);
        if (uri.path == '/app/v2/play') {
          expect(request.headers['authorization'], isNull);
          return _bytesResponse(
            makeLanercPlayResponse(
              'https://p2-kling.klingai.com/bs2/image-adcluemagicsite/a.png',
            ),
          );
        }
        if (uri.path == '/app/v2/guest/play') {
          expect(jsonDecode(request.body!), {
            'resource_id': 'res-1',
            'guest_credential': 'guest-1',
          });
          return _bytesResponse(
            makeLanercPlayResponse('https://media.test/guest.m3u8'),
          );
        }
        if (uri.host == 'p2-kling.klingai.com' &&
            request.headers['range'] == 'bytes=0-511') {
          return _bytesResponse(
            Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a]),
          );
        }
        throw StateError('unexpected request ${request.url}');
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);

      final url = await engine.resolvePlayUrl(
        _config(),
        'res-1',
        playVariables: {'resourceId': 'res-1'},
      );

      expect(url, 'https://media.test/guest.m3u8');
      expect(store.guestCredentialFor('Lanerc'), 'guest-1');
    });

    test(
      'requests a guest captcha, submits it and persists the credential',
      () async {
        final expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
        final transport = _FakeLanercTransport((request) {
          final uri = Uri.parse(request.url);
          expect(request.headers['user-agent'], lanercGuestUserAgent);
          expect(uri.queryParameters['sign'], isNotEmpty);
          if (uri.path == '/app/v2/guest/captcha') {
            expect(request.body, '{}');
            return _jsonResponse(
              encryptedEnvelope({
                'challenge_id': 'challenge-1',
                'image': 'data:image/png;base64,AQID',
                'option_count': 4,
                'expires_in': 180,
              }),
            );
          }
          if (uri.path == '/app/v2/guest/credential') {
            expect(jsonDecode(request.body!), {
              'challenge_id': 'challenge-1',
              'selected': '2',
            });
            return _jsonResponse(
              encryptedEnvelope({
                'guest_credential': 'guest-new',
                'expires_at': expiresAt,
              }),
            );
          }
          throw StateError('unexpected request ${request.url}');
        });
        final engine = LanercRuleEngine(
          transport: transport,
          credentials: store,
        );

        final challenge = await engine.requestGuestChallenge(_config());
        expect(challenge.challengeId, 'challenge-1');
        expect(challenge.optionCount, 4);
        expect(challenge.expiresIn, 180);
        expect(challenge.imageBytes, [1, 2, 3]);

        await engine.submitGuestChallenge(
          _config(),
          challengeId: challenge.challengeId,
          selected: 2,
        );

        expect(store.guestCredentialFor('Lanerc'), 'guest-new');
        expect(store.guestCredentialExpiresAtFor('Lanerc'), expiresAt);
        expect(transport.requests, hasLength(2));
      },
    );

    test(
      'discovers a node through encrypted DoH and probes its health',
      () async {
        final transport = _FakeLanercTransport((request) {
          final uri = Uri.parse(request.url);
          if (uri.host == 'doh.pub') {
            return _jsonResponse({
              'Answer': [
                {'data': '"${encodeDohTxt('https://node.test/')}"'},
              ],
            });
          }
          if (uri.host == 'node.test' && uri.path == '/app/health') {
            return _jsonResponse({'status': true});
          }
          if (uri.host == 'node.test' && uri.path == '/app/vod/search') {
            return _jsonResponse(
              encryptedEnvelope({
                'search_vods': [
                  {'id': 1, 'vod_name': 'node search'},
                ],
              }),
            );
          }
          throw StateError('unexpected request ${request.url}');
        });
        final engine = LanercRuleEngine(
          transport: transport,
          credentials: store,
        );

        final trace = await engine.search(_config(apiHost: ''), 'node search');

        expect(trace.response.data.single.name, 'node search');
        expect(
          transport.requests.any(
            (request) =>
                request.url.contains('doh.pub/resolve') &&
                request.url.contains('name=dohx.lanerc.moe'),
          ),
          isTrue,
        );
        final health = transport.requests.indexWhere(
          (request) => request.url.startsWith('https://node.test/app/health'),
        );
        final search = transport.requests.indexWhere(
          (request) =>
              request.url.startsWith('https://node.test/app/vod/search'),
        );
        expect(health, isNonNegative);
        expect(search, greaterThan(health));
      },
    );
  });

  test(
    'RuleEngine and Plugin retain and dispatch the Lanerc adapter',
    () async {
      final transport = _FakeLanercTransport((request) {
        expect(Uri.parse(request.url).path, '/app/vod/search');
        return _jsonResponse(
          encryptedEnvelope({
            'search_vods': [
              {'id': 59, 'vod_name': '紫罗兰永恒花园'},
            ],
          }),
        );
      });
      final engine = LanercRuleEngine(transport: transport, credentials: store);
      final ruleEngine = RuleEngine(lanercEngine: engine);

      final trace = await ruleEngine.search(_config(), '紫罗兰永恒花园');
      expect(trace.response.data.single.src, '59');

      final plugin = Plugin.fromJson({
        'api': '9',
        'name': 'Lanerc',
        'lanercConfig': {'enabled': true, 'apiHost': 'https://api.test'},
        'auth': {
          'enabled': true,
          'login': {'url': 'https://api.test/login'},
        },
      });
      expect(plugin.lanercEnabled, isTrue);
      expect(plugin.hasPlayApi, isTrue);
      expect(plugin.toJson()['lanercConfig'], {
        'enabled': true,
        'apiHost': 'https://api.test',
      });
    },
  );

  test('Lanerc rule fields import and round-trip without the private JSON', () {
    final plugin = Plugin.fromJson({
      'api': '9',
      'name': 'Lanerc',
      'lanercConfig': {'enabled': true},
      'auth': {
        'enabled': true,
        'login': {'url': 'https://api.test/login'},
      },
      'chapterApiConfig': {
        'format': 'nested',
        'roadsPath': r'$.video_play_list[*]',
        'roadNamePath': r'$.name',
        'episodesPath': r'$.video[*]',
        'episodeNamePath': r'$.title',
        'episodeUrlPath': r'$.resource_id',
        'variables': <String, dynamic>{},
        'playVariables': <String, dynamic>{},
      },
    });

    expect(plugin.name, 'Lanerc');
    expect(plugin.lanercEnabled, isTrue);
    expect(plugin.authEnabled, isTrue);
    expect(plugin.hasPlayApi, isTrue);
    expect(plugin.toJson()['lanercConfig'], {'enabled': true});
    expect(plugin.toJson()['auth'], isA<Map>());
    expect(plugin.chapterApiConfig.roadNamePath, r'$.name');
    final restored = Plugin.fromJson(plugin.toJson());
    expect(restored.lanercEnabled, isTrue);
    expect(restored.chapterApiConfig.roadNamePath, r'$.name');
  });
}
