import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/request/clients/plugin_site_client.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/plugin/lanerc_protocol.dart';
import 'package:kazumi/services/plugin/plugin_credentials_store.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';

class LanercTransportRequest {
  const LanercTransportRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const <String, dynamic>{},
    this.body,
    this.directConnection = false,
    this.cancelToken,
  });

  final String url;
  final String method;
  final Map<String, dynamic> headers;
  final String? body;
  final bool directConnection;
  final CancelToken? cancelToken;
}

class LanercTransportResponse {
  const LanercTransportResponse({
    required this.statusCode,
    required this.bytes,
  });

  final int statusCode;
  final Uint8List bytes;
}

abstract interface class LanercTransport {
  Future<LanercTransportResponse> send(LanercTransportRequest request);
}

class PluginSiteLanercTransport implements LanercTransport {
  PluginSiteLanercTransport(this._client);

  final PluginSiteClient _client;

  @override
  Future<LanercTransportResponse> send(LanercTransportRequest request) async {
    final (statusCode, bytes) = await _client.requestBytes(
      request.url,
      method: request.method,
      headers: request.headers,
      data: request.body,
      cancelToken: request.cancelToken,
      directConnection: request.directConnection,
      acceptErrorStatus: true,
      bodyType: 'none',
    );
    return LanercTransportResponse(statusCode: statusCode, bytes: bytes);
  }
}

class LanercGuestChallenge {
  const LanercGuestChallenge({
    required this.challengeId,
    required this.imageBytes,
    required this.optionCount,
    required this.expiresIn,
  });

  final String challengeId;
  final Uint8List imageBytes;
  final int optionCount;
  final int expiresIn;
}

class _HostCacheEntry {
  const _HostCacheEntry(this.host, this.expiresAt);

  final String host;
  final DateTime expiresAt;
}

class _PlayEpisodePart {
  const _PlayEpisodePart({
    required this.name,
    required this.resourceId,
    required this.vid,
    required this.canPlayWithoutLogin,
  });

  final String name;
  final String resourceId;
  final String vid;
  final bool canPlayWithoutLogin;
}

class _PlayAttempt {
  const _PlayAttempt({this.url, this.error});

  final String? url;
  final String? error;
}

/// Native implementation of the Lanerc app protocol for this fork only.
///
/// The ordinary rule DSL can describe CRUD-style JSON APIs but cannot decrypt
/// responses, unwrap protobuf/AES-GCM playback payloads, discover rotating
/// hosts through encrypted DoH TXT answers, or keep guest credentials. This
/// adapter handles those operations while still being selected by a normal
/// importable Kazumi rule (`lanercConfig.enabled`).
class LanercRuleEngine {
  LanercRuleEngine({
    LanercTransport? transport,
    PluginCredentialsStore? credentials,
    DateTime Function()? clock,
  }) : _transport =
           transport ?? PluginSiteLanercTransport(PluginSiteClient.instance),
       _credentials = credentials,
       _clock = clock ?? DateTime.now;

  static const Duration _hostCacheTtl = Duration(minutes: 10);
  static const Duration _probeTimeout = Duration(milliseconds: 2500);
  static const Duration _dnsTimeout = Duration(milliseconds: 2500);
  static const Duration _discoveryBudget = Duration(seconds: 12);

  final LanercTransport _transport;
  final PluginCredentialsStore? _credentials;
  final DateTime Function() _clock;
  final Map<String, _HostCacheEntry> _hostCache = {};

  PluginCredentialsStore get _store =>
      _credentials ?? PluginCredentialsStore.instance;

  DateTime _now() => _clock();

  String _hostKey(RuleExecutionConfig config) =>
      config.pluginName.trim().toLowerCase();

  RuleExecutionConfig _lanercConfig(RuleExecutionConfig config) {
    if (config.lanercConfig?.enabled != true) {
      throw const LanercException('该规则未启用 Lanerc 专用适配');
    }
    return config;
  }

