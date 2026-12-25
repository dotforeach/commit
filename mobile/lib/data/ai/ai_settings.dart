import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Con quién habla el asistente. La persona pone su propia clave: Commit no intermedia ni cobra.
enum AiProvider {
  claude('Claude (Anthropic)', 'sk-ant-…', 'claude-opus-5-6'),
  openRouter('OpenRouter', 'sk-or-…', '');

  const AiProvider(this.label, this.keyHint, this.defaultModel);
  final String label;
  final String keyHint;
  final String defaultModel;
}

/// Subir este número obliga a aceptar el aviso de nuevo (cuando cambie lo que se envía).
const aiConsentVersion = 3;

class AiSettings {
  const AiSettings({this.provider = AiProvider.claude, this.keys = const {}, this.models = const {}, this.zeroRetention = true, this.business = false, this.consentVersion = 0, this.consentAt = ''});

  final AiProvider provider;
  final Map<AiProvider, String> keys;
  final Map<AiProvider, String> models;

  /// Solo OpenRouter: exigir proveedores con retención cero y sin recolección de datos.
  final bool zeroRetention;

  /// Deja que la IA consulte y prepare documentos de Negocio (datos de clientes incluidos).
  final bool business;
  final int consentVersion;
  final String consentAt;

  bool get accepted => consentVersion >= aiConsentVersion;
  String keyOf(AiProvider p) => keys[p] ?? '';
  String modelOf(AiProvider p) => models[p] ?? p.defaultModel;
  bool get ready => accepted && keyOf(provider).isNotEmpty && modelOf(provider).isNotEmpty;

  AiSettings copyWith({AiProvider? provider, Map<AiProvider, String>? keys, Map<AiProvider, String>? models, bool? zeroRetention, bool? business, int? consentVersion, String? consentAt}) => AiSettings(
        provider: provider ?? this.provider,
        keys: keys ?? this.keys,
        models: models ?? this.models,
        zeroRetention: zeroRetention ?? this.zeroRetention,
        business: business ?? this.business,
        consentVersion: consentVersion ?? this.consentVersion,
        consentAt: consentAt ?? this.consentAt,
      );

  Map<String, dynamic> toJson() => {
        'provider': provider.name,
        'keys': {for (final e in keys.entries) e.key.name: e.value},
        'models': {for (final e in models.entries) e.key.name: e.value},
        'zeroRetention': zeroRetention,
        'business': business,
        'consentVersion': consentVersion,
        'consentAt': consentAt,
      };

  factory AiSettings.fromJson(Map<String, dynamic> j) {
    Map<AiProvider, String> byProvider(Object? m) => {
          for (final p in AiProvider.values)
            if (m is Map && m[p.name] is String) p: m[p.name] as String,
        };
    return AiSettings(
      provider: AiProvider.values.where((p) => p.name == j['provider']).firstOrNull ?? AiProvider.claude,
      keys: byProvider(j['keys']),
      models: byProvider(j['models']),
      zeroRetention: j['zeroRetention'] != false,
      business: j['business'] == true,
      consentVersion: (j['consentVersion'] as num?)?.toInt() ?? 0,
      consentAt: '${j['consentAt'] ?? ''}',
    );
  }
}

/// Claves y modelos en el llavero del sistema, por cuenta: nunca llegan al servidor de Commit.
class AiStore {
  AiStore([FlutterSecureStorage? s]) : _s = s ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  String _key(String userId) => 'commit.ai.$userId';

  Future<AiSettings> read(String userId) async {
    try {
      final raw = await _s.read(key: _key(userId));
      return raw == null ? const AiSettings() : AiSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AiSettings();
    }
  }

  Future<void> write(String userId, AiSettings s) => _s.write(key: _key(userId), value: jsonEncode(s.toJson()));
  Future<void> forget(String userId) => _s.delete(key: _key(userId));
}
