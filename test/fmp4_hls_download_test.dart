// Regression coverage for upstream fMP4 HLS downloads: separate audio
// renditions, EXT-X-MAP initialization sections and byte-range segments.
// The integration tests use a loopback origin and isolated temp storage.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/m3u8_parser.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TempPaths extends PathProviderPlatform {
  _TempPaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

const String _fmp4Master = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Commentary",DEFAULT=NO,URI="commentary.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Main",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="other",NAME="Other",DEFAULT=YES,URI="other.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",DEFAULT=YES,URI="subs.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=1000,AUDIO="aud"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,AUDIO="aud"
video.m3u8
''';

const String _fmp4Video = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-TARGETDURATION:4
#EXT-X-PLAYLIST-TYPE:VOD
#EXT-X-MAP:URI="init-video.mp4",BYTERANGE="8@0"
#EXTINF:4.0,
#EXT-X-BYTERANGE:12@0
video.m4s
#EXTINF:3.5,
#EXT-X-BYTERANGE:10
video.m4s
#EXT-X-ENDLIST
''';

const String _fmp4Audio = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-TARGETDURATION:4
#EXT-X-PLAYLIST-TYPE:VOD
#EXT-X-MAP:URI="init-audio.mp4",BYTERANGE="6@0"
#EXTINF:4.0,
#EXT-X-BYTERANGE:7@0
audio.m4s
#EXTINF:3.5,
#EXT-X-BYTERANGE:8
audio.m4s
#EXT-X-ENDLIST
''';

List<int> _bytes(int first, int count) =>
    List<int>.generate(count, (index) => first + index);

final List<int> _initVideo = _bytes(0, 8);
final List<int> _videoMedia = _bytes(100, 22);
final List<int> _initAudio = _bytes(200, 6);
final List<int> _audioMedia = _bytes(220, 15);

class _RecordedRequest {
  const _RecordedRequest(this.path, this.range, this.encoding, this.status);

  final String path;
  final String? range;
  final String? encoding;
  final int status;
}

/// Loopback HLS origin serving fMP4 init sections and segment bytes via Range.
class _Fmp4Server {
  _Fmp4Server._(this._server, this.muxed);

  final HttpServer _server;
  final bool muxed;
  late final StreamSubscription<HttpRequest> _subscription;
  final List<_RecordedRequest> requests = [];

  late final Map<String, List<int>> _resources = {
    '/fmp4/init-video.mp4': _initVideo,
    '/fmp4/video.m4s': _videoMedia,
    '/fmp4/init-audio.mp4': _initAudio,
    '/fmp4/audio.m4s': _audioMedia,
  };

  static Future<_Fmp4Server> start({bool muxed = false}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final instance = _Fmp4Server._(server, muxed);
    instance._subscription = server.listen(instance._handle);
    return instance;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    await _subscription.cancel();
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    final encoding = request.headers.value(HttpHeaders.acceptEncodingHeader);
    var status = HttpStatus.ok;
    var body = <int>[];
    String? contentRange;

    if (path == '/fmp4/master.m3u8') {
      body = _masterPlaylist(muxed: muxed).codeUnits;
    } else if (path == '/fmp4/video.m3u8') {
      body = _fmp4Video.codeUnits;
    } else if (path == '/fmp4/audio.m3u8') {
      body = _fmp4Audio.codeUnits;
    } else if (_resources[path] case final resource?) {
      if (rangeHeader == null) {
        body = resource;
      } else {
        final match = RegExp(
          r'^bytes=(\d+)-(\d+)$',
        ).firstMatch(rangeHeader.trim());
        if (match == null) {
          status = HttpStatus.requestedRangeNotSatisfiable;
          contentRange = 'bytes */${resource.length}';
        } else {
          final start = int.parse(match.group(1)!);
          final end = int.parse(match.group(2)!);
          if (start < 0 || end < start || end >= resource.length) {
            status = HttpStatus.requestedRangeNotSatisfiable;
            contentRange = 'bytes */${resource.length}';
          } else {
            status = HttpStatus.partialContent;
            contentRange = 'bytes $start-$end/${resource.length}';
            body = resource.sublist(start, end + 1);
          }
        }
      }
    } else {
      status = HttpStatus.notFound;
    }

    requests.add(_RecordedRequest(path, rangeHeader, encoding, status));
    if (contentRange != null) {
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        contentRange,
      );
    }
    request.response
      ..statusCode = status
      ..headers.contentType = path.endsWith('.m3u8')
          ? ContentType('application', 'vnd.apple.mpegurl')
          : ContentType('video', 'mp4')
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..contentLength = body.length
      ..add(body);
    await request.response.close();
  }
}

String _masterPlaylist({required bool muxed}) {
  if (!muxed) return _fmp4Master;
  return '#EXTM3U\n#EXT-X-VERSION:7\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=1800000,RESOLUTION=1280x720\n'
      'video.m3u8\n';
}

late Directory _taskRoot;
late PathProviderPlatform _originalPaths;
late HttpOverrides? _originalHttpOverrides;
late Level _originalLogLevel;

DownloadEpisode _pendingEpisode(String directory) => DownloadEpisode(
  1,
  'synthetic',
  0,
  DownloadStatus.pending,
  0,
  0,
  0,
  '',
  directory,
  '',
  null,
  '',
  0,
  '',
);

DownloadRequest _request(String key, DownloadEpisode episode, String url) =>
    DownloadRequest(
      recordKey: key,
      bangumiId: 1,
      bangumiName: 'Synthetic',
      pluginName: 'm3u8-fmp4',
      episodeNumber: 1,
      m3u8Url: url,
      httpHeaders: const {},
      adBlockerEnabled: false,
      episode: episode,
    );

Future<DownloadEpisode> _awaitTerminal(
  DownloadManager manager,
  DownloadEpisode episode,
) {
  final completer = Completer<DownloadEpisode>();
  manager.onProgress = (_, _, current, _) {
    if (!identical(current, episode) || completer.isCompleted) return;
    if (current.status == DownloadStatus.completed ||
        current.status == DownloadStatus.failed ||
        current.status == DownloadStatus.paused) {
      completer.complete(current);
    }
  };
  return completer.future.timeout(const Duration(seconds: 30));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    _originalLogLevel = Logger.level;
    _originalPaths = PathProviderPlatform.instance;
    _originalHttpOverrides = HttpOverrides.current;
    Logger.level = Level.off;

    _taskRoot = await Directory.systemTemp.createTemp('kazumi-fmp4-download-');
    final hiveDir = await _taskRoot.createTemp('hive-');
    PathProviderPlatform.instance = _TempPaths(hiveDir.path);
    HttpOverrides.global = null;
    Hive.init(hiveDir.path);
    await GStorage.init();
    await GStorage.putSetting(SettingsKeys.proxyEnable, false);
    DioFactory.reset();
  });

  tearDownAll(() async {
    DioFactory.reset();
    await Hive.close();
    HttpOverrides.global = _originalHttpOverrides;
    PathProviderPlatform.instance = _originalPaths;
    Logger.level = _originalLogLevel;
    await _taskRoot.delete(recursive: true);
  });

  group('fMP4 HLS parser', () {
    test('selects the default audio rendition for the best variant', () {
      final master = M3u8Parser.parseMasterPlaylist(
        _fmp4Master,
        'https://cdn.example/fmp4/master.m3u8',
      );

      expect(master.bestVariant.bandwidth, 2000000);
      expect(master.bestVariant.audioGroup, 'aud');
      expect(master.bestVariant.uri, 'https://cdn.example/fmp4/video.m3u8');
      expect(master.audioUris, {
        'aud': 'https://cdn.example/fmp4/audio.m3u8',
        'other': 'https://cdn.example/fmp4/other.m3u8',
      });
      expect(master.audioUris.containsKey('subs'), isFalse);
    });

    test('resolves byte ranges, map keys and nested media metadata', () async {
      const content = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-TARGETDURATION:4
#EXT-X-PLAYLIST-TYPE:VOD
#EXT-X-KEY:METHOD=AES-128,URI="first.key"
#EXT-X-MAP:URI="init.mp4",BYTERANGE="8@100"
#EXTINF:4.0,
#EXT-X-BYTERANGE:12@0
video.m4s
#EXT-X-KEY:METHOD=AES-128,URI="second.key",IV=0x01
#EXTINF:3.5,
#EXT-X-BYTERANGE:10
video.m4s
#EXT-X-ENDLIST
''';
      const url = 'https://cdn.example/fmp4/video/index.m3u8';
      final playlist = M3u8Parser.parseMediaPlaylist(content, url);
      final first = playlist.segments[0];
      final second = playlist.segments[1];
      expect(first.byteRange, (offset: 0, length: 12));
      expect(second.byteRange, (offset: 12, length: 10));
      expect(first.map?.uri, 'https://cdn.example/fmp4/video/init.mp4');
      expect(first.map?.byteRange, (offset: 100, length: 8));
      expect(second.map, first.map);
      expect(first.map?.key?.uri, 'https://cdn.example/fmp4/video/first.key');
      expect(second.key?.uri, 'https://cdn.example/fmp4/video/second.key');
      expect(M3u8Parser.extractUniqueKeys(playlist).map((key) => key.uri), [
        'https://cdn.example/fmp4/video/first.key',
        'https://cdn.example/fmp4/video/second.key',
      ]);

      final local = M3u8Parser.buildLocalM3u8(
        playlist.segments,
        targetDuration: playlist.targetDuration,
        keyUriToLocal: {
          first.map!.key!.uri: 'key_0.key',
          second.key!.uri: 'key_1.key',
        },
        mapToLocal: {first.map!: 'init_0.mp4'},
      );
      expect(local, contains('#EXT-X-VERSION:7'));
      expect(local, contains('#EXT-X-MAP:URI="init_0.mp4"'));
      expect(local, contains('#EXT-X-KEY:METHOD=AES-128,URI="key_0.key"'));
      expect(
        local,
        contains('#EXT-X-KEY:METHOD=AES-128,URI="key_1.key",IV=0x01'),
      );
      expect(local, contains('seg_00000.m4s'));
      expect(local, contains('seg_00001.m4s'));
      expect(local, isNot(contains('#EXT-X-BYTERANGE')));

      final outer = M3u8Parser.parseMediaPlaylist(
        '#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\n'
            'video/index.m3u8\n#EXT-X-ENDLIST\n',
        'https://cdn.example/fmp4/outer.m3u8',
      );
      final resolved = await M3u8Parser.resolveNestedSegments(outer.segments, (
        childUrl,
      ) async {
        expect(childUrl, url);
        return content;
      });
      expect(resolved, hasLength(2));
      expect(resolved[0].byteRange, (offset: 0, length: 12));
      expect(resolved[1].byteRange, (offset: 12, length: 10));
      expect(resolved[0].map?.byteRange, (offset: 100, length: 8));
      expect(resolved[1].map, resolved[0].map);
      expect(resolved[1].key?.uri, 'https://cdn.example/fmp4/video/second.key');
    });
  });

  test(
    'downloads fMP4 video with separate audio and resumes without redownloading',
    () async {
      final server = await _Fmp4Server.start();
      addTearDown(server.close);
      final output = await _taskRoot.createTemp('separate-audio-');
      final episode = _pendingEpisode(output.path);
      final manager = DownloadManager();
      addTearDown(() => manager.cancel('separate-audio', 1));
      final request = _request(
        'separate-audio',
        episode,
        '${server.baseUrl}/fmp4/master.m3u8',
      );
      final terminal = _awaitTerminal(manager, episode);
      await manager.enqueue(request);
      await terminal;

      expect(
        episode.status,
        DownloadStatus.completed,
        reason: episode.errorMessage,
      );
      expect(episode.errorMessage, isEmpty);
      expect(episode.totalSegments, 6);
      expect(episode.downloadedSegments, 6);
      expect(episode.progressPercent, 1.0);

      Future<List<int>> read(String name) =>
          File(p.join(output.path, name)).readAsBytes();
      expect(await read('init_0.mp4'), _initVideo);
      expect(await read('init_1.mp4'), _initAudio);
      expect(await read('seg_00000.m4s'), _videoMedia.sublist(0, 12));
      expect(await read('seg_00001.m4s'), _videoMedia.sublist(12));
      expect(await read('audio_00000.m4s'), _audioMedia.sublist(0, 7));
      expect(await read('audio_00001.m4s'), _audioMedia.sublist(7));

      final mediaRequests = server.requests
          .where((entry) => !entry.path.endsWith('.m3u8'))
          .toList();
      expect(mediaRequests, hasLength(6));
      expect(mediaRequests.every((entry) => entry.status == 206), isTrue);
      expect(
        mediaRequests.every((entry) => entry.encoding == 'identity'),
        isTrue,
      );
      final rangesByPath = <String, Set<String?>>{};
      for (final entry in mediaRequests) {
        rangesByPath.putIfAbsent(entry.path, () => {}).add(entry.range);
      }
      expect(rangesByPath, {
        '/fmp4/init-video.mp4': {'bytes=0-7'},
        '/fmp4/video.m4s': {'bytes=0-11', 'bytes=12-21'},
        '/fmp4/init-audio.mp4': {'bytes=0-5'},
        '/fmp4/audio.m4s': {'bytes=0-6', 'bytes=7-14'},
      });
      expect(
        server.requests.any((entry) => entry.path.endsWith('commentary.m3u8')),
        isFalse,
      );
      expect(
        server.requests.any((entry) => entry.path.endsWith('other.m3u8')),
        isFalse,
      );

      final master = await File(episode.localM3u8Path).readAsString();
      expect(master, contains('#EXT-X-MEDIA:TYPE=AUDIO'));
      expect(master, contains('URI="audio.m3u8"'));
      expect(master, contains('BANDWIDTH=2000000'));
      expect(master, contains('AUDIO="audio"'));
      expect(master, contains('video.m3u8'));
      final video = await File(
        p.join(output.path, 'video.m3u8'),
      ).readAsString();
      expect(video, contains('#EXT-X-VERSION:7'));
      expect(video, contains('#EXT-X-MAP:URI="init_0.mp4"'));
      expect(video, contains('seg_00000.m4s'));
      expect(video, contains('seg_00001.m4s'));
      expect(video, isNot(contains('EXT-X-BYTERANGE')));
      final audio = await File(
        p.join(output.path, 'audio.m3u8'),
      ).readAsString();
      expect(audio, contains('#EXT-X-MAP:URI="init_1.mp4"'));
      expect(audio, contains('audio_00000.m4s'));
      expect(audio, contains('audio_00001.m4s'));

      server.requests.clear();
      final resumed = _awaitTerminal(manager, episode);
      await manager.resume(request);
      await resumed;
      expect(
        episode.status,
        DownloadStatus.completed,
        reason: episode.errorMessage,
      );
      expect(episode.downloadedSegments, 6);
      expect(
        server.requests.where((entry) => !entry.path.endsWith('.m3u8')),
        isEmpty,
      );
      expect(await read('seg_00000.m4s'), _videoMedia.sublist(0, 12));
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test('muxed fMP4 master writes one local media playlist', () async {
    final server = await _Fmp4Server.start(muxed: true);
    addTearDown(server.close);
    final output = await _taskRoot.createTemp('muxed-');
    final episode = _pendingEpisode(output.path);
    final manager = DownloadManager();
    addTearDown(() => manager.cancel('muxed', 1));
    final terminal = _awaitTerminal(manager, episode);
    await manager.enqueue(
      _request('muxed', episode, '${server.baseUrl}/fmp4/master.m3u8'),
    );
    await terminal;

    expect(
      episode.status,
      DownloadStatus.completed,
      reason: episode.errorMessage,
    );
    expect(episode.totalSegments, 3);
    expect(
      server.requests.any((entry) => entry.path == '/fmp4/audio.m3u8'),
      isFalse,
    );
    expect(
      await File(p.join(output.path, 'init_0.mp4')).readAsBytes(),
      _initVideo,
    );
    expect(
      await File(p.join(output.path, 'seg_00000.m4s')).readAsBytes(),
      _videoMedia.sublist(0, 12),
    );
    expect(
      await File(p.join(output.path, 'seg_00001.m4s')).readAsBytes(),
      _videoMedia.sublist(12),
    );
    expect(await File(p.join(output.path, 'video.m3u8')).exists(), isFalse);
    expect(await File(p.join(output.path, 'audio.m3u8')).exists(), isFalse);
    final playlist = await File(episode.localM3u8Path).readAsString();
    expect(playlist, contains('#EXT-X-MAP:URI="init_0.mp4"'));
    expect(playlist, contains('seg_00000.m4s'));
    expect(playlist, contains('seg_00001.m4s'));
    expect(playlist, isNot(contains('EXT-X-STREAM-INF')));
  }, timeout: const Timeout(Duration(seconds: 60)));
}
