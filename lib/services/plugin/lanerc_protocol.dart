import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;

// Public protocol constants recovered from the Lanerc app protocol (the
// matching reverse-engineering notes confirm these constants belong to app
// version 1.08 / package com.clggjv.xcjfmd.ffo). They are not user secrets.
const String lanercDohDecryptKey = '2dd30ebfb8ed481a3317036eaf7ed3da';
const String lanercHealthSecret = '4x2g5efd84fb46a9';
const String lanercApiDecryptKey = '8f81c2519e3b661834219e7142000093';
const String lanercPlayDecryptKeyHex =
    '5a31fe3201838a69e8f9c135f7905db25208fbc6bc3f0a9b017fc5139a451108';

const String lanercAppUserAgent = 'Dart/3.9.2';
const String lanercGuestUserAgent = 'Dart/3.9 (dart:io)';
const String lanercGuestContentType = 'application/json; charset=utf-8';

const List<String> lanercDohNames = [
  'dohx.lanerc.moe',
  'doh.lanercdns1.cc',
  'doh.uminadns2.cc',
];

const List<String> lanercDohResolvers = [
  'https://doh.pub/resolve',
  'https://dns.alidns.com/resolve',
  'https://doh.360.cn/resolve',
  'https://1.12.12.12/resolve',
  'https://223.5.5.5/resolve',
  'https://dns.google/resolve',
];

const List<String> lanercFallbackHosts = [
  'https://api777.jngaoke.cn/',
  'https://dapi.jngaoke.cn/',
  'https://lol.jngaoke.cn/',
  'https://v3.yyghk.com/',
  'https://server.jngaoke.cn/',
];

const List<String> lanercAdMarkers = [
  'image-adcluemagicsite',
  'adclue',
  'ad_alliance',
  'adcluemagicsite',
];

class LanercException implements Exception {
  const LanercException(this.message);

  final String message;

  @override
  String toString() => 'LanercException: $message';
}

class LanercHttpException extends LanercException {
  const LanercHttpException(super.message, {required this.statusCode});

  final int statusCode;
}

class LanercProtoField {
  const LanercProtoField(this.number, this.wireType, this.value);

  final int number;
  final int wireType;
  final Object value;
}

/// Restores the site's permuted Base64 alphabet.
///
/// This intentionally mirrors the chained replacements in the server/app
/// implementation. The intermediate replacements overlap, so a character map
/// is not equivalent.
String lanercRestoreAlphabet(String value) {
  return value
      .replaceAll('1', '!')
      .replaceAll('5', '@')
      .replaceAll('9', '#')
      .replaceAll('/', '*')
      .replaceAll('-', '&')
      .replaceAll('!', '9')
      .replaceAll('@', '1')
      .replaceAll('#', '5')
      .replaceAll('*', '+')
      .replaceAll('&', '/');
}

Uint8List _decryptAesEcb(List<int> ciphertext, List<int> key) {
  if (ciphertext.isEmpty || ciphertext.length % 16 != 0) {
    throw const LanercException('Lanerc AES-ECB 密文长度无效');
  }
  final input = Uint8List.fromList(ciphertext);
  final output = Uint8List(input.length);
  final cipher = pc.ECBBlockCipher(pc.AESEngine())
    ..init(false, pc.KeyParameter(Uint8List.fromList(key)));
  for (var offset = 0; offset < input.length; offset += 16) {
    cipher.processBlock(input, offset, output, offset);
  }
  final padding = output.last;
  if (padding < 1 || padding > 16 || padding > output.length) {
    throw const LanercException('Lanerc AES-ECB 填充无效');
  }
  for (var i = output.length - padding; i < output.length; i++) {
    if (output[i] != padding) {
      throw const LanercException('Lanerc AES-ECB 填充无效');
    }
  }
  return Uint8List.fromList(output.sublist(0, output.length - padding));
}

