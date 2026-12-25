/// Historial del asistente: se cifra en el teléfono y se sincroniza con la web. El servidor
/// guarda los bytes y solo se los da a su dueño. Mismo formato que
/// frontend/src/app/features/assistant/history.
library;

import '../household_repository.dart';

/// Propuesta tal como quedó en la conversación (solo para mostrarla; no se puede guardar desde ahí).
class SavedDraft {
  const SavedDraft({required this.kind, required this.amount, required this.currency, required this.description, this.status = 'pending'});
  final String kind, amount, currency, description;

  /// pending | saved | discarded
  final String status;

  factory SavedDraft.fromJson(Map<String, dynamic> j) => SavedDraft(kind: '${j['kind']}', amount: '${j['amount']}', currency: '${j['currency']}', description: '${j['description'] ?? ''}', status: '${j['status'] ?? 'pending'}');
  Map<String, dynamic> toJson() => {'kind': kind, 'amount': amount, 'currency': currency, 'description': description, 'status': status};
}

class SavedMessage {
  const SavedMessage({required this.id, required this.mine, required this.text, this.error = false, this.photo = false, this.drafts = const [], this.tokens});
  final String id, text;
  final bool mine, error;

  /// Se envió con una foto (la foto no se guarda en el historial).
  final bool photo;
  final List<SavedDraft> drafts;
  final ({int input, int output})? tokens;

  factory SavedMessage.fromJson(String id, Map<String, dynamic> j) {
    final u = j['usage'];
    return SavedMessage(
      id: id,
      mine: j['role'] == 'user',
      text: '${j['text'] ?? ''}',
      error: j['error'] == true,
      photo: j['photo'] == true,
      drafts: [for (final d in (j['drafts'] as List? ?? const [])) SavedDraft.fromJson((d as Map).cast<String, dynamic>())],
      tokens: u is Map ? (input: (u['input'] as num?)?.toInt() ?? 0, output: (u['output'] as num?)?.toInt() ?? 0) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'role': mine ? 'user' : 'assistant',
        'text': text,
        if (error) 'error': true,
        if (photo) 'photo': true,
        if (drafts.isNotEmpty) 'drafts': [for (final d in drafts) d.toJson()],
        if (tokens case final t?) 'usage': {'input': t.input, 'output': t.output},
      };
}

class ConversationInfo {
  const ConversationInfo({required this.id, required this.title, required this.updatedAt});
  final String id, title;
  final DateTime updatedAt;
}

String conversationTitle(String question) => question.length > 80 ? '${question.substring(0, 80)}…' : question;

/// Un registro que no se puede descifrar se omite, para no perder el resto del historial.
List<T> _readable<T>(Object? rows, T Function(Map<String, dynamic>) read) {
  final out = <T>[];
  for (final j in (rows as List).cast<Map<String, dynamic>>()) {
    try {
      out.add(read(j));
    } catch (_) {}
  }
  return out;
}

extension AiHistoryRepo on HouseholdRepository {
  String get _c => '/api/households/$id/ai/conversations';

  Future<List<ConversationInfo>> aiConversations() async {
    final res = await api.get(_c) as Map<String, dynamic>;
    return _readable(res['items'], (j) => ConversationInfo(
          id: j['id'] as String,
          title: '${open('ai_conversations', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt())['title'] ?? ''}',
          updatedAt: DateTime.parse(j['updatedAt'] as String).toLocal(),
        ));
  }

  Future<List<SavedMessage>> aiMessages(String conversationId) async {
    final res = await api.get('$_c/$conversationId') as Map<String, dynamic>;
    return _readable(res['messages'], (j) => SavedMessage.fromJson(j['id'] as String, open('ai_messages', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt())));
  }

  Future<void> createAiConversation(String conversationId, String title) async {
    final s = seal('ai_conversations', conversationId, {'title': title});
    await api.post(_c, {'id': conversationId, 'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  Future<void> appendAiMessages(String conversationId, List<SavedMessage> messages) async {
    await api.post('$_c/$conversationId/messages', {
      'items': [
        for (final m in messages)
          () {
            final s = seal('ai_messages', m.id, m.toJson());
            return {'id': m.id, 'payload': s.payload, 'keyVersion': s.keyVersion};
          }(),
      ],
    });
  }

  Future<void> updateAiMessage(String conversationId, SavedMessage m) async {
    final s = seal('ai_messages', m.id, m.toJson());
    await api.put('$_c/$conversationId/messages/${m.id}', {'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  Future<void> deleteAiConversation(String conversationId) => api.delete('$_c/$conversationId');

  Future<void> clearAiConversations() => api.delete(_c);
}
