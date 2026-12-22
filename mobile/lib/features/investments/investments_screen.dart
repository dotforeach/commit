import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/converter.dart';
import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/investments.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';
import '../debts/debt_sheets.dart' show fractionToPercent, percentToFraction;

const _cryptoSymbols = {'BTC', 'ETH', 'USDT', 'USDC'};
const _assetClasses = {'STOCK': 'Acción', 'CEDEAR': 'CEDEAR', 'BOND': 'Bono', 'ETF': 'ETF', 'MUTUAL_FUND': 'Fondo común', 'CRYPTO': 'Cripto', 'STABLECOIN': 'Stablecoin', 'REAL_ESTATE': 'Inmueble', 'OTHER': 'Otro'};
const _tradeLabels = {'BUY': 'Compra', 'SELL': 'Venta', 'DIVIDEND': 'Dividendo', 'INTEREST': 'Interés', 'FEE': 'Comisión'};

/// Patrimonio neto en la moneda principal: cuentas + plazos fijos + inversiones − deudas sin cuenta de préstamo.
final netWorthProvider = Provider<AsyncValue<NetWorth>>((ref) {
  final repo = ref.watch(repositoryProvider);
  final accounts = ref.watch(accountsProvider);
  final txs = ref.watch(transactionsProvider);
  final deposits = ref.watch(depositsProvider);
  final inv = ref.watch(investmentsProvider);
  final debts = ref.watch(debtsProvider);
  final conv = ref.watch(converterProvider).value ?? Converter(const []);
  for (final a in [accounts, txs, deposits, inv, debts]) {
    if (a.hasError) return AsyncValue.error(a.error!, a.stackTrace ?? StackTrace.current);
    if (!a.hasValue) return const AsyncValue.loading();
  }
  if (repo == null) return const AsyncValue.loading();
  final balances = computeBalances(accounts.requireValue, txs.requireValue);
  final items = <NetWorthItem>[];
  for (final a in accounts.requireValue.where((a) => !a.archived && a.includeInNetWorth)) {
    final v = double.tryParse(balances[a.id] ?? '0') ?? 0;
    final liability = a.type == AccountType.creditCard || a.type == AccountType.loan;
    items.add(NetWorthItem('account', a.name, a.currency, liability ? -v : v));
  }
  for (final d in deposits.requireValue.where((d) => d.status == 'ACTIVE')) {
    items.add(NetWorthItem('deposit', d.institution, d.currency, double.tryParse(d.principal) ?? 0));
  }
  final priceOf = priceResolver(inv.requireValue, conv);
  for (final h in computeHoldings(inv.requireValue.trades, priceOf)) {
    final asset = inv.requireValue.assets.where((a) => a.id == h.assetId).firstOrNull;
    if (asset == null || h.quantity <= 0) continue;
    items.add(NetWorthItem('investment', asset.symbol, asset.currency, h.marketValue ?? h.costBasis));
  }
  for (final d in debts.requireValue.where((d) => d.status == 'ACTIVE' && d.accountId == null)) {
    items.add(NetWorthItem('debt', d.name, d.currency, -(double.tryParse(d.balance) ?? 0)));
  }
  return AsyncValue.data(computeNetWorth(items, repo.baseCurrency, conv));
});

/// Último precio: el manual de hoy, si no la cotización pública (cripto), si no el último manual.
double? Function(String) priceResolver(Investments inv, Converter conv) {
  final today = todayIso();
  return (assetId) {
    final asset = inv.assets.where((a) => a.id == assetId).firstOrNull;
    final manual = inv.lastPrice(assetId);
    if (manual != null && manual.date.compareTo(today) >= 0) return double.tryParse(manual.price);
    if (asset != null && _cryptoSymbols.contains(asset.symbol)) {
      final auto = conv.rate(asset.symbol, asset.currency);
      if (auto != null) return auto;
    }
    return manual == null ? null : double.tryParse(manual.price);
  };
}

