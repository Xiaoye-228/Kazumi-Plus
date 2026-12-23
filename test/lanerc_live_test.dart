import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_auth_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/lanerc_config.dart';
import 'package:kazumi/services/plugin/lanerc_protocol.dart';
import 'package:kazumi/services/plugin/lanerc_rule_engine.dart';
import 'package:kazumi/services/plugin/plugin_credentials_store.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:logger/logger.dart';

/// Opt-in smoke test: set LANERC_LIVE=1. Set HTTPS_PROXY to use the local
/// development proxy, for example http://127.0.0.1:9527.
class _IoTransport implements LanercTransport {
  _IoTransport({String? proxy}) : _client = HttpClient() {
    if (proxy != null && proxy.trim().isNotEmpty) {
      final uri = Uri.parse(proxy);
      final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      _client.findProxy = (_) => 'PROXY $authority';
    }
  }

  final HttpClient _client;

  @override
  Future<LanercTransportResponse> send(LanercTransportRequest request) async {
    final req = await _client.openUrl(request.method, Uri.parse(request.url));
    request.headers.forEach((key, value) {
      req.headers.set(key, value.toString());
    });
    final body = request.body;
    if (body != null) req.write(body);
    final response = await req.close();
    final bytes = await response.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    return LanercTransportResponse(
      statusCode: response.statusCode,
      bytes: Uint8List.fromList(bytes),
    );
  }

  void close() => _client.close(force: true);
}

RuleExecutionConfig _liveConfig() {
  return RuleExecutionConfig(
    pluginName: 'Lanerc',
    baseUrl: 'https://api777.jngaoke.cn',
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
    auth: ApiAuthConfig(enabled: true),
    lanercConfig: LanercConfig(enabled: true),
  );
}

void main() {
  Logger.level = Level.off;
  final enabled = Platform.environment['LANERC_LIVE'] == '1';

  group('Lanerc live protocol smoke test', () {
    late _IoTransport transport;
    late LanercRuleEngine engine;

    setUp(() {
      transport = _IoTransport(
        proxy:
            Platform.environment['HTTPS_PROXY'] ??
            Platform.environment['https_proxy'],
      );
      engine = LanercRuleEngine(
        transport: transport,
        credentials: PluginCredentialsStore.fresh(),
      );
    });

    tearDown(() => transport.close());

    test('discovers a node, searches and decrypts the v2 detail', () async {
      final search = await engine.search(_liveConfig(), '紫罗兰永恒花园');
      expect(search.response.data, isNotEmpty);
      final first = search.response.data.first;
      expect(first.name, contains('紫罗兰'));
      expect(first.src, isNotEmpty);

      final chapters = await engine.queryChapters(_liveConfig(), first.src);
      expect(chapters.roads, isNotEmpty);
      expect(chapters.roads.first.data, isNotEmpty);
      expect(
        chapters.roads.first.episodeVariables.first['resourceId'],
        isNotEmpty,
      );
    });

    test('exact-title search drops fuzzy siblings', () async {
      final search = await engine.search(_liveConfig(), '学生会也有洞');
      expect(search.response.data, isNotEmpty);
      expect(
        search.response.data.every(
          (item) => lanercSearchKey(item.name) == lanercSearchKey('学生会也有洞'),
        ),
        isTrue,
      );
    });

    test('guest captcha endpoint decrypts into an image challenge', () async {
      final challenge = await engine.requestGuestChallenge(_liveConfig());
      expect(challenge.challengeId, isNotEmpty);
      expect(challenge.imageBytes.length, greaterThan(1000));
      expect(challenge.optionCount, greaterThan(0));
      expect(challenge.optionCount, lessThanOrEqualTo(12));
    });

    test(
      'real account login succeeds when credentials are supplied by env',
      () async {
        final account = Platform.environment['LANERC_ACCOUNT'] ?? '';
        final password = Platform.environment['LANERC_PASSWORD'] ?? '';
        final accountStore = PluginCredentialsStore.fresh();
        await accountStore.saveCredentials(
          'Lanerc',
          username: account,
          password: password,
        );
        final loginEngine = LanercRuleEngine(
          transport: transport,
          credentials: accountStore,
        );
        final token = await loginEngine.login(_liveConfig());
        expect(token, isNotEmpty);
        expect(accountStore.tokenFor('Lanerc'), token);
      },
      skip:
          (Platform.environment['LANERC_ACCOUNT'] ?? '').isEmpty ||
              (Platform.environment['LANERC_PASSWORD'] ?? '').isEmpty
          ? 'Set LANERC_ACCOUNT/LANERC_PASSWORD to test a real login'
          : false,
    );

    test('no-credential playback resolves the current episode', () async {
      final search = await engine.search(_liveConfig(), '紫罗兰永恒花园');
      final chapters = await engine.queryChapters(
        _liveConfig(),
        search.response.data.first.src,
      );
      final road = chapters.roads.first;
      final url = await engine.resolvePlayUrl(
        _liveConfig(),
        road.data.first,
        playVariables: road.episodeVariables.first,
      );
      expect(url, anyOf(startsWith('https://'), startsWith('http://')));
    });

    test('Lanerc danmaku endpoint returns decrypted entries', () async {
      final search = await engine.search(_liveConfig(), '紫罗兰永恒花园');
      final rows = await engine.fetchDanmaku(
        _liveConfig(),
        contentId: search.response.data.first.src,
        episode: 1,
      );
      expect(rows, isNotEmpty);
      expect(rows.every((entry) => entry.message.trim().isNotEmpty), isTrue);
    });
  }, skip: enabled ? false : 'Set LANERC_LIVE=1 to run live network tests');
}
