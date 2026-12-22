import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/tools_math.dart';
import '../../ui/widgets.dart';

/// Las herramientas son públicas: se calculan en el teléfono, en dólares, sin consultar el catálogo de monedas.
String usd(double n) {
  final fixed = n.abs().toStringAsFixed(2).split('.');
  final int = fixed[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${n < 0 ? '-' : ''}\$$int.${fixed[1]}';
}

/// Lee un número escrito por la persona ("1,500.50"); 0 si está vacío o es inválido.
double num(String s) => double.tryParse(parseDecimalInput(s) ?? '0') ?? 0;

/// Lee un porcentaje ("18.99") como fracción (0.1899).
double pct(String s) => num(s) / 100;

String percentText(double fraction) => '${(fraction * 10000).round() / 100} %';

const _disclaimer = 'Son estimaciones educativas, no ofertas de un banco. Las tasas de referencia se revisaron el $ratesCheckedAt; cada banco define la tasa final según tu perfil.';

const _tools = [
  ('Calculadora de impuestos de Panamá', 'Tu salario neto después del Seguro Social, el Seguro Educativo y el ISR, y una tabla por rangos.', Icons.receipt_long_outlined, '/herramientas/impuestos'),
  ('Interés compuesto', 'Cuánto crece tu ahorro con aportes mensuales y el paso del tiempo.', Icons.trending_up, '/herramientas/interes-compuesto'),
  ('Hipoteca', 'Tu cuota mensual, los intereses totales y cómo baja la deuda, con tasas de bancos de Panamá.', Icons.home_outlined, '/herramientas/hipoteca'),
  ('Tarjeta de crédito', 'Cuánto tardas en pagar tu saldo y cuánto te cuesta pagar solo el mínimo.', Icons.credit_card, '/herramientas/tarjeta-de-credito'),
  ('Tarjeta de débito', 'Cuánto te cuesta tu cuenta al año, y si conviene pagar con débito o con crédito.', Icons.account_balance_wallet_outlined, '/herramientas/tarjeta-de-debito'),
];

class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});
  @override
  Widget build(BuildContext context) => ScreenScaffold(
        title: 'Herramientas',
        children: [
          const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('Calculadoras gratuitas para decidir con números: ahorro, hipoteca, impuestos y tarjetas. Todo se calcula en tu teléfono.')),
          for (final t in _tools)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SoftCard(
                onTap: () => context.push(t.$4),
                child: Row(children: [
                  Icon(t.$3, size: 30),
                  const SizedBox(width: 16),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t.$1, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)), const SizedBox(height: 4), Text(t.$2, style: Theme.of(context).textTheme.bodySmall)])),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_disclaimer, style: Theme.of(context).textTheme.bodySmall)),
        ],
      );
}

// ── Piezas comunes ──

class _Num extends StatefulWidget {
  const _Num(this.label, this.initial, this.onChanged, {this.prefix, this.suffix});
  final String label, initial;
  final String? prefix, suffix;
  final ValueChanged<String> onChanged;
  @override
  State<_Num> createState() => _NumState();
}

class _NumState extends State<_Num> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: _c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: widget.label, prefixText: widget.prefix, suffixText: widget.suffix),
          onChanged: widget.onChanged,
        ),
      );
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, {this.sub, this.color});
  final String label, value;
  final String? sub;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: t.bodySmall),
          const SizedBox(height: 2),
          Text(value, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: color)),
          if (sub != null) Text(sub!, style: t.bodySmall),
        ]),
      ),
    );
  }
}

class _ToolScaffold extends StatelessWidget {
  const _ToolScaffold({required this.title, required this.subtitle, required this.children});
  final String title, subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ScreenScaffold(
        title: title,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(subtitle)),
          ...children,
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_disclaimer, style: Theme.of(context).textTheme.bodySmall)),
        ],
      );
}

Widget _h(BuildContext context, String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 8), child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)));