class InvestmentsScreen extends ConsumerWidget {
  const InvestmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nw = ref.watch(netWorthProvider);
    final deposits = ref.watch(depositsProvider);
    final inv = ref.watch(investmentsProvider);
    final money = ref.watch(moneyProvider);
    final conv = ref.watch(converterProvider).value ?? Converter(const []);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final t = Theme.of(context).textTheme;
    final today = todayIso();
    String m(double v, String c) => money(v.toStringAsFixed(2), c);
    return ScreenScaffold(
      title: 'Patrimonio e inversiones',
      onRefresh: () async => refreshAll(ref),
      children: [
        nw.view(
          retry: () => refreshAll(ref),
          data: (n) => SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Patrimonio neto (estimado)', style: t.bodyMedium),
              Text(m(n.total, n.currency), style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, color: n.total < 0 ? Brand.expense : Brand.indigo)),
              const SizedBox(height: 8),
              Text('Activos ${m(n.assets, n.currency)} · Pasivos ${m(n.liabilities, n.currency)}', style: t.bodySmall),
              Text('Cuentas ${m(n.byKind['account']!, n.currency)} · Plazos ${m(n.byKind['deposit']!, n.currency)} · Inversiones ${m(n.byKind['investment']!, n.currency)} · Deudas ${m(n.byKind['debt']!, n.currency)}', style: t.bodySmall),
              if (n.missing.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sin cotización, no se cuentan: ${n.missing.join(', ')}', style: t.bodySmall?.copyWith(color: Brand.expense))),
            ]),
          ),
        ),
        SectionHeader('Plazos fijos', actions: [if (canWrite) RoundIconButton(icon: Icons.add, tooltip: 'Agregar', onPressed: () => showFormSheet(context, const DepositForm()))]),
        deposits.view(
          retry: () => ref.invalidate(depositsProvider),
          data: (list) {
            if (list.isEmpty) return const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Aún no tienes plazos fijos.'));
            return Column(children: [
              for (final d in list.where((d) => d.status == 'ACTIVE' || d.status == 'MATURED'))
                Builder(builder: (_) {
                  final p = depositProjection(double.tryParse(d.principal) ?? 0, double.tryParse(d.annualRate) ?? 0, d.startDate, d.maturityDate, today);
                  return EntryRow(
                    title: d.institution,
                    subtitle: '${fractionToPercent(d.annualRate)}% anual · vence ${d.maturityDate} · ${p.matured ? 'vencido' : 'faltan ${p.daysLeft} días'}\nInterés estimado ${m(p.interest, d.currency)}',
                    amount: money(d.principal, d.currency),
                    amountColor: Brand.indigo,
                    color: Brand.indigo,
                    icon: Icons.lock_clock,
                    onTap: canWrite ? () => _depositActions(context, d, p) : null,
                  );
                }),
            ]);
          },
        ),
        SectionHeader('Inversiones', actions: [if (canWrite) RoundIconButton(icon: Icons.add, tooltip: 'Agregar', onPressed: () => showFormSheet(context, const TradeForm()))]),
        inv.view(
          retry: () => ref.invalidate(investmentsProvider),
          data: (i) {
            final holdings = computeHoldings(i.trades, priceResolver(i, conv)).where((h) => h.quantity > 0).toList();
            if (holdings.isEmpty) return const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Aún no registraste inversiones.'));
            return Column(children: [
              for (final h in holdings)
                Builder(builder: (_) {
                  final a = i.assets.firstWhere((a) => a.id == h.assetId);
                  final gain = h.unrealized;
                  return EntryRow(
                    title: '${a.symbol} · ${a.name}',
                    subtitle: '${h.quantity} a costo medio ${h.avgCost.toStringAsFixed(2)}${h.lastPrice == null ? ' · sin precio' : ' · precio ${h.lastPrice!.toStringAsFixed(2)}'}${gain == null ? '' : '\nResultado ${gain >= 0 ? '+' : ''}${m(gain, a.currency)}'}',
                    amount: m(h.marketValue ?? h.costBasis, a.currency),
                    amountColor: gain != null && gain < 0 ? Brand.expense : Brand.income,
                    color: Brand.indigo,
                    icon: Icons.show_chart,
                    onTap: canWrite ? () => showFormSheet(context, PriceForm(asset: a)) : null,
                  );
                }),
              if (i.trades.isNotEmpty) ...[
                const SectionHeader('Operaciones'),
                for (final tr in ([...i.trades]..sort((a, b) => b.date.compareTo(a.date))).take(15))
                  EntryRow(
                    title: '${_tradeLabels[tr.type]} ${i.assets.where((a) => a.id == tr.assetId).firstOrNull?.symbol ?? ''}',
                    subtitle: '${tr.date} · ${tr.quantity} × ${tr.unitPrice}',
                    amount: '',
                    amountColor: Brand.indigo,
                    color: Colors.grey,
                    icon: Icons.swap_vert,
                    onLongPress: canWrite ? () => _deleteTrade(context, ref, tr) : null,
                  ),
              ],
            ]);
          },
        ),
      ],
    );
  }

  void _deleteTrade(BuildContext context, WidgetRef ref, Trade tr) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminar operación'),
        content: const Text('También se elimina su movimiento de efectivo.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar'))],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider)!.deleteTrade(tr);
    ref.invalidate(investmentsProvider);
    ref.invalidate(transactionsProvider);
  }

  void _depositActions(BuildContext context, Deposit d, DepositProjection p) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (d.status == 'ACTIVE') FilledButton.icon(onPressed: () { Navigator.pop(sheet); showFormSheet(context, CollectForm(deposit: d, suggested: p.interest)); }, icon: const Icon(Icons.payments_outlined), label: const Text('Cobrar')),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: () { Navigator.pop(sheet); showFormSheet(context, DeleteDepositSheet(deposit: d)); }, icon: const Icon(Icons.delete_outline), label: const Text('Eliminar')),
          ]),
        ),
      ),
    );
  }
}

