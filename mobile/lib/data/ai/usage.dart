/// Consumo de tokens por pregunta: cuánto se envió, cuánto respondió el modelo y en qué pasos.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Una llamada al modelo. Una pregunta puede necesitar varias (una por cada tanda de consultas).
class AiRound {
  const AiRound({this.input = 0, this.output = 0, this.cached = 0, this.tools = const []});

  /// Todo lo enviado, incluido lo que salió de la caché.
  final int input;
  final int output;

  /// Parte de [input] leída de la caché (el proveedor la cobra más barata).
  final int cached;

  /// Herramientas que el modelo pidió en esta vuelta.
  final List<String> tools;

  Map<String, dynamic> toJson() => {'input': input, 'output': output, 'cached': cached, 'tools': tools};

  factory AiRound.fromJson(Map<String, dynamic> j) => AiRound(
        input: _int(j['input']),
        output: _int(j['output']),
        cached: _int(j['cached']),
        tools: [for (final t in (j['tools'] as List? ?? const [])) '$t'],
      );

  /// `usage` de la API de Mensajes: la entrada viene partida en nueva, escrita y leída de caché.
  factory AiRound.claude(Object? usage, List<String> tools) {
    final u = usage is Map ? usage : const {};
    final read = _int(u['cache_read_input_tokens']);
    return AiRound(input: _int(u['input_tokens']) + _int(u['cache_creation_input_tokens']) + read, output: _int(u['output_tokens']), cached: read, tools: tools);
  }

  /// `usage` de OpenRouter: `prompt_tokens` ya incluye lo cacheado.
  factory AiRound.openRouter(Object? usage, List<String> tools) {
    final u = usage is Map ? usage : const {};
    final details = u['prompt_tokens_details'];
    return AiRound(input: _int(u['prompt_tokens']), output: _int(u['completion_tokens']), cached: details is Map ? _int(details['cached_tokens']) : 0, tools: tools);
  }

  static int _int(Object? v) => v is num ? v.toInt() : 0;
}

/// Lo que costó una pregunta.
class AiUsageEntry {
  const AiUsageEntry({required this.at, required this.question, required this.model, required this.rounds, this.failed = false, this.photo = false});

  final String at; // ISO 8601, hora local
  final String question;
  final String model;
  final List<AiRound> rounds;
  final bool failed;
  final bool photo;

  int get input => rounds.fold(0, (s, r) => s + r.input);
  int get output => rounds.fold(0, (s, r) => s + r.output);
  int get cached => rounds.fold(0, (s, r) => s + r.cached);

  Map<String, dynamic> toJson() => {'at': at, 'question': question, 'model': model, 'rounds': [for (final r in rounds) r.toJson()], 'failed': failed, 'photo': photo};

  factory AiUsageEntry.fromJson(Map<String, dynamic> j) => AiUsageEntry(
        at: '${j['at'] ?? ''}',
        question: '${j['question'] ?? ''}',
        model: '${j['model'] ?? ''}',
        rounds: [for (final r in (j['rounds'] as List? ?? const [])) AiRound.fromJson((r as Map).cast<String, dynamic>())],
        failed: j['failed'] == true,
        photo: j['photo'] == true,
      );
}

/// Cuántas preguntas se conservan en el historial.
const maxUsageEntries = 100;

/// Historial de consumo en el llavero del sistema, por cuenta: no sale del teléfono.
class AiUsageStore {
  AiUsageStore([FlutterSecureStorage? s]) : _s = s ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  String _key(String userId) => 'commit.ai.usage.$userId';

  /// Las más recientes primero.
  Future<List<AiUsageEntry>> read(String userId) async {
    try {
      final raw = await _s.read(key: _key(userId));
      return raw == null ? const [] : [for (final e in jsonDecode(raw) as List) AiUsageEntry.fromJson((e as Map).cast<String, dynamic>())];
    } catch (_) {
      return const [];
    }
  }

  Future<List<AiUsageEntry>> add(String userId, AiUsageEntry entry) async {
    final all = [entry, ...await read(userId)].take(maxUsageEntries).toList();
    await _s.write(key: _key(userId), value: jsonEncode([for (final e in all) e.toJson()]));
    return all;
  }

  Future<void> forget(String userId) => _s.delete(key: _key(userId));
}