Widget _table(BuildContext context, List<String> head, List<List<String>> rows) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 22,
        headingRowHeight: 40,
        dataRowMinHeight: 36,
        dataRowMaxHeight: 40,
        columns: [for (final h in head) DataColumn(label: Text(h, style: const TextStyle(fontWeight: FontWeight.w700)))],
        rows: [for (final r in rows) DataRow(cells: [for (final c in r) DataCell(Text(c))])],
      ),
    );

// ── Impuestos ──

class TaxScreen extends StatefulWidget {
  const TaxScreen({super.key});
  @override
  State<TaxScreen> createState() => _TaxState();
}

class _TaxState extends State<TaxScreen> {
  String salary = '1,000', from = '600', to = '2,000', ss = '${panamaSocialSecurity * 100}', se = '${panamaEducationInsurance * 100}';
  double step = 100;
  bool biweekly = false;

  @override
  Widget build(BuildContext context) {
    final mine = salaryBreakdown(num(salary), socialSecurity: pct(ss), educationInsurance: pct(se));
    final share = mine.gross == 0 ? '0' : '${(mine.totalDeductions / mine.gross * 1000).round() / 10}';
    final table = salaryTable(num(from), num(to), step, socialSecurity: pct(ss), educationInsurance: pct(se));
    final rows = biweekly ? [for (final r in table.rows) toBiweekly(r)] : table.rows;
    final t = Theme.of(context).textTheme;
    return _ToolScaffold(
      title: 'Impuestos de Panamá',
      subtitle: 'Cuánto te descuentan por ley de tu salario como asalariado en Panamá.',
      children: [
        _h(context, 'Tu salario'),
        _Num('Salario bruto mensual', salary, (v) => setState(() => salary = v), prefix: '\$ '),
        _Kpi('Te queda', usd(mine.net), sub: 'al mes', color: Brand.income),
        _Kpi('Descuentos', '-${usd(mine.totalDeductions)}', sub: '$share % de tu salario', color: Brand.expense),
        _Kpi('ISR', mine.incomeTax > 0 ? '-${usd(mine.incomeTax)}' : '--'),
        _Kpi('Seguro Social + Seguro Educativo', '-${usd(mine.socialSecurity + mine.educationInsurance)}'),
        _h(context, 'Compara rangos de salario'),
        Row(children: [Expanded(child: _Num('Desde (mensual)', from, (v) => setState(() => from = v), prefix: '\$ ')), const SizedBox(width: 12), Expanded(child: _Num('Hasta (mensual)', to, (v) => setState(() => to = v), prefix: '\$ '))]),
        Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<double>(initialValue: step, decoration: const InputDecoration(labelText: 'Incremento'), items: [for (final s in const <double>[50, 100, 250, 500, 1000]) DropdownMenuItem(value: s, child: Text(usd(s)))], onChanged: (v) => setState(() => step = v!)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<bool>(initialValue: biweekly, decoration: const InputDecoration(labelText: 'Mostrar'), items: const [DropdownMenuItem(value: false, child: Text('mensual')), DropdownMenuItem(value: true, child: Text('quincenal'))], onChanged: (v) => setState(() => biweekly = v!)),
            ),
          ),
        ]),
        Row(children: [Expanded(child: _Num('Seguro Social', ss, (v) => setState(() => ss = v), suffix: '%')), const SizedBox(width: 12), Expanded(child: _Num('Seguro Educativo', se, (v) => setState(() => se = v), suffix: '%'))]),
        if (rows.isEmpty)
          const Text('Revisa el rango: "hasta" tiene que ser mayor o igual que "desde".')
        else ...[
          _table(context, ['Salario (${biweekly ? 'quincenal' : 'mensual'})', 'Con descuento', 'Descuentos', 'ISR', 'S. Social', 'S. Educ.'], [
            for (final r in rows) [usd(r.gross), usd(r.net), '-${usd(r.totalDeductions)}', r.incomeTax > 0 ? '-${usd(r.incomeTax)}' : '--', '-${usd(r.socialSecurity)}', '-${usd(r.educationInsurance)}'],
          ]),
          if (table.truncated) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Se muestran las primeras $maxTaxRows filas: usa un incremento mayor.', style: t.bodySmall)),
        ],
        _h(context, 'Cómo se calcula'),
        for (final line in const [
          'Seguro Social 9.75 % y Seguro Educativo 1.25 % del salario bruto. Puedes cambiar los porcentajes si tu caso es distinto.',
          'ISR: se proyecta tu ingreso anual como salario × 13 (12 meses más el décimo tercer mes) y se aplica la tabla: 0 % hasta \$11,000; 15 % del excedente hasta \$50,000; y \$5,850 más 25 % de lo que pase de \$50,000. El resultado se reparte en 13 pagos.',
          'Es la retención habitual de planilla. No incluye deducciones personales (intereses hipotecarios, gastos médicos o educativos), que bajan el impuesto en la declaración anual.',
          'Servidores públicos: en general aplican los mismos porcentajes; confirma con tu oficina de recursos humanos.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $line', style: t.bodySmall)),
      ],
    );
  }
}

