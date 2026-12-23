import 'dart:convert';
import 'dart:typed_data';

import 'package:kazumi/services/plugin/lanerc_protocol.dart';
import 'package:pointycastle/export.dart' as pc;

const _standardBase64 =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
const _cipherAlphabetCandidates =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/-_=';

final Map<String, String> _cipherPreimage = () {
  final result = <String, String>{};
  for (final target in _standardBase64.split('')) {
    for (final candidate in _cipherAlphabetCandidates.split('')) {
      if (lanercRestoreAlphabet(candidate) == target) {
        result[target] = candidate;
        break;
      }
    }
    if (!result.containsKey(target)) {
      throw StateError('missing cipher preimage for $target');
    }
  }
  return result;
}();

Uint8List _aesEcbEncrypt(List<int> plain, List<int> key) {
  final padding = 16 - plain.length % 16;
  final input = Uint8List.fromList(<int>[
    ...plain,
    ...List<int>.filled(padding, padding),
  ]);
  final output = Uint8List(input.length);
  final cipher = pc.ECBBlockCipher(pc.AESEngine())
    ..init(true, pc.KeyParameter(Uint8List.fromList(key)));
  for (var offset = 0; offset < input.length; offset += 16) {
    cipher.processBlock(input, offset, output, offset);
  }
  return output;
}

String encryptLanercCipher(String plain, {String key = lanercApiDecryptKey}) {
  final standard = base64Encode(
    _aesEcbEncrypt(utf8.encode(plain), utf8.encode(key)),
  );
  return standard
      .split('')
      .map((character) => _cipherPreimage[character]!)
      .join();
}

Map<String, Object> encryptedEnvelope(Object payload) => <String, Object>{
  'code': 201,
  'data': encryptLanercCipher(jsonEncode(payload)),
  'msg': 'Success',
};

String encodeDohTxt(String host) => base64Encode(
  _aesEcbEncrypt(utf8.encode(host), utf8.encode(lanercDohDecryptKey)),
);

void _writeVarint(List<int> out, int value) {
  while (value >= 128) {
    out.add((value & 127) | 128);
    value >>= 7;
  }
  out.add(value);
}

Uint8List _protoBytesField(int number, List<int> value) {
  final out = <int>[];
  _writeVarint(out, (number << 3) | 2);
  _writeVarint(out, value.length);
  out.addAll(value);
  return Uint8List.fromList(out);
}

Uint8List makeLanercPlayResponse(String url, {List<int>? nonce}) {
  final inner = _protoBytesField(1, utf8.encode(url));
  final iv = Uint8List.fromList(
    nonce ?? List<int>.generate(12, (index) => index),
  );
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(
      true,
      pc.AEADParameters(
        pc.KeyParameter(
          Uint8List.fromList([
            for (var i = 0; i < lanercPlayDecryptKeyHex.length; i += 2)
              int.parse(lanercPlayDecryptKeyHex.substring(i, i + 2), radix: 16),
          ]),
        ),
        128,
        iv,
        Uint8List(0),
      ),
    );
  final sealed = cipher.process(inner);
  return _protoBytesField(4, <int>[...iv, ...sealed]);
}