  Future<RuleSearchTrace> search(
    RuleExecutionConfig config,
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    final data = await _withHost(
      activeConfig,
      (host) => _requestJsonAtHost(
        activeConfig,
        host,
        'app/vod/search?keyword=${Uri.encodeQueryComponent(keyword)}',
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
    final candidates = <({SearchItem item, String fragment})>[];
    final rawItems = data is Map
        ? data['search_vods']
        : (data is List ? data : null);
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final name = _text(raw['vod_name'] ?? raw['name'] ?? raw['title']);
        final id = _text(raw['id'] ?? raw['vod_id']);
        if (name.isEmpty || id.isEmpty) continue;
        candidates.add((
          item: SearchItem(name: name, src: id),
          fragment: jsonEncode(raw),
        ));
      }
    }
    // The upstream search is fuzzy ("学生会也有洞" also returns other 学生会
    // series). When at least one title matches after normalising punctuation
    // and spacing, keep only those exact matches. A partial keyword with no
    // exact hit keeps the original results so ordinary fuzzy search still works.
    final queryKey = lanercSearchKey(keyword);
    if (queryKey.isNotEmpty && candidates.isNotEmpty) {
      final exact = candidates
          .where(
            (candidate) => lanercSearchKey(candidate.item.name) == queryKey,
          )
          .toList();
      if (exact.isNotEmpty) {
        candidates
          ..clear()
          ..addAll(exact);
      }
    }
    final items = <SearchItem>[];
    final fragments = <String>[];
    for (final candidate in candidates) {
      items.add(candidate.item);
      fragments.add(candidate.fragment);
    }
    if (items.isEmpty) {
      throw NoResultException(activeConfig.pluginName);
    }
    return RuleSearchTrace(
      rawResponse: const JsonEncoder.withIndent('  ').convert(data),
      response: PluginSearchResponse(
        pluginName: activeConfig.pluginName,
        data: items,
      ),
      matchedFragments: fragments,
      diagnostics: const <String>[],
    );
  }