// ── Interés compuesto ──

class CompoundScreen extends StatefulWidget {
  const CompoundScreen({super.key});
  @override
  State<CompoundScreen> createState() => _CompoundState();
}

class _CompoundState extends State<CompoundScreen> {
  String initial = '1,000', monthly = '100', rate = '6', years = '20';

  @override
  Widget build(BuildContext context) {
    final yrs = num(years).clamp(1, 60).toDouble();
    final r = compoundGrowth(initial: num(initial), monthly: num(monthly), annualRate: pct(rate), years: yrs);
    final maxBalance = r.rows.fold<double>(1, (m, x) => x.balance > m ? x.balance : m);
    return _ToolScaffold(
      title: 'Interés compuesto',
      subtitle: 'Mira cómo los intereses generan más intereses. Cambia los valores y el resultado se actualiza al instante.',
      children: [
        _Num('Monto inicial', initial, (v) => setState(() => initial = v), prefix: '\$ '),
        _Num('Aporte mensual', monthly, (v) => setState(() => monthly = v), prefix: '\$ '),
        Row(children: [Expanded(child: _Num('Tasa de interés anual', rate, (v) => setState(() => rate = v), suffix: '%')), const SizedBox(width: 12), Expanded(child: _Num('Años', years, (v) => setState(() => years = v)))]),
        Text('Capitalización mensual; los aportes se suman al final de cada mes.', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        _Kpi('Tendrás en ${yrs.round()} años', usd(r.finalRow.balance), color: Brand.income),
        _Kpi('Lo que aportaste', usd(r.finalRow.contributed)),
        _Kpi('Intereses ganados', usd(r.finalRow.interest), sub: 'Equivale a una tasa efectiva anual de ${percentText(r.effectiveRate)}.'),
        _h(context, 'Año por año'),
        for (final row in r.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              SizedBox(width: 56, child: Text('Año ${row.year}', style: Theme.of(context).textTheme.bodySmall)),
              Expanded(
                child: Stack(children: [
                  Container(height: 18, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: .15), borderRadius: BorderRadius.circular(6))),
                  FractionallySizedBox(widthFactor: (row.balance / maxBalance).clamp(0.0, 1.0), child: Container(height: 18, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(6)))),
                ]),
              ),
              const SizedBox(width: 8),
              Text(usd(row.balance), style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
      ],
    );
  }
}

// ── Hipoteca ──

class MortgageScreen extends StatefulWidget {
  const MortgageScreen({super.key});
  @override
  State<MortgageScreen> createState() => _MortgageState();
}