class DeleteDepositSheet extends ConsumerWidget {
  const DeleteDepositSheet({super.key, required this.deposit});
  final Deposit deposit;
  @override
  Widget build(BuildContext context, WidgetRef ref) => FormSheet(
        title: 'Eliminar plazo fijo',
        saveLabel: 'Eliminar',
        onSave: () async {
          await ref.read(repositoryProvider)!.deleteDeposit(deposit);
          ref.invalidate(depositsProvider);
          return null;
        },
        children: [Text('Se elimina el plazo fijo de ${deposit.institution}. El movimiento de capital en la cuenta no se revierte.')],
      );
}

class DepositForm extends ConsumerStatefulWidget {
  const DepositForm({super.key});
  @override
  ConsumerState<DepositForm> createState() => _DepositFormState();
}

class _DepositFormState extends ConsumerState<DepositForm> {
  final _inst = TextEditingController();
  final _principal = TextEditingController();
  final _rate = TextEditingController();
  String? _accountId;
  DateTime _start = DateTime.now();
  DateTime _maturity = DateTime.now().add(const Duration(days: 30));
  bool _renew = false;

  @override
  void dispose() {
    _inst.dispose();
    _principal.dispose();
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => !a.archived && a.type != AccountType.creditCard && a.type != AccountType.loan).toList();
    final acc = accounts.where((a) => a.id == _accountId).firstOrNull;
    final principal = parseDecimalInput(_principal.text);
    final rate = percentToFraction(_rate.text);
    final proj = principal != null && rate != null ? depositProjection(double.parse(principal), double.parse(rate), todayIso(_start), todayIso(_maturity), todayIso()) : null;
    return FormSheet(
      title: 'Nuevo plazo fijo',
      onSave: () async {
        if (_inst.text.trim().isEmpty) return 'Indica el banco o institución';
        if (acc == null) return 'Elige la cuenta de la que sale el capital';
        if (principal == null || compareDecimals(principal, '0') <= 0) return 'El capital debe ser mayor que cero';
        if (rate == null) return 'La tasa anual no es válida';
        if (!_maturity.isAfter(_start)) return 'El vencimiento debe ser posterior a la constitución';
        await ref.read(repositoryProvider)!.createDeposit(
              DepositDraft(accountId: acc.id, currency: acc.currency, rateType: 'FIXED', startDate: todayIso(_start), maturityDate: todayIso(_maturity), autoRenew: _renew, institution: _inst.text.trim(), principal: principal, annualRate: rate),
              'Plazo fijo ${_inst.text.trim()}',
            );
        ref.invalidate(depositsProvider);
        ref.invalidate(transactionsProvider);
        return null;
      },
      children: [
        TextField(controller: _inst, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Banco o institución')),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cuenta de origen'),
          items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currency})'))],
          onChanged: (v) => setState(() => _accountId = v),
        ),
        gap(),
        amountField(_principal, 'Capital', prefix: acc?.currency),
        gap(),
        TextField(controller: _rate, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Tasa nominal anual en %')),
        DateField(label: 'Constitución', value: _start, onChanged: (d) => setState(() => _start = d ?? _start)),
        DateField(label: 'Vencimiento', value: _maturity, onChanged: (d) => setState(() => _maturity = d ?? _maturity)),
        if (proj != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${proj.days} días · interés estimado ${proj.interest.toStringAsFixed(2)} · total ${proj.total.toStringAsFixed(2)}')),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Renovación automática'), value: _renew, onChanged: (v) => setState(() => _renew = v)),
      ],
    );
  }
}

