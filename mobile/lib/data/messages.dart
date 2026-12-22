/// Mensajes del hogar (puerto de `messages.service.ts`). Todo se cifra y descifra en el teléfono:
/// - chat del hogar: con la clave del hogar;
/// - privados: con la clave de la conversación (X-Wing para las dos personas) o, si alguna todavía
///   no migró, con crypto_box entre las dos claves X25519.
library;

import 'dart:convert';

import '../core/api/api_client.dart';
import '../core/crypto/aead.dart';
import '../core/crypto/b64.dart';
import 'household_repository.dart';

const maxMessageText = 4000;

String cleanText(String raw) {
  final t = raw.replaceAll('\r\n', '\n').trim();
  return t.length > maxMessageText ? t.substring(0, maxMessageText) : t;
}

/// En los privados, el texto cifrado lleva quién, a quién y el ID: así no se puede reusar en otra conversación.
Map<String, dynamic> envelope(String id, String from, String to, String text) => {'v': 1, 'id': id, 'from': from, 'to': to, 'text': text};

/// Comprueba que el sobre corresponda al mensaje que lo trae (si no, se descarta).
String? checkEnvelope(Object? e, {required String id, required String senderId, required String? recipientId}) {
  if (e is! Map || e['v'] != 1 || e['id'] != id || e['from'] != senderId || e['to'] != recipientId || e['text'] is! String) return null;
  return e['text'] as String;
}

String directAad(String id, String householdId) => 'messages:direct:$id:$householdId';

class ChatMessage {
  const ChatMessage({required this.id, required this.conversation, required this.senderId, required this.mine, required this.text, required this.createdAt});
  final String id;
  final String conversation; // 'household' o el id de la otra persona
  final String senderId;
  final bool mine;
  final String? text; // null: no se pudo abrir
  final String createdAt;
}

class Unread {
  const Unread(this.household, this.direct, this.total);
  final int household;
  final Map<String, int> direct;
  final int total;
  static const empty = Unread(0, {}, 0);
}

class Messenger {
  Messenger(this.repo, this.myId);
  final HouseholdRepository repo;
  final String myId;
  List<Member> _members = const [];
  final _directKeys = <String, Future<List<int>?>>{};

  String _url(String p) => '/api/households/${repo.id}/messages$p';

  Future<List<Member>> members() async => _members = await repo.members();

  Future<Member> _member(String userId) async {
    var m = _members.where((x) => x.userId == userId).firstOrNull;
    m ??= (await members()).where((x) => x.userId == userId).firstOrNull;
    if (m == null || m.publicKey == null || m.status != 'ACTIVE') throw const CryptoException('Esa persona no es miembro activo');
    return m;
  }

  Future<Unread> unread() async {
    final j = await repo.api.get(_url('/conversations')) as Map<String, dynamic>;
    final direct = {for (final e in (j['direct'] as Map).entries) e.key as String: (e.value as num).toInt()};
    return Unread((j['household'] as num).toInt(), direct, (j['total'] as num).toInt());
  }

  Future<List<ChatMessage>> history(String conversation, {String? before}) async {
    final res = await repo.api.get(_url('/conversations/$conversation'), query: {'limit': 50, 'before': ?before}) as Map<String, dynamic>;
    final out = <ChatMessage>[];
    for (final m in (res['items'] as List).cast<Map<String, dynamic>>()) {
      out.add(await _decrypt(m));
    }
    return out;
  }

  Future<void> markRead(String conversation) => repo.api.put(_url('/conversations/$conversation/read'), <String, dynamic>{});

  String _conversationOf(Map<String, dynamic> m) => m['kind'] == 'HOUSEHOLD' ? 'household' : (m['senderId'] == myId ? m['recipientId'] as String : m['senderId'] as String);

