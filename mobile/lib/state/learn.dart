import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learn.dart';
import 'session.dart';
import 'settings.dart';

const _contentKey = 'commit.learn.content.v1';

/// Contenido de Aprende: se pide al servidor (así se actualiza sin publicar otra versión de la app),
/// se guarda en el teléfono y, sin conexión, se usa lo último guardado o la copia que viene en la app.
final learnContentProvider = FutureProvider<LearnContent>((ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  try {
    final remote = await ref.read(apiClientProvider).get('/api/learn/content');
    final raw = jsonEncode(remote);
    final content = LearnContent.parse(raw);
    if (content.articles.isNotEmpty) {
      unawaited(prefs.setString(_contentKey, raw));
      return content;
    }
  } catch (_) {
    // sin conexión o servidor sin este endpoint: se usa la copia local
  }
  final cached = prefs.getString(_contentKey);
  if (cached != null) {
    try {
      return LearnContent.parse(cached);
    } catch (_) {}
  }
  return LearnContent.parse(await rootBundle.loadString('assets/learn/learn.json'));
});

const _storageKey = 'commit.learning.v1';

/// Progreso de Aprende. Se guarda en el teléfono y, con la sesión iniciada, se sincroniza con la cuenta
/// en claro (los artículos son públicos): sigue a la persona en todos sus dispositivos.
class LearningNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final local = parseProgress(ref.watch(sharedPrefsProvider).getString(_storageKey));
    ref.listen(sessionProvider.select((s) => s.status), (prev, next) {
      if (next == SessionStatus.unlocked || next == SessionStatus.locked) unawaited(sync());
      if (prev != null && prev != SessionStatus.booting && next == SessionStatus.signedOut) _forget();
    });
    return local;
  }

  bool isDone(String slug) => state.contains(slug);

  Future<void> complete(String slug) async {
    if (state.contains(slug)) return;
    _store({...state, slug});
    await sync();
  }

  /// Envía lo local y recibe la unión con lo guardado en la cuenta (el progreso solo crece).
  Future<void> sync() async {
    final st = ref.read(sessionProvider).status;
    if (st != SessionStatus.unlocked && st != SessionStatus.locked) return;
    try {
      final remote = await ref.read(apiClientProvider).put('/api/me/learning/completed', {'completed': state.toList()..sort()}) as Map<String, dynamic>;
      _store({...state, ...(remote['completed'] as List).whereType<String>()});
    } catch (_) {
      // sin conexión: queda en el teléfono y se sube en la próxima sincronización
    }
  }

  void _store(Set<String> v) {
    state = v;
    unawaited(ref.read(sharedPrefsProvider).setString(_storageKey, serializeProgress(v)));
  }

  void _forget() {
    state = {};
    unawaited(ref.read(sharedPrefsProvider).remove(_storageKey));
  }
}

final learningProvider = NotifierProvider<LearningNotifier, Set<String>>(LearningNotifier.new);
