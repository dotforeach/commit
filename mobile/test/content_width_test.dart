import 'package:commit_mobile/app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('solo una tablet en horizontal usa casi todo el ancho', () {
    expect(contentMaxWidth(const Size(1280, 800)), closeTo(1228.8, .01));
    expect(contentMaxWidth(const Size(800, 1280)), 720); // tablet en vertical
    expect(contentMaxWidth(const Size(900, 410)), 720); // teléfono en horizontal
  });
}