  Future<ChatMessage> _decrypt(Map<String, dynamic> m) async {
    final conversation = _conversationOf(m);
    ChatMessage make(String? text) => ChatMessage(id: m['id'] as String, conversation: conversation, senderId: m['senderId'] as String, mine: m['senderId'] == myId, text: text, createdAt: '${m['createdAt']}');
    try {
      if (m['kind'] == 'HOUSEHOLD') {
        final body = repo.open('messages', m['id'] as String, m['payload'] as String, (m['keyVersion'] as num).toInt());
        return make(body['text'] is String ? body['text'] as String : null);
      }
      final List<int> plain;
      if (m['keyVersion'] == 1) {
        final key = await _conversationKey(conversation, false);
        if (key == null) throw const CryptoException('Sin clave de conversación');
        plain = aeadDecrypt(fromBase64(m['payload'] as String), key, directAad(m['id'] as String, repo.id));
      } else {
        plain = repo.vault.boxOpenFrom(fromBase64((await _member(conversation)).publicKey!), fromBase64(m['payload'] as String));
      }
      return make(checkEnvelope(jsonDecode(utf8.decode(plain)), id: m['id'] as String, senderId: m['senderId'] as String, recipientId: m['recipientId'] as String?));
    } catch (_) {
      return make(null);
    }
  }

  Future<ChatMessage> send(String conversation, String raw) async {
    final text = cleanText(raw);
    if (text.isEmpty) throw const CryptoException('El mensaje está vacío');
    final id = repo.newId();
    final Map<String, dynamic> body;
    if (conversation == 'household') {
      final s = repo.seal('messages', id, {'text': text});
      body = {'id': id, 'kind': 'HOUSEHOLD', 'payload': s.payload, 'keyVersion': s.keyVersion};
    } else {
      final sealed = jsonEncode(envelope(id, myId, conversation, text));
      final key = await _conversationKey(conversation, true);
      if (key != null) {
        body = {'id': id, 'kind': 'DIRECT', 'recipientId': conversation, 'payload': toBase64(aeadEncrypt(utf8.encode(sealed), key, directAad(id, repo.id))), 'keyVersion': 1};
      } else {
        final peer = fromBase64((await _member(conversation)).publicKey!);
        body = {'id': id, 'kind': 'DIRECT', 'recipientId': conversation, 'payload': toBase64(repo.vault.boxFor(peer, utf8.encode(sealed)))};
      }
    }
    final dto = await repo.api.post(_url(''), body) as Map<String, dynamic>;
    return ChatMessage(id: dto['id'] as String, conversation: conversation, senderId: myId, mine: true, text: text, createdAt: '${dto['createdAt']}');
  }

  Future<List<int>?> _conversationKey(String peerId, bool create) {
    final cacheKey = '${repo.id}:$peerId';
    var p = _directKeys[cacheKey];
    if (p == null) {
      p = _loadDirectKey(peerId, create);
      _directKeys[cacheKey] = p;
      // Lo que no se pudo (todavía) no queda guardado: se reintenta la próxima vez.
      p.then<void>((k) {
        if (k == null) _directKeys.remove(cacheKey);
      }, onError: (Object _) {
        _directKeys.remove(cacheKey);
      });
    }
    return p;
  }

  Future<List<int>?> _loadDirectKey(String peerId, bool create) async {
    if (!repo.vault.canUseDirectKeys) return null;
    final peer = await _member(peerId);
    final recipient = peer.recipient;
    final url = _url('/direct-keys/$peerId');
    Future<Map<String, dynamic>?> fetchMine() async {
      try {
        return await repo.api.get(url) as Map<String, dynamic>;
      } on ApiException catch (e) {
        if (e.statusCode == 404) return null;
        rethrow;
      }
    }

    var dto = await fetchMine();
    if (dto == null) {
      if (!create || recipient.pqPublicKey == null) return null;
      final made = repo.vault.newDirectKey(repo.id, myId, recipient);
      try {
        await repo.api.post(url, made.body);
        return made.key;
      } on ApiException catch (e) {
        // Las dos escribimos a la vez: vale la que quedó guardada.
        if (e.statusCode != 409) rethrow;
        dto = await fetchMine();
        if (dto == null) return null;
      }
    }
    return repo.vault.openDirectKeyCopy(repo.id, myId, peerId, recipient.signingPublicKey, wrappedKeyPq: dto['wrappedKeyPq'] as String, signaturePq: dto['signaturePq'] as String, createdById: dto['createdById'] as String);
  }
}