Uint8List lanercDecryptEcbBase64(String value, String key) {
  final clean = value.replaceAll(RegExp(r'\s+'), '');
  if (clean.isEmpty) throw const LanercException('Lanerc 密文为空');
  final bytes = base64Decode(base64.normalize(clean));
  return _decryptAesEcb(bytes, utf8.encode(key));
}

String lanercDecryptApiCipher(String value) {
  final restored = lanercRestoreAlphabet(value.replaceAll(RegExp(r'\s+'), ''));
  final plain = lanercDecryptEcbBase64(restored, lanercApiDecryptKey);
  return utf8.decode(plain);
}

/// Decrypts a base64 DoH TXT answer. Returns null for malformed/non-answer
/// chunks instead of failing the entire resolver attempt.
String? lanercDecryptDohText(String raw) {
  try {
    var clean = raw.trim();
    while (clean.length >= 2 &&
        ((clean.startsWith('"') && clean.endsWith('"')) ||
            (clean.startsWith("'") && clean.endsWith("'")))) {
      clean = clean.substring(1, clean.length - 1).trim();
    }
    clean = clean
        .replaceAll(RegExp(r'"\s+"'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
    if (clean.isEmpty) return null;
    final plain = lanercDecryptEcbBase64(clean, lanercDohDecryptKey);
    return utf8.decode(plain).trim();
  } catch (_) {
    return null;
  }
}

String _lanercMessage(Object? response) {
  if (response is Map) {
    for (final key in const ['msg', 'message', 'error']) {
      final value = response[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
  }
  return 'Lanerc 接口返回错误';
}

/// Decodes an outer JSON envelope, decrypting `code == 201` payloads.
///
/// The returned object can still contain `data` wrappers; callers normally
/// follow this with [lanercUnwrapData].
Object? lanercDecodeEnvelope(Object? input) {
  var current = input;
  if (current is String) current = jsonDecode(current);
  if (current is Map) {
    final code = int.tryParse('${current['code']}');
    if (code != null && code >= 400) {
      throw LanercException(_lanercMessage(current));
    }
    if (code == 201 && current['data'] is String) {
      current = jsonDecode(lanercDecryptApiCipher(current['data'] as String));
      if (current is Map) {
        final innerCode = int.tryParse('${current['code']}');
        if (innerCode != null && innerCode >= 400) {
          throw LanercException(_lanercMessage(current));
        }
      }
    }
  }
  return current;
}

Object? lanercUnwrapData(Object? value) {
  var current = value;
  for (var i = 0; i < 4; i++) {
    if (current is Map && current['data'] != null) {
      current = current['data'];
    } else {
      break;
    }
  }
  return current;
}

Object? lanercFindDeepValue(Object? value, Set<String> keys) {
  if (value is Map) {
    for (final key in keys) {
      final candidate = value[key];
      if (candidate != null && candidate.toString().trim().isNotEmpty) {
        return candidate;
      }
    }
    for (final child in value.values) {
      final found = lanercFindDeepValue(child, keys);
      if (found != null) return found;
    }
  } else if (value is List) {
    for (final child in value) {
      final found = lanercFindDeepValue(child, keys);
      if (found != null) return found;
    }
  }
  return null;
}

String? lanercFindDeepText(Object? value, Set<String> keys) {
  final found = lanercFindDeepValue(value, keys);
  if (found == null) return null;
  final text = found.toString().trim();
  return text.isEmpty ? null : text;
}

/// Normalizes an API root to an HTTPS origin-prefixed URL ending in `/`.
String lanercNormalizeHost(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return '';
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(value)) {
    value = 'https://${value.replaceFirst(RegExp(r'^/+'), '')}';
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return '';
  }
  final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
  final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  return 'https://$authority$path';
}

String _lanercNonce() {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final random = Random.secure();
  return List<String>.generate(
    6,
    (_) => alphabet[random.nextInt(alphabet.length)],
  ).join();
}

/// Lowercase MD5 hex used by both request signatures and the login password
/// field (`app/user/login` expects MD5(password), not the raw password).
String lanercMd5Hex(String value) =>
    crypto.md5.convert(utf8.encode(value)).toString().toLowerCase();

/// Adds the short-lived Lanerc request signature.
String lanercSignPath(String path, {int? epochSeconds, String? nonce}) {
  final clean = path.replaceFirst(RegExp(r'^/+'), '');
  final seconds = epochSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final random = nonce ?? _lanercNonce();
  final digest = lanercMd5Hex('/$clean@$seconds@$random@$lanercHealthSecret');
  return '$clean${clean.contains('?') ? '&' : '?'}sign=$seconds-$random-$digest';
}

String lanercHealthPath({int? epochSeconds}) {
  final seconds = epochSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final digest = lanercMd5Hex('/app/health@$seconds@$lanercHealthSecret');
  return 'app/health?sign=$digest';
}

List<int> _lanercHexBytes(String value) {
  if (value.length.isOdd) throw const LanercException('无效的十六进制密钥');
  return [
    for (var i = 0; i < value.length; i += 2)
      int.parse(value.substring(i, i + 2), radix: 16),
  ];
}

(int, int) _lanercVarint(Uint8List bytes, int offset) {
  var value = 0;
  var shift = 0;
  var cursor = offset;
  while (cursor < bytes.length && shift <= 56) {
    final byte = bytes[cursor++];
    value |= (byte & 0x7f) << shift;
    if ((byte & 0x80) == 0) return (value, cursor);
    shift += 7;
  }
  throw const LanercException('Lanerc protobuf varint 无效');
}

List<LanercProtoField> lanercParseProto(Uint8List bytes) {
  final fields = <LanercProtoField>[];
  var offset = 0;
  while (offset < bytes.length) {
    final (tag, afterTag) = _lanercVarint(bytes, offset);
    final number = tag >> 3;
    final wire = tag & 7;
    if (number <= 0) throw const LanercException('Lanerc protobuf 字段号无效');
    offset = afterTag;
    switch (wire) {
      case 0:
        final (value, next) = _lanercVarint(bytes, offset);
        fields.add(LanercProtoField(number, wire, value));
        offset = next;
        break;
      case 1:
        if (offset + 8 > bytes.length) {
          throw const LanercException('Lanerc protobuf 字段被截断');
        }
        fields.add(
          LanercProtoField(
            number,
            wire,
            Uint8List.fromList(bytes.sublist(offset, offset + 8)),
          ),
        );
        offset += 8;
        break;
      case 2:
        final (length, next) = _lanercVarint(bytes, offset);
        if (length < 0 || next + length > bytes.length) {
          throw const LanercException('Lanerc protobuf 字段被截断');
        }
        fields.add(
          LanercProtoField(
            number,
            wire,
            Uint8List.fromList(bytes.sublist(next, next + length)),
          ),
        );
        offset = next + length;
        break;
      case 5:
        if (offset + 4 > bytes.length) {
          throw const LanercException('Lanerc protobuf 字段被截断');
        }
        fields.add(
          LanercProtoField(
            number,
            wire,
            Uint8List.fromList(bytes.sublist(offset, offset + 4)),
          ),
        );
        offset += 4;
        break;
      default:
        throw LanercException('不支持的 Lanerc protobuf wire type: $wire');
    }
  }
  return fields;
}

/// Decrypts `/app/v2/play` protobuf bytes into the final media URL.
///
/// Outer field 4 = 12-byte nonce + AES-256-GCM ciphertext/tag.
/// Inner field 1 = UTF-8 URL.
String lanercDecodePlayUrl(Uint8List responseBytes) {
  final outer = lanercParseProto(responseBytes);
  LanercProtoField? wrapped;
  for (final field in outer) {
    if (field.number == 4 && field.wireType == 2) {
      wrapped = field;
      break;
    }
  }
  if (wrapped == null) {
    final message = outer
        .where((field) => field.number == 2 && field.wireType == 2)
        .map(
          (field) =>
              utf8.decode(field.value as Uint8List, allowMalformed: true),
        )
        .join(' ')
        .trim();
    throw LanercException(
      message.isEmpty ? 'Lanerc 播放接口未返回加密地址' : 'Lanerc 播放失败：$message',
    );
  }
  final payload = wrapped.value as Uint8List;
  if (payload.length < 28) {
    throw const LanercException('Lanerc 播放密文长度无效');
  }
  final nonce = Uint8List.fromList(payload.sublist(0, 12));
  final sealed = Uint8List.fromList(payload.sublist(12));
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(
      false,
      pc.AEADParameters(
        pc.KeyParameter(
          Uint8List.fromList(_lanercHexBytes(lanercPlayDecryptKeyHex)),
        ),
        128,
        nonce,
        Uint8List(0),
      ),
    );
  final plain = cipher.process(sealed);
  final inner = lanercParseProto(Uint8List.fromList(plain));
  for (final field in inner) {
    if (field.number == 1 && field.wireType == 2) {
      return utf8.decode(field.value as Uint8List).trim();
    }
  }
  throw const LanercException('Lanerc 播放响应中缺少媒体地址');
}

Uint8List lanercDecodeImageBytes(String raw) {
  var value = raw.trim();
  final comma = value.indexOf(',');
  if (value.startsWith('data:image/') && comma != -1) {
    value = value.substring(comma + 1);
  }
  final clean = value.replaceAll(RegExp(r'\s+'), '');
  if (clean.isEmpty || !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(clean)) {
    throw const LanercException('Lanerc 验证码图片无法解析');
  }
  try {
    return base64Decode(base64.normalize(clean));
  } catch (_) {
    throw const LanercException('Lanerc 验证码图片无法解析');
  }
}

bool lanercIsAdUrl(String url) {
  final lower = url.toLowerCase();
  return lanercAdMarkers.any(lower.contains);
}

bool lanercIsHttpUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

bool _lanercIsSearchPunctuation(int codePoint) {
  if (codePoint <= 0x20) return true;
  if ((codePoint >= 0x21 && codePoint <= 0x2f) ||
      (codePoint >= 0x3a && codePoint <= 0x40) ||
      (codePoint >= 0x5b && codePoint <= 0x60) ||
      (codePoint >= 0x7b && codePoint <= 0x7e)) {
    return true;
  }
  return const <int>{
    0x00b7, // middle dot
    0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, // dashes
    0x2018, 0x2019, 0x201c, 0x201d, // curly quotes
    0x2026, // ellipsis
    0x3000, // ideographic space
    0x3001, 0x3002, 0x3008, 0x3009, 0x300a, 0x300b,
    0x300c, 0x300d, 0x300e, 0x300f, 0x3010, 0x3011,
    0x3014, 0x3015, 0x30fb, 0xff01, 0xff08, 0xff09,
    0xff0c, 0xff0e, 0xff1a, 0xff1b, 0xff1f, 0xff5e,
  }.contains(codePoint);
}

/// Canonical title key for exact-match filtering.
///
/// Converts full-width ASCII to half-width, lowercases Latin text and drops
/// whitespace/common punctuation. This makes `学生会也有洞` match the upstream
/// title `学生会也有洞！` without letting merely similar titles through.
String lanercSearchKey(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    var codePoint = rune;
    if (codePoint >= 0xff01 && codePoint <= 0xff5e) {
      codePoint -= 0xfee0;
    }
    if (_lanercIsSearchPunctuation(codePoint)) continue;
    buffer.writeCharCode(codePoint);
  }
  return buffer.toString().toLowerCase();
}

int? lanercIntValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}'.trim());
}

bool lanercBoolValue(Object? value, {bool fallback = true}) {
  if (value == null) return fallback;
  if (value is bool) return value;
  final text = value.toString().trim().toLowerCase();
  if (text == '0' || text == 'false' || text == 'no') return false;
  if (text == '1' || text == 'true' || text == 'yes') return true;
  return fallback;
}
