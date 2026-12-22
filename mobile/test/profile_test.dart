import 'package:commit_mobile/state/profile.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('el perfil se guarda por cuenta, se lee igual y se borra al cerrar sesión', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = ProfileStore();
    expect((await store.read('u1')).jobs, isEmpty);
    expect((await store.read('u1')).gender, 'boy');

    await store.write('u1', const ProfileData(gender: 'girl', jobs: ['Desarrolladora', 'Docente'], taxId: '8-885-1905 DV 89', notes: 'Emprendedora e inversora', photo: 'Zm90bw=='));
    final back = await store.read('u1');
    expect(back.gender, 'girl');
    expect(back.photo, 'Zm90bw==');
    expect(back.jobs, ['Desarrolladora', 'Docente']);
    expect(back.taxId, '8-885-1905 DV 89');
    expect((await store.read('u2')).taxId, isEmpty); // otra cuenta no lo ve

    await store.forget('u1');
    expect((await store.read('u1')).taxId, isEmpty);
  });

  test('avatar según género', () {
    expect(avatarEmoji('girl'), isNot(avatarEmoji('boy')));
  });
}
