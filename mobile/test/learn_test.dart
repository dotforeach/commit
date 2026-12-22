import 'dart:io';
import 'dart:math';

import 'package:commit_mobile/data/learn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final c = LearnContent.parse(File('assets/learn/learn.json').readAsStringSync());

  test('contenido: todos los artículos tienen quiz de 3 preguntas válidas', () {
    expect(c.articles.length, 45);
    for (final a in c.articles) {
      final q = c.quizFor(a.slug);
      expect(q.length, 3, reason: a.slug);
      for (final x in q) {
        expect(x.answer, inInclusiveRange(0, x.options.length - 1), reason: a.slug);
        expect(x.options.length, greaterThanOrEqualTo(2));
      }
      expect(a.blocks, isNotEmpty);
      expect(levels, contains(a.level));
      expect(topics, contains(a.topic));
    }
  });

  test('consejos: cada uno enlaza a un artículo que existe', () {
    for (final tips in c.tips.values) {
      for (final t in tips) {
        expect(c.bySlug(t.article), isNotNull, reason: t.article);
      }
    }
    expect(c.tips.keys.toSet(), topics.toSet());
  });

  test('orden de básico a avanzado y relacionados del mismo tema', () {
    const order = {'basico': 0, 'intermedio': 1, 'avanzado': 2};
    for (var i = 1; i < c.articles.length; i++) {
      expect(order[c.articles[i].level]!, greaterThanOrEqualTo(order[c.articles[i - 1].level]!));
    }
    final a = c.articles.first;
    final rel = c.related(a);
    expect(rel.length, lessThanOrEqualTo(3));
    expect(rel.every((r) => r.topic == a.topic && r.slug != a.slug), isTrue);
    expect(a.minutes, greaterThanOrEqualTo(1));
  });

  test('quiz: aprueba solo con todas bien; las opciones se mezclan sin perder ninguna', () {
    final q = c.quizFor(c.articles.first.slug);
    expect(quizPassed(q, [for (final x in q) x.answer]), isTrue);
    expect(quizPassed(q, [q[0].answer, q[1].answer, null]), isFalse);
    expect(quizPassed(q, [(q[0].answer + 1) % q[0].options.length, q[1].answer, q[2].answer]), isFalse);
    expect(quizPassed(const [], const []), isFalse);
    expect(shuffledOrder(5, Random(1))..sort(), [0, 1, 2, 3, 4]);
  });

  test('progreso: formato igual a la web y tolerante a datos rotos', () {
    expect(serializeProgress({'b', 'a'}), '{"v":1,"completed":["a","b"]}');
    expect(parseProgress('{"v":1,"completed":["x","y",3]}'), {'x', 'y'});
    expect(parseProgress('basura'), isEmpty);
    expect(parseProgress(null), isEmpty);
  });
}
