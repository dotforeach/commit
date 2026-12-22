import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';

Color get _neutral => Brand.neutralPill;

Color surfaceTint(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? const Color(0xFF1E1E28) : _neutral;

/// Título grande centrado de las pantallas internas ("Finance plan", "Settings"), con flecha atrás.
class ScreenScaffold extends StatelessWidget {
  const ScreenScaffold({super.key, required this.title, required this.children, this.floating, this.onRefresh, this.padding});
  final String title;
  final List<Widget> children;
  final Widget? floating;
  final Future<void> Function()? onRefresh;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding ?? const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 28),
          child: Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w600)),
        ),
        ...children,
      ],
    );
    return Scaffold(
      appBar: AppBar(leading: Navigator.of(context).canPop() ? const BackButton() : null),
      floatingActionButton: floating,
      body: SafeArea(top: false, child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list)),
    );
  }
}

enum PillKind { income, expense, neutral }

/// Etiqueta arriba y píldora con el monto abajo (Ingresos / Gastos / Disponible).
class AmountPill extends StatelessWidget {
  const AmountPill({super.key, required this.label, required this.value, required this.kind, this.compact = false});
  final String label;
  final String value;
  final PillKind kind;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (bg, fg) = switch (kind) {
      PillKind.income => (Brand.income, Colors.white),
      PillKind.expense => (Brand.expense, Colors.white),
      PillKind.neutral => (dark ? const Color(0xFF2A2A36) : Brand.neutralPill, Theme.of(context).colorScheme.onSurface),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: t.bodyMedium),
        const SizedBox(height: 8),
        Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18, vertical: compact ? 10 : 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(40)),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: t.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w500))),
        ),
      ],
    );
  }
}

/// Botón circular gris con ícono (ordenar, agregar).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.onPressed, this.tooltip});
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Material(
        color: surfaceTint(context),
        shape: const CircleBorder(),
        child: IconButton(icon: Icon(icon), tooltip: tooltip, onPressed: onPressed, color: Theme.of(context).colorScheme.primary),
      );
}

/// Encabezado de sección con acciones a la derecha ("Ingresos  [≡] [+]").
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Row(
          children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600))),
            for (final a in actions) ...[a, const SizedBox(width: 8)],
          ],
        ),
      );
}

/// Fila con barra de color a la izquierda, ícono, nombre y monto a la derecha.
class EntryRow extends StatelessWidget {
  const EntryRow({super.key, required this.title, required this.amount, required this.color, required this.icon, this.amountColor, this.subtitle, this.onTap, this.onLongPress});
  final String title;
  final String? subtitle;
  final String amount;
  final Color color;
  final IconData icon;
  final Color? amountColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(width: 6, height: 34, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 18),
            Icon(icon, size: 30),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: t.bodySmall?.color?.withValues(alpha: .6))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(amount, style: t.titleMedium?.copyWith(color: amountColor, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta redondeada gris claro de la pantalla de inicio.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(20)});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1A1A22) : const Color(0xFFF5F5F9);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(borderRadius: BorderRadius.circular(28), onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Accesos directos cuadrados índigo con etiqueta debajo.
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(color: Brand.indigo, borderRadius: BorderRadius.circular(26), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 4))]),
            child: Icon(icon, color: Colors.white, size: 34),
          ),
          const SizedBox(height: 10),
          Text(label, style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class EmptyBox extends StatelessWidget {
  const EmptyBox(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        decoration: BoxDecoration(color: surfaceTint(context).withValues(alpha: .6), borderRadius: BorderRadius.circular(24)),
        child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
      );
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(error.toString(), textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      );
}

extension AsyncUi<T> on AsyncValue<T> {
  /// Cargando, error (con reintento) o contenido. Conserva el dato previo mientras recarga.
  Widget view({required Widget Function(T data) data, VoidCallback? retry}) => when(
        data: data,
        loading: () => const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => ErrorBox(e, onRetry: retry),
      );
}