class CollectForm extends ConsumerStatefulWidget {
  const CollectForm({super.key, required this.deposit, required this.suggested});
  final Deposit deposit;
  final double suggested;
  @override
  ConsumerState<CollectForm> createState() => _CollectFormState();
}

class _CollectFormState extends ConsumerState<CollectForm> {
  late final _interest = TextEditingController(text: widget.suggested.toString());
  DateTime _date = DateTime.now();
  String? _categoryId;

  @override
  void dispose() {
    _interest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived && c.kind == 'INCOME').toList();
    return FormSheet(
      title: 'Cobrar ${widget.deposit.institution}',
      saveLabel: 'Cobrar',
      onSave: () async {
        final interest = parseDecimalInput(_interest.text);
        if (interest == null || isNegative(interest)) return 'El interés no es válido';
        await ref.read(repositoryProvider)!.collectDeposit(widget.deposit, date: todayIso(_date), interest: interest, incomeCategoryId: _categoryId, description: 'Cobro plazo fijo ${widget.deposit.institution}');
        ref.invalidate(depositsProvider);
        ref.invalidate(transactionsProvider);
        return null;
      },
      children: [
        Text('Vuelve el capital ${widget.deposit.principal} ${widget.deposit.currency} a la cuenta y el interés entra como ingreso.'),
        gap(),
        amountField(_interest, 'Interés cobrado', prefix: widget.deposit.currency),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _categoryId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría del interés (opcional)'),
          items: [const DropdownMenuItem(value: null, child: Text('Sin categoría')), for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
          onChanged: (v) => setState(() => _categoryId = v),
        ),
        DateField(label: 'Fecha de cobro', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
      ],
    );
  }
}

class PriceForm extends ConsumerStatefulWidget {
  const PriceForm({super.key, required this.asset});
  final Asset asset;
  @override
  ConsumerState<PriceForm> createState() => _PriceFormState();
}

class _PriceFormState extends ConsumerState<PriceForm> {
  final _price = TextEditingController();
  DateTime _date = DateTime.now();
  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Precio de ${widget.asset.symbol}',
        onSave: () async {
          final v = parseDecimalInput(_price.text);
          if (v == null || compareDecimals(v, '0') <= 0) return 'Escribe un precio mayor que cero';
          await ref.read(repositoryProvider)!.addPrice(widget.asset.id, todayIso(_date), v);
          ref.invalidate(investmentsProvider);
          return null;
        },
        children: [amountField(_price, 'Precio por unidad', prefix: widget.asset.currency, autofocus: true), DateField(label: 'Fecha', value: _date, onChanged: (d) => setState(() => _date = d ?? _date))],
      );
}

