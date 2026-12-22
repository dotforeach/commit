import 'dart:convert';
import 'dart:math';

/// "Aprende": artículos, quizzes y consejos (contenido estático exportado de la web con tool/export_learn.mjs).
const levels = ['basico', 'intermedio', 'avanzado'];
const topics = ['personal', 'deudas', 'pareja', 'inversion'];
const levelNames = {'basico': 'Básico', 'intermedio': 'Intermedio', 'avanzado': 'Avanzado'};
const topicNames = {'personal': 'Finanzas personales', 'deudas': 'Deudas y crédito', 'pareja': 'Pareja y familia', 'inversion': 'Ahorro e inversión'};

/// Bloque de un artículo: h (título), p (párrafo), ul/ol (listas) o tip (recuadro "La clave").
class ArticleBlock {
  const ArticleBlock(this.kind, this.text, [this.items = const []]);
  final String kind; // h | p | ul | ol | tip
  final String text;
  final List<String> items;

  factory ArticleBlock.fromJson(Map<String, dynamic> j) {
    for (final k in ['h', 'p', 'tip']) {
      if (j[k] != null) return ArticleBlock(k, '${j[k]}');
    }
    for (final k in ['ul', 'ol']) {
      if (j[k] != null) return ArticleBlock(k, '', [for (final e in j[k] as List) '$e']);
    }
    return const ArticleBlock('p', '');
  }
}

class Article {
  const Article({required this.slug, required this.title, required this.summary, required this.level, required this.topic, required this.region, required this.blocks});
  final String slug, title, summary, level, topic;
  final String? region;
  final List<ArticleBlock> blocks;

  factory Article.fromJson(Map<String, dynamic> j) => Article(
        slug: j['slug'] as String,
        title: j['title'] as String,
        summary: j['summary'] as String,
        level: j['level'] as String,
        topic: j['topic'] as String,
        region: j['region'] as String?,
        blocks: [for (final b in j['blocks'] as List) ArticleBlock.fromJson(b as Map<String, dynamic>)],
      );

  /// Minutos de lectura (≈ 200 palabras por minuto).
  int get minutes {
    final text = blocks.map((b) => b.kind == 'ul' || b.kind == 'ol' ? b.items.join(' ') : b.text).join(' ');
    return max(1, (text.split(RegExp(r'\s+')).length / 200).round());
  }
}

class QuizQuestion {
  const QuizQuestion({required this.q, required this.options, required this.answer, required this.why});
  final String q, why;
  final List<String> options;
  final int answer;
  factory QuizQuestion.fromJson(Map<String, dynamic> j) => QuizQuestion(q: j['q'] as String, options: [for (final o in j['options'] as List) '$o'], answer: (j['answer'] as num).toInt(), why: j['why'] as String);
}

class Tip {
  const Tip(this.text, this.article);
  final String text, article;
}

class LearnContent {
  const LearnContent({required this.articles, required this.quizzes, required this.tips});
  final List<Article> articles;
  final Map<String, List<QuizQuestion>> quizzes;
  final Map<String, List<Tip>> tips;

  factory LearnContent.parse(String jsonText) {
    final j = jsonDecode(jsonText) as Map<String, dynamic>;
    const order = {'basico': 0, 'intermedio': 1, 'avanzado': 2};
    final articles = [for (final a in j['articles'] as List) Article.fromJson(a as Map<String, dynamic>)];
    // sort estable: de básico a avanzado, respetando el orden original dentro de cada nivel
    final indexed = [for (var i = 0; i < articles.length; i++) (i, articles[i])]..sort((a, b) {
        final c = order[a.$2.level]!.compareTo(order[b.$2.level]!);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return LearnContent(
      articles: [for (final e in indexed) e.$2],
      quizzes: {for (final e in (j['quizzes'] as Map<String, dynamic>).entries) e.key: [for (final q in e.value as List) QuizQuestion.fromJson(q as Map<String, dynamic>)]},
      tips: {for (final e in (j['tips'] as Map<String, dynamic>).entries) e.key: [for (final t in e.value as List) Tip((t as Map)['text'] as String, t['article'] as String)]},
    );
  }

  Article? bySlug(String slug) => articles.where((a) => a.slug == slug).firstOrNull;
  List<QuizQuestion> quizFor(String slug) => quizzes[slug] ?? const [];

  /// Del mismo tema, hasta 3.
  List<Article> related(Article a) => articles.where((o) => o.topic == a.topic && o.slug != a.slug).take(3).toList();
}

/// Orden aleatorio de las opciones (cada intento las mezcla de nuevo).
List<int> shuffledOrder(int n, [Random? random]) => List.generate(n, (i) => i)..shuffle(random);

/// Aprobado solo si acertó todas.
bool quizPassed(List<QuizQuestion> questions, List<int?> picks) => questions.isNotEmpty && [for (var i = 0; i < questions.length; i++) picks.length > i && picks[i] == questions[i].answer].every((x) => x);

/// Progreso: slugs de artículos completados. Solo crece: la unión nunca pierde nada.
Set<String> parseProgress(String? json) {
  if (json == null) return {};
  try {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return {for (final s in (j['completed'] as List? ?? const [])) if (s is String) s};
  } catch (_) {
    return {};
  }
}

String serializeProgress(Set<String> completed) => jsonEncode({'v': 1, 'completed': completed.toList()..sort()});
