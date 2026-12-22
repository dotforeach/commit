import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/learn.dart';
import '../../state/learn.dart';
import '../../ui/widgets.dart';

const _disclaimer = 'Contenido educativo general, no asesoramiento financiero, legal ni impositivo. Montos, tasas y normas pueden cambiar: verifica los valores vigentes con las entidades oficiales o un profesional.';

Color _levelColor(String level) => switch (level) { 'basico' => Brand.income, 'intermedio' => const Color(0xFFB7791F), _ => Brand.expense };

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c, fontWeight: FontWeight.w600)),
    );
  }
}

/// Aprende: guías de finanzas personales, de lo básico a lo avanzado.
class LearnScreen extends ConsumerStatefulWidget {
  const LearnScreen({super.key});
  @override
  ConsumerState<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends ConsumerState<LearnScreen> {
  String? _topic, _level;

  @override
  Widget build(BuildContext context) {
    final content = ref.watch(learnContentProvider);
    final done = ref.watch(learningProvider);
    return ScreenScaffold(
      title: 'Aprende',
      children: [
        content.view(
          retry: () => ref.invalidate(learnContentProvider),
          data: (c) {
            final all = c.articles;
            final list = [for (final a in all) if ((_topic == null || a.topic == _topic) && (_level == null || a.level == _level)) a];
            final doneCount = all.where((a) => done.contains(a.slug)).length;
            final t = Theme.of(context).textTheme;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Guías de finanzas personales, de lo básico a lo avanzado, pensadas para Panamá.'),
              const SizedBox(height: 16),
              SoftCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Tu progreso', style: t.titleMedium),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: all.isEmpty ? 0 : doneCount / all.length, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                  const SizedBox(height: 8),
                  Text(doneCount == all.length ? '¡Completaste todos los artículos! 🎉' : '$doneCount de ${all.length} artículos. Completa uno respondiendo bien su mini quiz al final.', style: t.bodySmall),
                ]),
              ),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final tp in topics) Padding(padding: const EdgeInsets.only(right: 8), child: FilterChip(label: Text(topicNames[tp]!), selected: _topic == tp, onSelected: (v) => setState(() => _topic = v ? tp : null))),
                ]),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final lv in levels) Padding(padding: const EdgeInsets.only(right: 8), child: FilterChip(label: Text(levelNames[lv]!), selected: _level == lv, onSelected: (v) => setState(() => _level = v ? lv : null))),
                ]),
              ),
              const SizedBox(height: 12),
              _Tips(content: c, topic: _topic),
              const SectionHeader('Artículos'),
              if (list.isEmpty) const EmptyBox('No hay artículos con esos filtros.'),
              for (final a in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SoftCard(
                    onTap: () => context.push('/aprende/${a.slug}'),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        _Badge(levelNames[a.level]!, color: _levelColor(a.level)),
                        _Badge(topicNames[a.topic]!),
                        if (a.region == 'AR') const _Badge('Referente: Argentina'),
                        if (done.contains(a.slug)) const _Badge('Completado', color: Brand.income),
                      ]),
                      const SizedBox(height: 10),
                      Text(a.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(a.summary, style: t.bodyMedium),
                      const SizedBox(height: 6),
                      Text('${a.minutes} min de lectura', style: t.bodySmall),
                    ]),
                  ),
                ),
              Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_disclaimer, style: t.bodySmall)),
            ]);
          },
        ),
      ],
    );
  }
}

