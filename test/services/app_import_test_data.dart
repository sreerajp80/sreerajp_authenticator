import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// RFC 4226's test secret ("12345678901234567890") in Base32.
/// No real account uses this data.
const String rfcSecretBase32 = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

final Random _random = Random(42);

Uint8List randomBytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (_) => _random.nextInt(256)));

String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// AES-256-GCM, 128-bit tag at the end, no extra data.
Uint8List gcmEncrypt(Uint8List key, Uint8List nonce, Uint8List plain) {
  final cipher = GCMBlockCipher(AESEngine())
    ..init(true, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
  return cipher.process(plain);
}

Uint8List bytesOf(Object json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

// ─── Aegis ─────────────────────────────────────────────────────────────────

Map<String, dynamic> aegisEntry({
  String type = 'totp',
  String? name = 'user@example.com',
  String? issuer = 'Example',
  String? note,
  Object? secret = rfcSecretBase32,
  String algo = 'SHA1',
  int digits = 6,
  int period = 30,
  int? counter,
}) => {
  'type': type,
  'uuid': '00000000-0000-0000-0000-000000000000',
  'name': name,
  'issuer': issuer,
  'note': ?note,
  'favorite': false,
  'icon': null,
  'info': {
    'secret': secret,
    'algo': algo,
    'digits': digits,
    'period': period,
    'counter': ?counter,
  },
  'groups': <String>[],
};

Map<String, dynamic> aegisPlain(List<Object?> entries) => {
  'version': 1,
  'header': {'slots': null, 'params': null},
  'db': {'version': 3, 'entries': entries, 'groups': <Object>[]},
};

/// An encrypted Aegis vault, made the same way Aegis makes one.
Map<String, dynamic> aegisEncrypted(
  List<Object?> entries,
  String password, {
  int n = 1024,
  int r = 8,
  int p = 1,
  int slotType = 1,
  int slotCount = 1,
}) {
  final masterKey = randomBytes(32);
  final slots = <Map<String, dynamic>>[];
  for (var i = 0; i < slotCount; i++) {
    final salt = randomBytes(32);
    final derived = (Scrypt()..init(ScryptParameters(n, r, p, 32, salt)))
        .process(Uint8List.fromList(utf8.encode(password)));
    final nonce = randomBytes(12);
    final sealed = gcmEncrypt(derived, nonce, masterKey);
    slots.add({
      'type': slotType,
      'uuid': '11111111-1111-1111-1111-11111111111$i',
      'key': hex(Uint8List.sublistView(sealed, 0, 32)),
      'key_params': {
        'nonce': hex(nonce),
        'tag': hex(Uint8List.sublistView(sealed, 32)),
      },
      'n': n,
      'r': r,
      'p': p,
      'salt': hex(salt),
      'repaired': true,
      'is_backup': false,
    });
  }
  final dbNonce = randomBytes(12);
  final sealedDb = gcmEncrypt(
    masterKey,
    dbNonce,
    bytesOf({'version': 3, 'entries': entries, 'groups': <Object>[]}),
  );
  final cut = sealedDb.length - 16;
  return {
    'version': 1,
    'header': {
      'slots': slots,
      'params': {
        'nonce': hex(dbNonce),
        'tag': hex(Uint8List.sublistView(sealedDb, cut)),
      },
    },
    'db': base64Encode(Uint8List.sublistView(sealedDb, 0, cut)),
  };
}

// ─── 2FAS ──────────────────────────────────────────────────────────────────

Map<String, dynamic> twoFasService({
  String? name = 'GitHub',
  Object? secret = rfcSecretBase32,
  String? account = 'user@example.com',
  String? issuer,
  int digits = 6,
  int period = 30,
  String algorithm = 'SHA1',
  String tokenType = 'TOTP',
  int? counter,
}) => {
  'name': name,
  'secret': secret,
  'updatedAt': 0,
  'otp': {
    'label': account,
    'account': account,
    'issuer': ?issuer,
    'digits': digits,
    'period': period,
    'algorithm': algorithm,
    'counter': ?counter,
    'tokenType': tokenType,
    'source': 'Manual',
  },
  'order': {'position': 0},
};

Map<String, dynamic> twoFasPlain(List<Object?> services) => {
  'services': services,
  'groups': <Object>[],
  'updatedAt': 0,
  'schemaVersion': 4,
  'appVersionCode': 1,
  'appVersionName': '1.0',
  'appOrigin': 'android',
};

/// An encrypted 2FAS file, made the same way 2FAS makes one.
Map<String, dynamic> twoFasEncrypted(List<Object?> services, String password) {
  final salt = randomBytes(256);
  final key =
      (PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
            ..init(Pbkdf2Parameters(salt, 10000, 32)))
          .process(Uint8List.fromList(utf8.encode(password)));
  final iv = randomBytes(12);
  final sealed = gcmEncrypt(key, iv, bytesOf(services));
  return {
    ...twoFasPlain(const []),
    'servicesEncrypted':
        '${base64Encode(sealed)}:${base64Encode(salt)}:${base64Encode(iv)}',
    'reference': 'not-checked-by-the-importer',
  };
}