class TradeForm extends ConsumerStatefulWidget {
  const TradeForm({super.key});
  @override
  ConsumerState<TradeForm> createState() => _TradeFormState();
}

class _TradeFormState extends ConsumerState<TradeForm> {
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _fees = TextEditingController(text: '0');
  final _symbol = TextEditingController();
  final _name = TextEditingController();
  String _type = 'BUY';
  String? _assetId; // null + _newAsset = activo nuevo
  bool _newAsset = false;
  String _class = 'STOCK';
  String? _accountId;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    for (final c in [_qty, _price, _fees, _symbol, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assets = ref.watch(investmentsProvider).value?.assets ?? const <Asset>[];
    final accounts = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => !a.archived && a.type != AccountType.creditCard && a.type != AccountType.loan).toList();
    final acc = accounts.where((a) => a.id == _accountId).firstOrNull;
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => c.kind == 'INCOME' && !c.archived).toList();
    return FormSheet(
      title: 'Nueva operación',
      onSave: () async {
        if (acc == null) return 'Elige la cuenta de inversión';
        final q = parseDecimalInput(_qty.text);
        final p = parseDecimalInput(_price.text);
        final f = parseDecimalInput(_fees.text);
        if (q == null || compareDecimals(q, '0') <= 0) return 'La cantidad debe ser mayor que cero';
        if (p == null || isNegative(p)) return 'El precio no es válido';
        if (f == null || isNegative(f)) return 'Las comisiones no son válidas';
        final repo = ref.read(repositoryProvider)!;
        var assetId = _assetId;
        if (_newAsset) {
          if (_symbol.text.trim().isEmpty) return 'Indica el símbolo del activo';
          assetId = await repo.createAsset(assetClass: _class, currency: acc.currency, symbol: _symbol.text.trim().toUpperCase(), name: _name.text.trim().isEmpty ? _symbol.text.trim().toUpperCase() : _name.text.trim());
        }
        if (assetId == null) return 'Elige el activo';
        final label = _newAsset ? _symbol.text.trim().toUpperCase() : assets.firstWhere((a) => a.id == assetId).symbol;
        await repo.addTrade(
          accountId: acc.id,
          assetId: assetId,
          type: _type,
          date: todayIso(_date),
          quantity: q,
          unitPrice: p,
          fees: f,
          description: '${_tradeLabels[_type]} $label',
          incomeCategoryId: cats.isEmpty ? null : cats.first.id,
        );
        ref.invalidate(investmentsProvider);
        ref.invalidate(transactionsProvider);
        return null;
      },
      children: [
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final e in _tradeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _type = v!),
        ),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _newAsset ? '__new' : _assetId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Activo'),
          items: [for (final a in assets) DropdownMenuItem(value: a.id, child: Text('${a.symbol} · ${a.name}')), const DropdownMenuItem(value: '__new', child: Text('+ Activo nuevo'))],
          onChanged: (v) => setState(() {
            _newAsset = v == '__new';
            _assetId = _newAsset ? null : v;
          }),
        ),
        if (_newAsset) ...[
          gap(),
          TextField(controller: _symbol, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Símbolo (AAPL, BTC…)')),
          gap(),
          TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nombre (opcional)')),
          gap(),
          DropdownButtonFormField<String>(
            initialValue: _class,
            decoration: const InputDecoration(labelText: 'Clase'),
            items: [for (final e in _assetClasses.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _class = v!),
          ),
        ],
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cuenta (el efectivo se mueve aquí)'),
          items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currency})'))],
          onChanged: (v) => setState(() => _accountId = v),
        ),
        gap(),
        Row(children: [
          Expanded(child: amountField(_qty, 'Cantidad')),
          const SizedBox(width: 12),
          Expanded(child: amountField(_price, 'Precio unit.', prefix: acc?.currency)),
        ]),
        gap(),
        amountField(_fees, 'Comisiones', prefix: acc?.currency),
        DateField(label: 'Fecha', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
      ],
    );
  }
}
