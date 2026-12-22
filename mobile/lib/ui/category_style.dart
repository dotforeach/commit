import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

/// La web guarda el nombre del ícono de Material Symbols; acá se traduce a `Icons`.
const Map<String, IconData> _icons = {
  'payments': Icons.payments_outlined,
  'redeem': Icons.redeem,
  'work': Icons.work_outline,
  'add_card': Icons.add_card,
  'home': Icons.home_outlined,
  'bolt': Icons.bolt,
  'shopping_cart': Icons.shopping_cart_outlined,
  'directions_bus': Icons.directions_bus_outlined,
  'medical_services': Icons.medical_services_outlined,
  'school': Icons.school_outlined,
  'shield': Icons.shield_outlined,
  'account_balance': Icons.account_balance_outlined,
  'restaurant': Icons.restaurant,
  'theaters': Icons.theaters_outlined,
  'subscriptions': Icons.subscriptions_outlined,
  'checkroom': Icons.checkroom,
  'flight': Icons.flight,
  'featured_seasonal_and_gifts': Icons.card_giftcard,
  'more_horiz': Icons.more_horiz,
  'savings': Icons.savings_outlined,
  'credit_card_off': Icons.credit_card_off_outlined,
  'trending_up': Icons.trending_up,
  'credit_card': Icons.credit_card,
  'account_balance_wallet': Icons.account_balance_wallet_outlined,
  'request_quote': Icons.request_quote_outlined,
  'category': Icons.category_outlined,
  'directions_car': Icons.directions_car_outlined,
  'pets': Icons.pets,
  'fitness_center': Icons.fitness_center,
  'phone_android': Icons.phone_android,
  'wifi': Icons.wifi,
  'local_gas_station': Icons.local_gas_station_outlined,
  'child_care': Icons.child_care,
  'volunteer_activism': Icons.volunteer_activism_outlined,
};

IconData categoryIcon(Category? c) => (c?.icon != null ? _icons[c!.icon] : null) ?? (c?.isIncome == true ? Icons.south_west : Icons.category_outlined);

Color? parseHex(String? hex) {
  if (hex == null) return null;
  final h = hex.replaceFirst('#', '');
  if (h.length != 6) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

Color categoryColor(Category? c, Color fallback) => parseHex(c?.color) ?? fallback;

IconData accountIcon(AccountType t) => switch (t) {
      AccountType.cash => Icons.payments_outlined,
      AccountType.checking => Icons.account_balance_outlined,
      AccountType.savings => Icons.savings_outlined,
      AccountType.digitalWallet => Icons.account_balance_wallet_outlined,
      AccountType.creditCard => Icons.credit_card,
      AccountType.investment => Icons.trending_up,
      AccountType.loan => Icons.request_quote_outlined,
      AccountType.other => Icons.category_outlined,
    };

String accountTypeLabel(AccountType t) => switch (t) {
      AccountType.cash => 'Efectivo',
      AccountType.checking => 'Cuenta corriente',
      AccountType.savings => 'Cuenta de ahorros',
      AccountType.digitalWallet => 'Billetera digital',
      AccountType.creditCard => 'Tarjeta de crédito',
      AccountType.investment => 'Inversión',
      AccountType.loan => 'Préstamo',
      AccountType.other => 'Otra',
    };
