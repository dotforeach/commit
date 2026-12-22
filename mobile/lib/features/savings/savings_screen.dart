import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';
import 'goal_sheets.dart';

String goalKindLabel(String kind) => switch (kind) {
      'EMERGENCY_FUND' => 'Fondo de emergencia',
      'RETIREMENT' => 'Retiro',
      _ => 'Meta de ahorro',
    };

class SavingsScreen extends ConsumerWidget {
  const SavingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider);
    final money = ref.watch(moneyProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    return ScreenScaffold(
      title: 'Ahorro y metas',
      floating: canWrite ? FloatingActionButton(heroTag: 'goal-add', backgroundColor: Brand.indigo, foregroundColor: Colors.white, shape: const CircleBorder(), onPressed: () => showGoalForm(context), child: const Icon(Icons.add, size: 30)) : null,
      onRefresh: () async {
        ref.invalidate(goalsProvider);
        await ref.read(goalsProvider.future);
      },
      children: [
        goals.view(
          retry: () => ref.invalidate(goalsProvider),
          data: (list) {
            if (list.isEmpty) return const EmptyBox('Aún no tienes metas de ahorro.\nCrea la primera con el botón +.');
            final t = Theme.of(context).textTheme;
            return Column(
              children: [
                for (final g in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: SoftCard(
                      onTap: canWrite ? () => _actions(context, g) : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(child: Text(g.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
                            Text(goalKindLabel(g.kind), style: t.bodySmall),
                          ]),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(value: ratioOf(g.saved, g.targetAmount).clamp(0, 1).toDouble(), minHeight: 12, color: Brand.income, backgroundColor: surfaceTint(context)),
                          ),
                          const SizedBox(height: 8),
                          Text('${money(g.saved, g.currency)} de ${money(g.targetAmount, g.currency)}  ·  ${(ratioOf(g.saved, g.targetAmount) * 100).round()} %', style: t.bodyMedium),
                          if (g.targetDate != null) Text('Meta para el ${g.targetDate}', style: t.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  void _actions(BuildContext context, Goal g) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton.icon(onPressed: () { Navigator.pop(sheet); showContribution(context, g); }, icon: const Icon(Icons.savings_outlined), label: const Text('Aportar o retirar')),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: () { Navigator.pop(sheet); showGoalForm(context, goal: g); }, icon: const Icon(Icons.edit_outlined), label: const Text('Editar meta')),
          ]),
        ),
      ),
    );
  }
}