class _MortgageState extends State<MortgageScreen> {
  String price = '150,000', down = '15,000', rate = '${(mortgageSystemAverage * 10000).round() / 100}', years = '30', subsidy = '0', subsidyYears = '7';
  Key _rateKey = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final r = mortgage(price: num(price), downPayment: num(down), annualRate: pct(rate), years: num(years).clamp(1, 40).toDouble(), subsidyPoints: pct(subsidy), subsidyYears: num(subsidyYears));
    final milestones = [for (var i = 0; i < r.yearly.length; i++) if (r.yearly[i].year == 1 || r.yearly[i].year % 5 == 0 || i == r.yearly.length - 1) r.yearly[i]];
    final t = Theme.of(context).textTheme;
    return _ToolScaffold(
      title: 'Hipoteca',
      subtitle: 'Calcula la cuota de un préstamo hipotecario con cuota fija (sistema francés).',
      children: [
        _Num('Precio de la vivienda', price, (v) => setState(() => price = v), prefix: '\$ '),
        _Num('Abono inicial', down, (v) => setState(() => down = v), prefix: '\$ '),
        Row(children: [
          Expanded(child: _Num('Tasa de interés anual', rate, (v) => setState(() => rate = v), suffix: '%')),
          const SizedBox(width: 12),
          Expanded(child: _Num('Plazo (años)', years, (v) => setState(() => years = v))),
        ]),
        KeyedSubtree(
          key: _rateKey,
          child: Wrap(spacing: 8, runSpacing: 0, children: [
            for (final b in mortgageRates) ActionChip(label: Text('${b.bank} ${percentText(b.rate)}'), onPressed: () => setState(() { rate = '${(b.rate * 10000).round() / 100}'; _rateKey = UniqueKey(); })),
            ActionChip(label: Text('Promedio del sistema ${percentText(mortgageSystemAverage)}'), onPressed: () => setState(() { rate = '${(mortgageSystemAverage * 10000).round() / 100}'; _rateKey = UniqueKey(); })),
          ]),
        ),
        Text('Tasas de referencia por banco (no preferencial). ${mortgageRates.first.source}.', style: t.bodySmall),
        _h(context, 'Interés preferencial (opcional)'),
        Row(children: [Expanded(child: _Num('Puntos que descuenta', subsidy, (v) => setState(() => subsidy = v), suffix: 'puntos')), const SizedBox(width: 12), Expanded(child: _Num('Años', subsidyYears, (v) => setState(() => subsidyYears = v)))]),
        Text('Si tu vivienda califica para interés preferencial, ingresa cuántos puntos descuenta y por cuántos años. Los montos y requisitos dependen de la ley vigente: confírmalos con tu banco y el MIVIOT.', style: t.bodySmall),
        const SizedBox(height: 12),
        _Kpi(r.laterPayment == null ? 'Cuota mensual' : 'Cuota con interés preferencial', usd(r.firstPayment), color: Brand.indigo),
        if (r.laterPayment != null) _Kpi('Cuota después del subsidio', usd(r.laterPayment!)),
        _Kpi('Monto del préstamo', usd(r.loan)),
        _Kpi('Intereses totales', usd(r.totalInterest), sub: 'Total pagado: ${usd(r.totalPaid)}'),
        Text('Para que la cuota no pase del 30 % de tus ingresos, necesitarías ganar al menos ${usd(r.firstPayment / 0.3)} al mes.', style: t.bodyMedium),
        _h(context, 'Cómo baja la deuda'),
        _table(context, ['Año', 'Intereses', 'Capital', 'Saldo'], [for (final y in milestones) ['${y.year}', usd(y.interest), usd(y.principal), usd(y.balance)]]),
      ],
    );
  }
}

// ── Tarjeta de crédito ──

class CreditCardScreen extends StatefulWidget {
  const CreditCardScreen({super.key});
  @override
  State<CreditCardScreen> createState() => _CreditCardState();
}

class _CreditCardState extends State<CreditCardScreen> {
  String balance = '2,000', rate = '18.99', minPct = '3', minFloor = '25', fixed = '200';

  String _months(CardPayoff p) => p.never ? 'No terminas nunca' : '${p.months} meses';

