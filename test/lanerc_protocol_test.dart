import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/plugin/lanerc_protocol.dart';

import 'lanerc_fixtures.dart';

void main() {
  group('Lanerc protocol primitives', () {
    test('restores the permuted Base64 alphabet in order', () {
      expect(lanercRestoreAlphabet('159/-!@#*&'), '915+/915+/');
    });

    test('builds punctuation-insensitive search keys', () {
      expect(lanercSearchKey('学生会也有洞！'), lanercSearchKey('学生 会 也有洞'));
      expect(lanercSearchKey('Ｒｅ：Ｚｅｒｏ'), 'rezero');
      expect(lanercSearchKey('学生会也有洞！'), isNot(lanercSearchKey('学生会的一己之见')));
    });

    test('decrypts code=201 envelopes with the permuted alphabet', () {
      final payload = <String, Object>{
        'search_vods': [
          <String, Object>{'id': 59, 'vod_name': '紫罗兰永恒花园'},
        ],
      };
      final decoded = lanercDecodeEnvelope(encryptedEnvelope(payload));
      expect(lanercUnwrapData(decoded), payload);
    });

    test('unwraps nested data envelopes', () {
      expect(
        lanercUnwrapData({
          'data': {
            'data': {'id': 7},
          },
        }),
        {'id': 7},
      );
    });

    test('decrypts DoH TXT host answers', () {
      final encrypted = encodeDohTxt('https://api.example.test/');
      expect(lanercDecryptDohText('"$encrypted"'), 'https://api.example.test/');
      expect(lanercDecryptDohText('not-base64!!'), isNull);
    });

    test('signs paths with the documented MD5 input', () {
      final signed = lanercSignPath(
        'app/vod/search?keyword=test',
        epochSeconds: 1700000000,
        nonce: 'abc123',
      );
      expect(
        signed,
        'app/vod/search?keyword=test&sign=1700000000-abc123-'
        'fca624984c6c6085547082e568837b0d',
      );
    });

    test('normalizes only HTTPS API hosts', () {
      expect(
        lanercNormalizeHost('api777.jngaoke.cn'),
        'https://api777.jngaoke.cn/',
      );
      expect(lanercNormalizeHost('http://api777.jngaoke.cn/path?x=1'), '');
      expect(lanercNormalizeHost('https://user:pass@example.com/'), '');
    });

    test('decodes protobuf varints, bytes and fixed fields', () {
      final fields = lanercParseProto(
        Uint8List.fromList(<int>[
          0x08, 0x96, 0x01, // field 1 varint 150
          0x12, 0x02, 0x68, 0x69, // field 2 bytes "hi"
          0x1d, 0x01, 0x02, 0x03, 0x04, // field 3 fixed32
        ]),
      );
      expect(fields.map((field) => field.number), [1, 2, 3]);
      expect(fields.first.value, 150);
      expect(utf8.decode(fields[1].value as Uint8List), 'hi');
      expect((fields[2].value as Uint8List).length, 4);
    });

    test('decrypts play protobuf with AES-GCM and inner field 1', () {
      final response = makeLanercPlayResponse(
        'https://media.example.test/master.m3u8',
      );
      expect(
        lanercDecodePlayUrl(response),
        'https://media.example.test/master.m3u8',
      );
    });

    test('rejects a tampered play response', () {
      final response = makeLanercPlayResponse(
        'https://media.example.test/master.m3u8',
      );
      final tampered = Uint8List.fromList(response)..[response.length - 1] ^= 1;
      expect(() => lanercDecodePlayUrl(tampered), throwsA(isA<Exception>()));
    });

    test('recognizes the known ad stream markers', () {
      expect(
        lanercIsAdUrl(
          'https://p2-kling.klingai.com/bs2/image-adcluemagicsite/a.png',
        ),
        isTrue,
      );
      expect(lanercIsAdUrl('https://cdn.example.test/video.m3u8'), isFalse);
    });

    test('validates guest challenge image data URLs', () {
      expect(
        lanercDecodeImageBytes('data:image/png;base64,AQID'),
        Uint8List.fromList([1, 2, 3]),
      );
      expect(
        () => lanercDecodeImageBytes('not-an-image'),
        throwsA(isA<LanercException>()),
      );
    });
  });
}
