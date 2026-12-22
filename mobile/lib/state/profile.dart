import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'session.dart';

/// Datos personales opcionales: a qué se dedica, cédula/DNI/ID fiscal, nota, foto y avatar (chico o chica).
/// Se guardan SOLO en este teléfono (llavero del sistema), por cuenta: el servidor no los recibe.
class ProfileData {
  const ProfileData({this.gender = 'boy', this.jobs = const [], this.taxId = '', this.notes = '', this.photo = ''});
  final String gender; // 'boy' | 'girl'
  final List<String> jobs;
  final String taxId;
  final String notes;

  /// Foto de perfil en base64 (JPEG reducido); vacía = se muestra el avatar.
  final String photo;

  ProfileData copyWith({String? gender, List<String>? jobs, String? taxId, String? notes, String? photo}) => ProfileData(gender: gender ?? this.gender, jobs: jobs ?? this.jobs, taxId: taxId ?? this.taxId, notes: notes ?? this.notes, photo: photo ?? this.photo);

  Map<String, dynamic> toJson() => {'gender': gender, 'jobs': jobs, 'taxId': taxId, 'notes': notes, 'photo': photo};

  factory ProfileData.fromJson(Map<String, dynamic> j) => ProfileData(
        gender: j['gender'] == 'girl' ? 'girl' : 'boy',
        jobs: [for (final e in (j['jobs'] as List? ?? const [])) '$e'],
        taxId: '${j['taxId'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
        photo: '${j['photo'] ?? ''}',
      );
}

class ProfileStore {
  ProfileStore([FlutterSecureStorage? s]) : _s = s ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  String _key(String userId) => 'commit.profile.$userId';

  Future<ProfileData> read(String userId) async {
    try {
      final raw = await _s.read(key: _key(userId));
      if (raw == null) return const ProfileData();
      return ProfileData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const ProfileData();
    }
  }

  Future<void> write(String userId, ProfileData d) => _s.write(key: _key(userId), value: jsonEncode(d.toJson()));
  Future<void> forget(String userId) => _s.delete(key: _key(userId));
}

final profileStoreProvider = Provider<ProfileStore>((ref) => ProfileStore());

class ProfileNotifier extends AsyncNotifier<ProfileData> {
  @override
  Future<ProfileData> build() async {
    final me = ref.watch(sessionProvider).me;
    if (me == null) return const ProfileData();
    return ref.read(profileStoreProvider).read(me.user.id);
  }

  Future<void> save(ProfileData d) async {
    final me = ref.read(sessionProvider).me;
    if (me == null) return;
    await ref.read(profileStoreProvider).write(me.user.id, d);
    state = AsyncData(d);
  }
}

final profileProvider = AsyncNotifierProvider<ProfileNotifier, ProfileData>(ProfileNotifier.new);

/// Avatar por género: chico o chica.
String avatarEmoji(String gender) => gender == 'girl' ? '👩' : '🧑';