  Future<RuleChapterTrace> queryChapters(
    RuleExecutionConfig config,
    String source, {
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    var data = await _withHost(
      activeConfig,
      (host) => _requestJsonAtHost(
        activeConfig,
        host,
        'app/v2/vod/${Uri.encodeComponent(source)}',
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
    if (data is! Map ||
        (!data.containsKey('video_play_info') &&
            !data.containsKey('video_play_list'))) {
      data = await _withHost(
        activeConfig,
        (host) => _requestJsonAtHost(
          activeConfig,
          host,
          'app/getvod/${Uri.encodeComponent(source)}',
          cancelToken: cancelToken,
        ),
        cancelToken: cancelToken,
      );
    }
    if (data is! Map) {
      throw const LanercException('Lanerc 详情响应格式无效');
    }
    final info = data['video_play_info'] is Map
        ? data['video_play_info'] as Map
        : data;
    final rawLines = data['video_play_list'];
    final roads = <Road>[];
    if (rawLines is List) {
      for (var lineIndex = 0; lineIndex < rawLines.length; lineIndex++) {
        final rawLine = rawLines[lineIndex];
        if (rawLine is! Map) continue;
        final rawEpisodes = _videoItems(rawLine['video']);
        final locators = <String>[];
        final titles = <String>[];
        final variables = <Map<String, Object?>>[];
        for (
          var episodeIndex = 0;
          episodeIndex < rawEpisodes.length;
          episodeIndex++
        ) {
          final part = _episodePart(
            rawEpisodes[episodeIndex],
            '第${episodeIndex + 1}集',
          );
          final locator = part.resourceId.isNotEmpty
              ? part.resourceId
              : part.vid;
          if (locator.isEmpty) continue;
          locators.add(locator);
          titles.add(part.name.isEmpty ? '第${episodeIndex + 1}集' : part.name);
          variables.add(<String, Object?>{
            'resourceId': part.resourceId,
            'vid': part.vid,
            'contentId': _text(info['id'] ?? source),
            'player': _text(rawLine['player']),
            'canPlayWithoutLogin': part.canPlayWithoutLogin,
            'episodeIndex': episodeIndex,
            'title': part.name,
          });
        }
        if (locators.isEmpty) continue;
        final lineName = _text(rawLine['name'] ?? rawLine['title']);
        roads.add(
          Road(
            name: lineName.isEmpty ? '播放线路${roads.length + 1}' : lineName,
            data: locators,
            identifier: titles,
            episodeVariables: variables,
          ),
        );
      }
    }
    if (roads.isEmpty) {
      throw const LanercException('Lanerc 详情中没有可用播放线路');
    }
    return RuleChapterTrace(
      rawResponse: const JsonEncoder.withIndent('  ').convert(data),
      roads: roads,
      diagnostics: const <String>[],
    );
  }

  /// Fetches the anime's own danmaku by Lanerc content ID and 1-based episode
  /// number (`app/chat/barragev2`). Both `new_barrages` and `old_barrages`
  /// carry the same five fields: id, bcolor, position, second, content.
  Future<List<DanmakuEntry>> fetchDanmaku(
    RuleExecutionConfig config, {
    required String contentId,
    required int episode,
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    final cleanId = contentId.trim();
    if (cleanId.isEmpty || episode < 1) return const <DanmakuEntry>[];
    final data = await _withHost(
      activeConfig,
      (host) => _requestJsonAtHost(
        activeConfig,
        host,
        'app/chat/barragev2?vid=${Uri.encodeQueryComponent(cleanId)}&vod=$episode',
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
    if (data is! Map) return const <DanmakuEntry>[];
    final result = <DanmakuEntry>[];
    for (final key in const <String>['new_barrages', 'old_barrages']) {
      final rows = data[key];
      if (rows is! List) continue;
      for (final raw in rows) {
        if (raw is! Map) continue;
        final content = _text(raw['content']);
        if (content.isEmpty) continue;
        final second = double.tryParse(_text(raw['second']));
        if (second == null) continue;
        final position = lanercIntValue(raw['position']) ?? 0;
        final mode = switch (position) {
          1 => 5, // top
          2 => 4, // bottom
          _ => 1, // scrolling
        };
        final color = _lanercDanmakuColor(raw['bcolor']);
        final safeSecond = second < 0 ? 0.0 : second;
        result.add(
          DanmakuEntry.fromJson(<String, dynamic>{
            'm': content,
            'p': '$safeSecond,$mode,$color,Lanerc',
          }),
        );
      }
    }
    result.sort((left, right) => left.time.compareTo(right.time));
    return result;
  }

  int _lanercDanmakuColor(Object? raw) {
    final text = _text(raw);
    if (text.isNotEmpty) {
      var hex = text.startsWith('#') ? text.substring(1) : text;
      if (hex.toLowerCase().startsWith('0x')) hex = hex.substring(2);
      if (RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(hex)) {
        // Upstream uses AARRGGBB; the danmaku display uses RRGGBB.
        return int.parse(hex.substring(2), radix: 16) & 0xffffff;
      }
      if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) {
        return int.parse(hex, radix: 16) & 0xffffff;
      }
      final numeric = num.tryParse(text);
      if (numeric != null) return numeric.toInt() & 0xffffff;
    }
    return 0xffffff;
  }

  Future<String> login(
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    final store = _store;
    if (!store.hasCredentials(activeConfig.pluginName)) {
      throw RuleAuthRequiredException(activeConfig.pluginName);
    }
    try {
      return await _withHost(
        activeConfig,
        (host) => _loginAtHost(activeConfig, host, cancelToken: cancelToken),
        cancelToken: cancelToken,
      );
    } on RuleAuthRequiredException {
      rethrow;
    } on RuleAuthFailedException {
      rethrow;
    } on NetworkException catch (error) {
      throw RuleAuthFailedException(activeConfig.pluginName, cause: error);
    } catch (error) {
      throw RuleAuthFailedException(activeConfig.pluginName, cause: error);
    }
  }

  Future<String> resolvePlayUrl(
    RuleExecutionConfig config,
    String episodeUrl, {
    Map<String, Object?> playVariables = const <String, Object?>{},
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    final pluginName = activeConfig.pluginName;
    final store = _store;
    final resourceId = _text(
      playVariables['resourceId'] ?? playVariables['resource_id'] ?? episodeUrl,
    );
    final vid = _text(playVariables['vid'] ?? '');
    if (resourceId.isEmpty) {
      if (vid.isNotEmpty && lanercIsHttpUrl(vid) && !lanercIsAdUrl(vid)) {
        return vid;
      }
      throw const LanercException('当前剧集缺少 Lanerc 播放资源标识');
    }

    final host = await _getHost(activeConfig, cancelToken: cancelToken);
    final errors = <String>[];
    final credentialsConfigured = store.hasCredentials(pluginName);
    var loginFailure = false;
    String? token = store.tokenFor(pluginName)?.trim();
    if (token != null && token.isEmpty) token = null;
    var tokenAlreadyTried = false;
    String? url;

    // A user token is tried first. Anonymous v2 requests are still attempted
    // when no token exists because the upstream occasionally allows an episode
    // without an account; a returned ad URL is rejected like any other.
    if (token != null && token.isNotEmpty) {
      final attempt = await _tryV2Play(
        activeConfig,
        host,
        resourceId,
        token: token,
        cancelToken: cancelToken,
      );
      tokenAlreadyTried = true;
      url = attempt.url;
      if (url == null && attempt.error != null) errors.add(attempt.error!);
      if (url == null && credentialsConfigured) {
        try {
          token = await _loginAtHost(
            activeConfig,
            host,
            cancelToken: cancelToken,
          );
          tokenAlreadyTried = false;
        } catch (error) {
          loginFailure = true;
          token = null;
          errors.add('账号登录失败：$error');
        }
      } else if (url == null) {
        // A user-supplied token that the play endpoint rejects must not be
        // replayed; there is no password to obtain a replacement.
        token = null;
      }
    } else if (credentialsConfigured) {
      try {
        token = await _loginAtHost(
          activeConfig,
          host,
          cancelToken: cancelToken,
        );
      } catch (error) {
        loginFailure = true;
        errors.add('账号登录失败：$error');
      }
    }

    if (url == null &&
        token != null &&
        token.isNotEmpty &&
        !tokenAlreadyTried) {
      final attempt = await _tryV2Play(
        activeConfig,
        host,
        resourceId,
        token: token,
        cancelToken: cancelToken,
      );
      url = attempt.url;
      if (url == null && attempt.error != null) errors.add(attempt.error!);
    } else if (url == null && token == null) {
      final attempt = await _tryV2Play(
        activeConfig,
        host,
        resourceId,
        cancelToken: cancelToken,
      );
      url = attempt.url;
      if (url == null && attempt.error != null) errors.add(attempt.error!);
    }
    if (url != null) return url;

    final guestCredential = _validGuestCredential(pluginName);
    if (guestCredential != null) {
      final attempt = await _tryGuestPlay(
        activeConfig,
        host,
        resourceId,
        guestCredential,
        cancelToken: cancelToken,
      );
      url = attempt.url;
      if (url != null) return url;
      if (attempt.error != null) errors.add(attempt.error!);
      // A rejected guest credential should not be kept forever. The next
      // playback will ask the user to complete a fresh verification.
      await store.clearGuestCredential(pluginName);
    }

    if (!credentialsConfigured && guestCredential == null) {
      throw RuleAuthRequiredException(pluginName);
    }
    if (loginFailure && guestCredential == null) {
      throw RuleAuthFailedException(
        pluginName,
        cause: LanercException(errors.join('；')),
      );
    }
    throw LanercException(
      errors.isEmpty ? 'Lanerc 未返回可播放的视频地址' : errors.join('；'),
    );
  }

  Future<LanercGuestChallenge> requestGuestChallenge(
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    final data = await _withHost(
      activeConfig,
      (host) => _requestJsonAtHost(
        activeConfig,
        host,
        'app/v2/guest/captcha',
        method: 'POST',
        body: const <String, dynamic>{},
        signed: true,
        guestProfile: true,
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
    final challengeId = lanercFindDeepText(data, const {
      'challenge_id',
      'challengeId',
    });
    final image = lanercFindDeepText(data, const {
      'image',
      'captcha_image',
      'captchaImage',
      'pic',
    });
    if (challengeId == null || image == null) {
      throw const LanercException('Lanerc 游客验证码响应格式无效');
    }
    final optionCount =
        lanercIntValue(
          lanercFindDeepValue(data, const {'option_count', 'optionCount'}),
        ) ??
        4;
    final expiresIn =
        lanercIntValue(
          lanercFindDeepValue(data, const {'expires_in', 'expiresIn'}),
        ) ??
        180;
    if (optionCount < 1 || optionCount > 12) {
      throw const LanercException('Lanerc 游客验证码选项数量异常');
    }
    return LanercGuestChallenge(
      challengeId: challengeId,
      imageBytes: lanercDecodeImageBytes(image),
      optionCount: optionCount,
      expiresIn: expiresIn > 0 ? expiresIn : 180,
    );
  }

  Future<int> submitGuestChallenge(
    RuleExecutionConfig config, {
    required String challengeId,
    required int selected,
    CancelToken? cancelToken,
  }) async {
    final activeConfig = _lanercConfig(config);
    if (challengeId.trim().isEmpty || selected < 1 || selected > 12) {
      throw const LanercException('请选择有效的游客验证答案');
    }
    final data = await _withHost(
      activeConfig,
      (host) => _requestJsonAtHost(
        activeConfig,
        host,
        'app/v2/guest/credential',
        method: 'POST',
        body: <String, dynamic>{
          'challenge_id': challengeId,
          'selected': '$selected',
        },
        signed: true,
        guestProfile: true,
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
    final credential = lanercFindDeepText(data, const {
      'guest_credential',
      'guestCredential',
      'credential',
      'token',
    });
    if (credential == null) {
      throw const LanercException('Lanerc 游客验证未通过，请重新选择');
    }
    final expiresAt =
        lanercIntValue(
          lanercFindDeepValue(data, const {'expires_at', 'expiresAt'}),
        ) ??
        0;
    await _store.saveGuestCredential(
      activeConfig.pluginName,
      credential: credential,
      expiresAt: expiresAt,
    );
    return expiresAt;
  }

  String? _validGuestCredential(String pluginName) {
    final credential = _store.guestCredentialFor(pluginName);
    if (credential == null || credential.trim().isEmpty) return null;
    final expiresAt = _store.guestCredentialExpiresAtFor(pluginName);
    final now = _now().millisecondsSinceEpoch ~/ 1000;
    if (expiresAt != null && expiresAt > 0 && expiresAt <= now) {
      return null;
    }
    return credential.trim();
  }

  Future<String> _loginAtHost(
    RuleExecutionConfig config,
    String host, {
    CancelToken? cancelToken,
  }) async {
    final store = _store;
    final name = config.pluginName;
    if (!store.hasCredentials(name)) {
      throw RuleAuthRequiredException(name);
    }
    Object? data;
    try {
      data = await _requestJsonAtHost(
        config,
        host,
        'app/user/login',
        method: 'POST',
        body: <String, dynamic>{
          'account': store.usernameFor(name) ?? '',
          'pwd': lanercMd5Hex(store.passwordFor(name) ?? ''),
        },
        cancelToken: cancelToken,
      );
    } on NetworkException {
      rethrow;
    } catch (error) {
      throw RuleAuthFailedException(name, cause: error);
    }
    final token = lanercFindDeepText(data, const {
      'access_token',
      'accessToken',
      'token',
    });
    if (token == null) {
      throw RuleAuthFailedException(
        name,
        cause: const LanercException('Lanerc 登录响应中缺少访问令牌'),
      );
    }
    final refresh = lanercFindDeepText(data, const {
      'refresh_token',
      'refreshToken',
    });
    await store.saveTokens(name, token: token, refreshToken: refresh);
    return token;
  }

  Future<_PlayAttempt> _tryV2Play(
    RuleExecutionConfig config,
    String host,
    String resourceId, {
    String? token,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _transport.send(
        LanercTransportRequest(
          url: _joinUrl(host, 'app/v2/play'),
          method: 'POST',
          headers: <String, dynamic>{
            'content-type': 'application/json',
            'accept': 'application/x-protobuf',
            'user-agent': lanercAppUserAgent,
            if (token != null && token.isNotEmpty)
              // The upstream login token is sent verbatim (no "Bearer ").
              'authorization': token,
          },
          body: jsonEncode(<String, dynamic>{'resource_id': resourceId}),
          directConnection: config.directConnection,
          cancelToken: cancelToken,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _PlayAttempt(error: 'Lanerc 播放接口返回 HTTP ${response.statusCode}');
      }
      final url = lanercDecodePlayUrl(response.bytes);
      if (!lanercIsHttpUrl(url)) {
        return const _PlayAttempt(error: 'Lanerc 播放接口返回了无效地址');
      }
      if (lanercIsAdUrl(url) &&
          !await _hasVideoSignature(config, url, cancelToken)) {
        return const _PlayAttempt(error: 'Lanerc 播放接口返回的是广告素材，需要重试或使用账号/游客验证');
      }
      return _PlayAttempt(url: url);
    } on NetworkException catch (error) {
      return _PlayAttempt(error: 'Lanerc 播放请求失败：${error.message}');
    } on LanercException catch (error) {
      return _PlayAttempt(error: error.message);
    } catch (error) {
      return _PlayAttempt(error: 'Lanerc 播放响应无法解析：$error');
    }
  }

  Future<_PlayAttempt> _tryGuestPlay(
    RuleExecutionConfig config,
    String host,
    String resourceId,
    String guestCredential, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _transport.send(
        LanercTransportRequest(
          url: _joinUrl(host, 'app/v2/guest/play'),
          method: 'POST',
          headers: const <String, dynamic>{
            'content-type': 'application/json',
            'accept': 'application/x-protobuf',
            'user-agent': lanercAppUserAgent,
          },
          body: jsonEncode(<String, dynamic>{
            'resource_id': resourceId,
            'guest_credential': guestCredential,
          }),
          directConnection: config.directConnection,
          cancelToken: cancelToken,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _PlayAttempt(
          error: 'Lanerc 游客播放接口返回 HTTP ${response.statusCode}',
        );
      }
      final url = lanercDecodePlayUrl(response.bytes);
      if (!lanercIsHttpUrl(url)) {
        return const _PlayAttempt(error: 'Lanerc 游客播放接口返回了无效地址');
      }
      if (lanercIsAdUrl(url) &&
          !await _hasVideoSignature(config, url, cancelToken)) {
        return const _PlayAttempt(error: 'Lanerc 游客播放接口只返回了广告素材');
      }
      return _PlayAttempt(url: url);
    } on NetworkException catch (error) {
      return _PlayAttempt(error: 'Lanerc 游客播放请求失败：${error.message}');
    } on LanercException catch (error) {
      return _PlayAttempt(error: error.message);
    } catch (error) {
      return _PlayAttempt(error: 'Lanerc 游客播放响应无法解析：$error');
    }
  }

  /// Some Lanerc CDN URLs look like ad creatives (e.g. a `.png` path under
  /// `/image-adcluemagicsite/`) but the upstream serves a full MP4 with
  /// `Content-Type: image/png`. Probe a small byte range and trust the magic
  /// bytes instead of the misleading URL or MIME type.
  Future<bool> _hasVideoSignature(
    RuleExecutionConfig config,
    String url, [
    CancelToken? cancelToken,
  ]) async {
    try {
      final response = await _transport.send(
        LanercTransportRequest(
          url: url,
          headers: const <String, dynamic>{
            'user-agent': lanercAppUserAgent,
            'range': 'bytes=0-511',
          },
          directConnection: config.directConnection,
          cancelToken: cancelToken,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      return _looksLikeVideoBytes(response.bytes);
    } catch (_) {
      return false;
    }
  }

  bool _looksLikeVideoBytes(Uint8List bytes) {
    if (bytes.length >= 8) {
      final boxType = String.fromCharCodes(bytes.sublist(4, 8));
      if (const <String>{'ftyp', 'moov', 'mdat', 'styp'}.contains(boxType)) {
        return true;
      }
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x1a &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xdf &&
        bytes[3] == 0xa3) {
      return true;
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x46 &&
        bytes[1] == 0x4c &&
        bytes[2] == 0x56) {
      return true;
    }
    if (bytes.length >= 7 &&
        String.fromCharCodes(bytes.sublist(0, 7)) == '#EXTM3U') {
      return true;
    }
    if (bytes.length > 188 && bytes[0] == 0x47 && bytes[188] == 0x47) {
      return true;
    }
    return false;
  }

  Future<dynamic> _requestJsonAtHost(
    RuleExecutionConfig config,
    String host,
    String path, {
    String method = 'GET',
    Object? body,
    bool signed = false,
    bool guestProfile = false,
    CancelToken? cancelToken,
  }) async {
    final requestPath = signed ? lanercSignPath(path) : path;
    final hasBody = body != null;
    final response = await _transport.send(
      LanercTransportRequest(
        url: _joinUrl(host, requestPath),
        method: method,
        headers: <String, dynamic>{
          'accept': 'application/json',
          'user-agent': guestProfile
              ? lanercGuestUserAgent
              : lanercAppUserAgent,
          if (hasBody)
            'content-type': guestProfile
                ? lanercGuestContentType
                : 'application/json',
        },
        body: hasBody ? jsonEncode(body) : null,
        directConnection: config.directConnection,
        cancelToken: cancelToken,
      ),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Lanerc 接口返回 HTTP ${response.statusCode}';
      try {
        final parsed = jsonDecode(
          utf8.decode(response.bytes, allowMalformed: true),
        );
        final serverMessage = lanercFindDeepText(parsed, const {
          'msg',
          'message',
          'error',
        });
        if (serverMessage != null) message = serverMessage;
      } catch (_) {}
      throw LanercHttpException(message, statusCode: response.statusCode);
    }
    final decoded = lanercDecodeEnvelope(
      utf8.decode(response.bytes, allowMalformed: true),
    );
    return lanercUnwrapData(decoded);
  }

  Future<T> _withHost<T>(
    RuleExecutionConfig config,
    Future<T> Function(String host) action, {
    CancelToken? cancelToken,
  }) async {
    final host = await _getHost(config, cancelToken: cancelToken);
    try {
      return await action(host);
    } on NetworkException catch (error) {
      if (!_isRetryableHostError(error)) rethrow;
      _hostCache.remove(_hostKey(config));
      final retryHost = await _getHost(
        config,
        refresh: true,
        cancelToken: cancelToken,
      );
      return await action(retryHost);
    } on LanercHttpException catch (error) {
      if (error.statusCode < 500) rethrow;
      _hostCache.remove(_hostKey(config));
      final retryHost = await _getHost(
        config,
        refresh: true,
        cancelToken: cancelToken,
      );
      return await action(retryHost);
    }
  }

  Future<String> _getHost(
    RuleExecutionConfig config, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final lanerc = config.lanercConfig!;
    final override = lanerc.apiHost.trim();
    if (override.isNotEmpty) {
      final normalized = lanercNormalizeHost(override);
      if (normalized.isEmpty) {
        throw const LanercException('Lanerc apiHost 不是有效的 HTTPS 地址');
      }
      return normalized;
    }
    final key = _hostKey(config);
    final cached = _hostCache[key];
    if (!refresh && cached != null && cached.expiresAt.isAfter(_now())) {
      return cached.host;
    }
    final host = await _discoverHost(config, cancelToken: cancelToken);
    if (host.isEmpty) {
      throw const LanercException('Lanerc API 节点发现失败，请检查网络或稍后重试');
    }
    _hostCache[key] = _HostCacheEntry(host, _now().add(_hostCacheTtl));
    return host;
  }

  Future<String> _discoverHost(
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
  }) async {
    final stopwatch = Stopwatch()..start();
    for (final resolver in lanercDohResolvers) {
      if (stopwatch.elapsed >= _discoveryBudget) break;
      final batches = await Future.wait<List<String>>([
        for (final name in lanercDohNames)
          _queryDoh(resolver, name, config, cancelToken: cancelToken),
      ]);
      final hosts = <String>[];
      for (final batch in batches) {
        for (final host in batch) {
          if (!hosts.contains(host)) hosts.add(host);
        }
      }
      for (final host in hosts) {
        if (stopwatch.elapsed >= _discoveryBudget) break;
        if (await _probeHost(host, config, cancelToken: cancelToken)) {
          return host;
        }
      }
    }
    for (final candidate in lanercFallbackHosts) {
      if (stopwatch.elapsed >= _discoveryBudget) break;
      final host = lanercNormalizeHost(candidate);
      if (host.isEmpty) continue;
      if (await _probeHost(host, config, cancelToken: cancelToken)) {
        return host;
      }
    }
    return '';
  }

  Future<List<String>> _queryDoh(
    String resolver,
    String name,
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
  }) async {
    try {
      final separator = resolver.contains('?') ? '&' : '?';
      final url =
          '$resolver${separator}name=${Uri.encodeQueryComponent(name)}&type=TXT';
      final response = await _transport
          .send(
            LanercTransportRequest(
              url: url,
              headers: const <String, dynamic>{
                'accept': 'application/dns-json',
                'user-agent': lanercAppUserAgent,
              },
              directConnection: config.directConnection,
              cancelToken: cancelToken,
            ),
          )
          .timeout(_dnsTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const <String>[];
      }
      final parsed = jsonDecode(utf8.decode(response.bytes));
      if (parsed is! Map) return const <String>[];
      final rawAnswers = parsed['Answer'];
      final answers = rawAnswers is List
          ? rawAnswers
          : (rawAnswers == null ? const <Object?>[] : <Object?>[rawAnswers]);
      final hosts = <String>[];
      for (final answer in answers) {
        final rawData = answer is Map ? answer['data'] : answer;
        final chunks = rawData is List ? rawData : <Object?>[rawData];
        for (final chunk in chunks) {
          if (chunk == null) continue;
          final plain = lanercDecryptDohText(chunk.toString());
          if (plain == null) continue;
          final host = lanercNormalizeHost(plain);
          if (host.isNotEmpty && !hosts.contains(host)) hosts.add(host);
        }
      }
      return hosts;
    } catch (_) {
      return const <String>[];
    }
  }

  Future<bool> _probeHost(
    String host,
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _transport
          .send(
            LanercTransportRequest(
              url: _joinUrl(host, lanercHealthPath()),
              headers: const <String, dynamic>{
                'accept': 'application/json',
                'user-agent': lanercAppUserAgent,
              },
              directConnection: config.directConnection,
              cancelToken: cancelToken,
            ),
          )
          .timeout(_probeTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final parsed = jsonDecode(utf8.decode(response.bytes));
      if (parsed is! Map) return false;
      final status = parsed['status'];
      if (status == true || status.toString().toLowerCase() == 'true') {
        return true;
      }
      final code = lanercIntValue(parsed['code']);
      return code == 0 || code == 200 || code == 201;
    } catch (_) {
      return false;
    }
  }

  bool _isRetryableHostError(NetworkException error) {
    switch (error.type) {
      case NetworkExceptionType.cancel:
      case NetworkExceptionType.parseError:
        return false;
      case NetworkExceptionType.badResponse:
        return (error.statusCode ?? 0) >= 500;
      default:
        return true;
    }
  }

  List<Object?> _videoItems(Object? value) {
    if (value is List) return value;
    if (value is Map) return value.values.toList();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return const <Object?>[];
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) return decoded;
        if (decoded is Map) return decoded.values.toList();
      } catch (_) {}
      return trimmed.split('#');
    }
    return const <Object?>[];
  }

  _PlayEpisodePart _episodePart(Object? value, String fallbackName) {
    if (value is Map) {
      String firstText(List<String> keys) {
        for (final key in keys) {
          final candidate = _text(value[key]);
          if (candidate.isNotEmpty) return candidate;
        }
        return '';
      }

      final resourceId = firstText(const ['resource_id', 'resourceId']);
      final vid = firstText(const [
        'resource_id',
        'resourceId',
        'vid',
        'video_id',
        'id',
        'url',
        'value',
      ]);
      return _PlayEpisodePart(
        name: firstText(const ['title', 'name']),
        resourceId: resourceId,
        vid: vid,
        canPlayWithoutLogin: lanercBoolValue(
          value['can_play_without_login'] ?? value['canPlayWithoutLogin'],
        ),
      );
    }
    final raw = _text(value);
    final parts = raw.split(r'$');
    var vid = parts.length > 1 ? parts.last.trim() : raw;
    for (var i = 1; i < parts.length; i++) {
      final candidate = parts[i].trim();
      if (RegExp(r'^https?://', caseSensitive: false).hasMatch(candidate)) {
        vid = candidate;
        break;
      }
    }
    return _PlayEpisodePart(
      name: parts.first.trim(),
      resourceId: '',
      vid: vid,
      canPlayWithoutLogin: true,
    );
  }

  String _joinUrl(String host, String path) {
    final base = host.endsWith('/') ? host : '$host/';
    return '$base${path.replaceFirst(RegExp(r'^/+'), '')}';
  }

  String _text(Object? value) => value == null ? '' : value.toString().trim();
}
