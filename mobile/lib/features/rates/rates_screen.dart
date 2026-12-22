import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../data/household_repository.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';

const _usdTypes = {'official': 'Oficial', 'mep': 'MEP', 'blue': 'Blue', 'ccl': 'CCL', 'card': 'Tarjeta', 'crypto': 'Cripto', 'wholesale': 'Mayorista'};

final manualRatesProvider = FutureProvider<List<ManualRate>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null) return const [];
  return repo.manualRates();
});

/// Cotizaciones del hogar: tipo de dólar argentino (si usa pesos) y cotizaciones manuales.
class RatesScreen extends ConsumerWidget {
  const RatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(repositoryProvider);
    final manual = ref.watch(manualRatesProvider);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final canWrite = repo?.household.canWrite ?? false;
    final usesArs = repo != null && (repo.baseCurrency == 'ARS' || accounts.any((a) => a.currency == 'ARS'));
    Future<void> refresh() async {
      ref.invalidate(manualRatesProvider);
      ref.invalidate(converterProvider);
    }

    return ScreenScaffold(
      title: 'Cotizaciones',
      onRefresh: () async => refresh(),
      floating: canWrite ? FloatingActionButton.extended(onPressed: () => showFormSheet(context, _RateForm(onDone: refresh)), icon: const Icon(Icons.add), label: const Text('Cotización')) : null,
      children: [
        if (usesArs) ...[
          const SectionHeader('Dólar argentino'),
          const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Con cuál cotización se convierten los dólares a pesos en todo el hogar.')),
          SoftCard(
            child: RadioGroup<String>(
              groupValue: repo.household.usdRateType,
              onChanged: (v) async {
                if (!canWrite || v == null) return;
                await repo.setUsdRateType(v);
                await ref.read(sessionProvider.notifier).reloadMe();
              },
              child: Column(children: [
                for (final e in _usdTypes.entries) RadioListTile<String>(value: e.key, enabled: canWrite, title: Text(e.value)),
              ]),
            ),
          ),
          const SizedBox(height: 16),
        ],
        const SectionHeader('Cotizaciones manuales'),
        const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Tienen prioridad sobre las públicas. Se guardan cifradas.')),
        manual.view(
          retry: refresh,
          data: (list) => Column(children: [
            if (list.isEmpty) const EmptyBox('Aún no cargaste cotizaciones propias.'),
            for (final r in list)
              EntryRow(
                title: '1 ${r.base} = ${r.rate} ${r.quote}',
                subtitle: '${_usdTypes[r.rateType] ?? r.rateType} · ${r.date}',
                amount: '',
                color: const Color(0xFF4F46E5),
                icon: Icons.currency_exchange,
                onLongPress: !canWrite
                    ? null
                    : () async {
                        await repo!.removeManualRate(r.id);
                        await refresh();
                      },
              ),
            if (list.isNotEmpty && canWrite) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Mantén pulsada una cotización para borrarla.')),
          ]),
        ),
      ],
    );
  }
}

class _RateForm extends ConsumerStatefulWidget {
  const _RateForm({required this.onDone});
  final Future<void> Function() onDone;
  @override
  ConsumerState<_RateForm> createState() => _RateFormState();
}

class _RateFormState extends ConsumerState<_RateForm> {
  final _rate = TextEditingController();
  late String _base = ref.read(repositoryProvider)!.baseCurrency == 'USD' ? 'EUR' : 'USD';
  late String _quote = ref.read(repositoryProvider)!.baseCurrency;
  String _type = 'official';

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currencies = ref.watch(currenciesProvider).value?.keys.toList() ?? [_base, _quote];
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final repo = ref.read(repositoryProvider)!;
    final usesArs = repo.baseCurrency == 'ARS' || accounts.any((a) => a.currency == 'ARS');
    return FormSheet(
      title: 'Nueva cotización',
      saveLabel: 'Guardar',
      onSave: () async {
        final rate = parseDecimalInput(_rate.text);
        if (rate == null || compareDecimals(rate, '0') <= 0) return 'Escribe una cotización mayor que cero';
        if (_base == _quote) return 'Elige dos monedas distintas';
        await repo.addManualRate(base: _base, quote: _quote, rateType: usesArs ? _type : 'official', date: todayIso(), rate: rate);
        await widget.onDone();
        return null;
      },
      children: [
        DropdownButtonFormField<String>(initialValue: _base, decoration: const InputDecoration(labelText: '1 unidad de'), items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))], onChanged: (v) => setState(() => _base = v!)),
        gap(),
        DropdownButtonFormField<String>(initialValue: _quote, decoration: const InputDecoration(labelText: 'equivale a (moneda)'), items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))], onChanged: (v) => setState(() => _quote = v!)),
        gap(),
        if (usesArs) ...[
          DropdownButtonFormField<String>(initialValue: _type, decoration: const InputDecoration(labelText: 'Tipo'), items: [for (final e in _usdTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => setState(() => _type = v!)),
          gap(),
        ],
        amountField(_rate, 'Cotización', autofocus: true),
      ],
    );
  }
}
