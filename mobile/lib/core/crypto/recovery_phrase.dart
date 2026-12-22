import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:hashlib/hashlib.dart';
import 'package:hashlib/random.dart' as rnd;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'aead.dart';

/// Frase de recuperación: 24 palabras BIP39 en español (256 bits de entropía). Equivale a
/// `recovery-phrase.ts` (@scure/bip39 + lista española).
class RecoveryPhrase {
  RecoveryPhrase(this.words)
      : _byFolded = {for (final w in words) fold(w): w},
        _index = {for (var i = 0; i < words.length; i++) words[i]: i};

  final List<String> words;
  final Map<String, String> _byFolded;
  final Map<String, int> _index;

  static RecoveryPhrase? _cached;

  static Future<RecoveryPhrase> load() async {
    if (_cached != null) return _cached!;
    final text = await rootBundle.loadString('assets/bip39_es.txt');
    return _cached = RecoveryPhrase(text.split('\n').where((l) => l.isNotEmpty).map(unorm.nfc).toList());
  }

  /// Sin tildes ni mayúsculas: se puede escribir "abaco" en vez de "ábaco".
  static String fold(String w) => unorm.nfd(w).replaceAll(RegExp(r'[\u0300-\u036f]'), '').toLowerCase();

  /// 24 palabras al azar.
  List<String> generate() => fromEntropy(Uint8List.fromList(rnd.randomBytes(32)));

  List<String> fromEntropy(Uint8List entropy) {
    if (entropy.length != 32) throw const CryptoException('La entropía debe ser de 256 bits');
    final check = sha256.convert(entropy).bytes[0];
    final bits = StringBuffer();
    for (final b in [...entropy, check]) {
      bits.write(b.toRadixString(2).padLeft(8, '0'));
    }
    final s = bits.toString();
    return [for (var i = 0; i < 24; i++) words[int.parse(s.substring(i * 11, i * 11 + 11), radix: 2)]];
  }

  /// Entropía de una frase válida (palabras oficiales y suma de control correcta), o null.
  Uint8List? toEntropy(List<String> phrase) {
    if (phrase.length != 24) return null;
    final bits = StringBuffer();
    for (final w in phrase) {
      final i = _index[w];
      if (i == null) return null;
      bits.write(i.toRadixString(2).padLeft(11, '0'));
    }
    final s = bits.toString();
    final entropy = Uint8List.fromList([for (var i = 0; i < 32; i++) int.parse(s.substring(i * 8, i * 8 + 8), radix: 2)]);
    final check = int.parse(s.substring(256, 264), radix: 2);
    return sha256.convert(entropy).bytes[0] == check ? entropy : null;
  }

  /// Normaliza lo que escribió la persona a las palabras oficiales, o null si alguna no existe o la suma no cuadra.
  List<String>? normalize(String input) {
    final parts = input.trim().split(RegExp(r'\s+'));
    final out = <String>[];
    for (final p in parts) {
      final w = _byFolded[fold(p)];
      if (w == null) return null;
      out.add(w);
    }
    return toEntropy(out) == null ? null : out;
  }

  bool same(String a, String b) => fold(a.trim()) == fold(b.trim());

  /// Clave de 32 bytes derivada de la frase: BLAKE2b con clave (la sal del usuario) sobre la entropía.
  Uint8List recoveryKey(List<String> phrase, Uint8List salt) {
    final entropy = toEntropy(phrase) ?? (throw const CryptoException('Frase de recuperación inválida'));
    return Uint8List.fromList(Blake2bMAC(32).by(salt).convert(entropy).bytes);
  }
}