class _Tips extends StatelessWidget {
  const _Tips({required this.content, required this.topic});
  final LearnContent content;
  final String? topic;
  @override
  Widget build(BuildContext context) {
    final groups = [for (final tp in (topic == null ? topics : [topic!])) ...(content.tips[tp] ?? const <Tip>[]).map((t) => (tp, t))];
    if (groups.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('Consejos rápidos'),
      SizedBox(
        height: 190,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: groups.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final (tp, tip) = groups[i];
            return SizedBox(
              width: 260,
              child: SoftCard(
                onTap: () => context.push('/aprende/${tip.article}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _Badge(topicNames[tp]!),
                  const SizedBox(height: 8),
                  Expanded(child: Text(tip.text, maxLines: 5, overflow: TextOverflow.ellipsis)),
                  Text('Leer más', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class ArticleScreen extends ConsumerWidget {
  const ArticleScreen({super.key, required this.slug});
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ref.watch(learnContentProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: content.view(
          retry: () => ref.invalidate(learnContentProvider),
          data: (c) {
            final a = c.bySlug(slug);
            if (a == null) return const Center(child: Text('No encontramos ese artículo.'));
            return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
              Wrap(spacing: 6, runSpacing: 6, children: [_Badge(levelNames[a.level]!, color: _levelColor(a.level)), _Badge(topicNames[a.topic]!), if (a.region == 'AR') const _Badge('Referente: Argentina')]),
              const SizedBox(height: 12),
              Text(a.title, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(a.summary, style: t.titleSmall?.copyWith(color: t.bodySmall?.color)),
              const SizedBox(height: 4),
              Text('${a.minutes} min de lectura', style: t.bodySmall),
              const SizedBox(height: 20),
              for (final b in a.blocks) _BlockView(b),
              Text(_disclaimer, style: t.bodySmall),
              if (c.quizFor(a.slug).isNotEmpty) _Quiz(slug: a.slug, questions: c.quizFor(a.slug)),
              const SizedBox(height: 24),
              if (c.related(a).isNotEmpty) ...[
                Text('Sigue leyendo', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                for (final r in c.related(a))
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: SoftCard(onTap: () => context.pushReplacement('/aprende/${r.slug}'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Badge(levelNames[r.level]!, color: _levelColor(r.level)), const SizedBox(height: 6), Text(r.title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)), Text(r.summary, style: t.bodySmall)]))),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

class _BlockView extends StatelessWidget {
  const _BlockView(this.b);
  final ArticleBlock b;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    switch (b.kind) {
      case 'h':
        return Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(b.text, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)));
      case 'ul':
      case 'ol':
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < b.items.length; i++)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 24, child: Text(b.kind == 'ol' ? '${i + 1}.' : '•', style: t.bodyLarge)), Expanded(child: Text(b.items[i], style: t.bodyLarge))])),
          ]),
        );
      case 'tip':
        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(16)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.lightbulb_outline), const SizedBox(width: 10), Expanded(child: Text.rich(TextSpan(children: [const TextSpan(text: 'La clave: ', style: TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: b.text)]), style: t.bodyLarge))]),
        );
      default:
        return Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(b.text, style: t.bodyLarge?.copyWith(height: 1.5)));
    }
  }
}

class _Quiz extends ConsumerStatefulWidget {
  const _Quiz({required this.slug, required this.questions});
  final String slug;
  final List<QuizQuestion> questions;
  @override
  ConsumerState<_Quiz> createState() => _QuizState();
}

class _QuizState extends ConsumerState<_Quiz> {
  late List<List<int>> _orders = _shuffle();
  late List<int?> _picks = List.filled(widget.questions.length, null);
  bool _submitted = false;

  List<List<int>> _shuffle() => [for (final q in widget.questions) shuffledOrder(q.options.length)];

  bool get _allAnswered => _picks.every((p) => p != null);
  bool get _passed => quizPassed(widget.questions, _picks);

  Future<void> _submit() async {
    setState(() => _submitted = true);
    if (_passed) await ref.read(learningProvider.notifier).complete(widget.slug);
  }

  void _retry() => setState(() {
        _orders = _shuffle();
        _picks = List.filled(widget.questions.length, null);
        _submitted = false;
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final already = ref.watch(learningProvider).contains(widget.slug);
    final right = [for (var i = 0; i < widget.questions.length; i++) if (_picks[i] == widget.questions[i].answer) i].length;
    return Container(
      margin: const EdgeInsets.only(top: 28),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: .5), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Pon a prueba lo que aprendiste', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Responde bien las ${widget.questions.length} preguntas para completar este artículo.', style: t.bodySmall),
        if (already && !_submitted) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [Icon(Icons.verified, color: scheme.primary), const SizedBox(width: 8), const Expanded(child: Text('Ya completaste este artículo. Puedes repasar el quiz cuando quieras.'))])),
        const SizedBox(height: 14),
        for (var qi = 0; qi < widget.questions.length; qi++) ...[
          Text('${qi + 1}. ${widget.questions[qi].q}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final oi in _orders[qi])
            Builder(builder: (context) {
              final q = widget.questions[qi];
              final isRight = _submitted && oi == q.answer;
              final isWrong = _submitted && _picks[qi] == oi && oi != q.answer;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isRight ? Brand.income : isWrong ? Brand.expense : scheme.outlineVariant),
                  color: isRight ? Brand.income.withValues(alpha: .12) : isWrong ? Brand.expense.withValues(alpha: .12) : null,
                ),
                child: RadioListTile<int>(
                  value: oi,
                  // ignore: deprecated_member_use
                  groupValue: _picks[qi],
                  // ignore: deprecated_member_use
                  onChanged: _submitted ? null : (v) => setState(() => _picks[qi] = v),
                  title: Text(q.options[oi]),
                  dense: true,
                ),
              );
            }),
          if (_submitted) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(widget.questions[qi].why, style: t.bodySmall)),
          const SizedBox(height: 8),
        ],
        if (_submitted && _passed) Row(children: [Icon(Icons.celebration, color: scheme.primary), const SizedBox(width: 8), const Expanded(child: Text('¡Bien! Completaste este artículo.', style: TextStyle(fontWeight: FontWeight.w600)))]),
        if (_submitted && !_passed) ...[
          Text('Acertaste $right de ${widget.questions.length}. Lee las explicaciones e inténtalo de nuevo.', style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _retry, child: const Text('Intentar de nuevo')),
        ],
        if (!_submitted) FilledButton(onPressed: _allAnswered ? _submit : null, child: const Text('Revisar respuestas')),
      ]),
    );
  }
}