  @override
  Widget build(BuildContext context) {
    final b = num(balance), ar = pct(rate);
    final minimum = cardPayoff(balance: b, annualRate: ar, fixedPayment: null, minimumPct: pct(minPct), minimumFloor: num(minFloor));
    final withFixed = cardPayoff(balance: b, annualRate: ar, fixedPayment: num(fixed), minimumPct: pct(minPct), minimumFloor: num(minFloor));
    final t = Theme.of(context).textTheme;
    return _ToolScaffold(
      title: 'Tarjeta de crédito',
      subtitle: 'Compara pagar solo el mínimo contra un pago fijo, con las tasas publicadas por Acodeco.',
      children: [
        _Num('Saldo de la tarjeta', balance, (v) => setState(() => balance = v), prefix: '\$ '),
        _Num('Tasa de interés anual', rate, (v) => setState(() => rate = v), suffix: '%'),
        Wrap(spacing: 8, children: [for (final c in cardRates) ActionChip(label: Text('${c.bank} ${percentText(c.rate)}'), onPressed: () => setState(() => rate = '${(c.rate * 10000).round() / 100}'))]),
        const SizedBox(height: 8),
        Row(children: [Expanded(child: _Num('Pago mínimo (% del saldo)', minPct, (v) => setState(() => minPct = v), suffix: '%')), const SizedBox(width: 12), Expanded(child: _Num('Mínimo, monto mínimo', minFloor, (v) => setState(() => minFloor = v), prefix: '\$ '))]),
        Text('El cálculo del mínimo cambia según el banco: revisa tu estado de cuenta y ajústalo.', style: t.bodySmall),
        const SizedBox(height: 8),
        _Num('Pago fijo mensual', fixed, (v) => setState(() => fixed = v), prefix: '\$ '),
        _Kpi('Pagando solo el mínimo', _months(minimum), sub: 'Pagas ${usd(minimum.totalInterest)} de intereses', color: Brand.expense),
        _Kpi('Pagando ${usd(num(fixed))} al mes', _months(withFixed), sub: 'Pagas ${usd(withFixed.totalInterest)} de intereses', color: Brand.income),
        const _Kpi('Pagando el total cada mes', 'Sin intereses', sub: 'Es la forma de usar la tarjeta a tu favor.'),
        if (!withFixed.never && !minimum.never && minimum.totalInterest > withFixed.totalInterest)
          Text('Con el pago fijo ahorras ${usd(minimum.totalInterest - withFixed.totalInterest)} en intereses y terminas ${minimum.months - withFixed.months} meses antes.', style: t.bodyMedium),
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('Este mes, tu saldo genera unos ${usd(b * ar / 12)} de intereses.', style: t.bodyMedium)),
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('Fuente: ${cardRates.first.source}.', style: t.bodySmall)),
      ],
    );
  }
}

// ── Tarjeta de débito ──

class _DebitRow {
  _DebitRow(this.name, {this.otherAtm = '2', this.rate = '0.5'});
  String name, otherAtm, rate;
  String annualFees = '0', otherAtmFee = '1.50', teller = '0', tellerFee = '2';
}

class DebitCardScreen extends StatefulWidget {
  const DebitCardScreen({super.key});
  @override
  State<DebitCardScreen> createState() => _DebitState();
}

class _DebitState extends State<DebitCardScreen> {
  String avg = '1,000', amount = '600', cashback = '1', cardRate = '18.99', months = '6';
  final accounts = [_DebitRow('Banco A'), _DebitRow('Banco B', otherAtm: '0', rate: '0.75')];

  @override
  Widget build(BuildContext context) {
    final costs = [for (final a in accounts) debitAnnualCost(annualFees: num(a.annualFees), otherAtmPerMonth: num(a.otherAtm), otherAtmFee: num(a.otherAtmFee), extraTellerPerMonth: num(a.teller), tellerFee: num(a.tellerFee), annualRate: pct(a.rate), averageBalance: num(avg))];
    var best = 0;
    for (var i = 0; i < costs.length; i++) {
      if (costs[i].net < costs[best].net) best = i;
    }
    final opts = debitVsCredit(amount: num(amount), cashbackPct: pct(cashback), annualRate: pct(cardRate), months: num(months).round().clamp(2, 1200));
    const names = {'debit': 'Con débito', 'creditFull': 'Con crédito, pagando el total', 'creditFinanced': 'Con crédito, financiada'};
    final t = Theme.of(context).textTheme;
    String hint(PurchaseOption o) => switch (o.key) {
          'debit' => 'Sin costo extra y sin deuda.',
          'creditFull' => 'Ganas ${usd(o.cashback)} de cashback y no pagas intereses.',
          _ => 'Pagas ${usd(o.interest)} de intereses y ganas ${usd(o.cashback)} de cashback.',
        };
    return _ToolScaffold(
      title: 'Tarjeta de débito',
      subtitle: 'Compara el costo anual de cuentas con tarjeta de débito, y decide con qué tarjeta pagar una compra.',
      children: [
        _h(context, 'Costo anual de tu cuenta'),
        Text('En Panamá, las cuentas de ahorro no pueden cobrar manejo de cuenta, saldo mínimo ni inactividad (salvo cuentas de planilla). Revisa los demás cargos en el tarifario de tu banco.', style: t.bodySmall),
        const SizedBox(height: 12),
        _Num('Saldo promedio en la cuenta', avg, (v) => setState(() => avg = v), prefix: '\$ '),
        for (var i = 0; i < accounts.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: i == best ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant, width: i == best ? 2 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Num('Cuenta', accounts[i].name, (v) => setState(() => accounts[i].name = v)),
              _Num('Cargos fijos al año', accounts[i].annualFees, (v) => setState(() => accounts[i].annualFees = v), prefix: '\$ '),
              Row(children: [Expanded(child: _Num('Retiros en otros cajeros (mes)', accounts[i].otherAtm, (v) => setState(() => accounts[i].otherAtm = v))), const SizedBox(width: 12), Expanded(child: _Num('Costo por retiro', accounts[i].otherAtmFee, (v) => setState(() => accounts[i].otherAtmFee = v), prefix: '\$ '))]),
              Row(children: [Expanded(child: _Num('Retiros en ventanilla con cargo (mes)', accounts[i].teller, (v) => setState(() => accounts[i].teller = v))), const SizedBox(width: 12), Expanded(child: _Num('Costo por retiro', accounts[i].tellerFee, (v) => setState(() => accounts[i].tellerFee = v), prefix: '\$ '))]),
              _Num('Tasa que paga la cuenta', accounts[i].rate, (v) => setState(() => accounts[i].rate = v), suffix: '%'),
              Text('${usd(costs[i].net)} al año (neto)${i == best && accounts.length > 1 ? '  ·  la más barata' : ''}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: i == best ? Brand.income : null)),
              Text('Cargos ${usd(costs[i].fees)} − intereses ganados ${usd(costs[i].interestEarned)}', style: t.bodySmall),
            ]),
          ),
        Text('Los valores iniciales son de ejemplo: cámbialos con los del tarifario de cada banco.', style: t.bodySmall),
        _h(context, '¿Débito o crédito para esta compra?'),
        _Num('Monto de la compra', amount, (v) => setState(() => amount = v), prefix: '\$ '),
        Row(children: [Expanded(child: _Num('Cashback o puntos', cashback, (v) => setState(() => cashback = v), suffix: '%')), const SizedBox(width: 12), Expanded(child: _Num('Tasa de la tarjeta', cardRate, (v) => setState(() => cardRate = v), suffix: '%'))]),
        _Num('Meses en que la pagarías si la financias', months, (v) => setState(() => months = v)),
        for (final o in opts) _Kpi(names[o.key]!, o.netCost == 0 ? usd(0) : (o.netCost < 0 ? 'Ahorras ${usd(-o.netCost)}' : 'Te cuesta ${usd(o.netCost)}'), sub: hint(o), color: o.netCost < 0 ? Brand.income : (o.netCost > 0 ? Brand.expense : null)),
        Text('Negativo = ahorras; positivo = te cuesta. La tarjeta de crédito conviene solo si pagas el total antes del vencimiento.', style: t.bodySmall),
      ],
    );
  }
}
