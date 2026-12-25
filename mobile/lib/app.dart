import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/theme/app_theme.dart';
import 'features/accounts/accounts_screen.dart';
import 'features/ai/ai_history_screen.dart';
import 'features/ai/ai_chat_screen.dart';
import 'features/ai/ai_settings_screen.dart';
import 'features/ai/ai_usage_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/settings/edit_profile_screen.dart';
import 'features/auth/phrase_screen.dart';
import 'features/auth/recover_screen.dart';
import 'features/auth/register_screen.dart';
import 'features/auth/unlock_screen.dart';
import 'features/budget/budget_screen.dart';
import 'features/debts/debts_screen.dart';
import 'features/home/home_screen.dart';
import 'features/notifications/notifications_screen.dart';
import 'features/cards/card_screen.dart';
import 'features/investments/investments_screen.dart';
import 'features/household/household_screen.dart';
import 'features/messages/messages_screen.dart';
import 'features/plan/plan_screen.dart';
import 'features/business/business_screen.dart';
import 'features/learn/learn_screen.dart';
import 'features/rates/rates_screen.dart';
import 'features/tools/tools_screen.dart';
import 'features/receipts/receipts_screen.dart';
import 'features/recurring/recurring_screen.dart';
import 'features/progress/progress_screen.dart';
import 'features/savings/savings_screen.dart';
import 'features/settings/profile_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/transactions/transactions_screen.dart';
import 'state/session.dart';
import 'state/settings.dart';

/// Ancho máximo del contenido. En una tablet en horizontal usa casi toda la pantalla (96 %);
/// en el resto se centra en una columna legible.
double contentMaxWidth(Size screen) => screen.shortestSide >= 600 && screen.width > screen.height ? screen.width * .96 : 720;

final routerProvider = Provider<GoRouter>((ref) {
  final status = ValueNotifier<SessionStatus>(ref.read(sessionProvider).status);
  ref.listen(sessionProvider, (_, next) => status.value = next.status);
  ref.onDispose(status.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: status,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      return switch (status.value) {
        SessionStatus.booting => loc == '/splash' ? null : '/splash',
        SessionStatus.signedOut => (loc == '/login' || loc == '/registro') ? null : '/login',
        SessionStatus.locked => (loc == '/unlock' || loc == '/recuperar') ? null : '/unlock',
        SessionStatus.unlocked => (loc == '/splash' || loc == '/login' || loc == '/unlock' || loc == '/registro' || loc == '/recuperar') ? '/' : null,
      };
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _Splash()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/registro', builder: (_, _) => const RegisterScreen()),
      GoRoute(path: '/recuperar', builder: (_, _) => const RecoverScreen()),
      GoRoute(path: '/unlock', builder: (_, _) => const UnlockScreen()),
      GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
      GoRoute(path: '/plan', builder: (_, _) => const PlanScreen()),
      GoRoute(path: '/movimientos', builder: (_, _) => const TransactionsScreen()),
      GoRoute(path: '/cuentas', builder: (_, _) => const AccountsScreen()),
      GoRoute(path: '/presupuesto', builder: (_, _) => const BudgetScreen()),
      GoRoute(path: '/deudas', builder: (_, _) => const DebtsScreen()),
      GoRoute(path: '/ahorro', builder: (_, _) => const SavingsScreen()),
      GoRoute(path: '/perfil', builder: (_, _) => const ProfileScreen()),
      GoRoute(path: '/perfil/editar', builder: (_, _) => const EditProfileScreen()),
      GoRoute(path: '/tarjeta/:id', builder: (_, state) => CardScreen(accountId: state.pathParameters['id']!)),
      GoRoute(path: '/inversiones', builder: (_, _) => const InvestmentsScreen()),
      GoRoute(path: '/mensajes', builder: (_, _) => const MessagesScreen()),
      GoRoute(path: '/chat/:id', builder: (_, state) => ChatScreen(conversation: state.pathParameters['id']!)),
      GoRoute(path: '/cotizaciones', builder: (_, _) => const RatesScreen()),
      GoRoute(path: '/comprobantes', builder: (_, _) => const ReceiptsScreen()),
      GoRoute(path: '/aprende', builder: (_, _) => const LearnScreen()),
      GoRoute(path: '/aprende/:slug', builder: (_, state) => ArticleScreen(slug: state.pathParameters['slug']!)),
      GoRoute(path: '/negocio', builder: (_, _) => const BusinessScreen()),
      GoRoute(path: '/herramientas', builder: (_, _) => const ToolsScreen()),
      GoRoute(path: '/herramientas/impuestos', builder: (_, _) => const TaxScreen()),
      GoRoute(path: '/herramientas/interes-compuesto', builder: (_, _) => const CompoundScreen()),
      GoRoute(path: '/herramientas/hipoteca', builder: (_, _) => const MortgageScreen()),
      GoRoute(path: '/herramientas/tarjeta-de-credito', builder: (_, _) => const CreditCardScreen()),
      GoRoute(path: '/herramientas/tarjeta-de-debito', builder: (_, _) => const DebitCardScreen()),
      GoRoute(path: '/frase', builder: (_, _) => const PhraseScreen()),
      GoRoute(path: '/hogar', builder: (_, _) => const HouseholdScreen()),
      GoRoute(path: '/recurrentes', builder: (_, _) => const RecurringScreen()),
      GoRoute(path: '/progreso', builder: (_, _) => const ProgressScreen()),
      GoRoute(path: '/notificaciones', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/asistente', builder: (_, _) => const AiChatScreen()),
      GoRoute(path: '/asistente/configurar', builder: (_, _) => const AiSettingsScreen()),
      GoRoute(path: '/asistente/historial', builder: (_, _) => const AiHistoryScreen()),
      GoRoute(path: '/asistente/consumo', builder: (_, _) => const AiUsageScreen()),
      GoRoute(path: '/ajustes', builder: (_, _) => const SettingsScreen()),
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('🐷', style: TextStyle(fontSize: 64)), SizedBox(height: 24), CircularProgressIndicator()])),
      );
}

/// Raíz: tema, rutas y bloqueo automático al salir de la app.
class CommitApp extends ConsumerStatefulWidget {
  const CommitApp({super.key});
  @override
  ConsumerState<CommitApp> createState() => _CommitAppState();
}

class _CommitAppState extends ConsumerState<CommitApp> with WidgetsBindingObserver {
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() => ref.read(sessionProvider.notifier).bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final limit = ref.read(settingsProvider).autoLockSeconds;
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _leftAt != null) {
      final away = DateTime.now().difference(_leftAt!).inSeconds;
      _leftAt = null;
      if (limit >= 0 && away >= limit) ref.read(sessionProvider.notifier).lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return MaterialApp.router(
      title: 'Commit',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: settings.themeMode,
      routerConfig: ref.watch(routerProvider),
      // Pantallas anchas: el ancho del contenido lo decide contentMaxWidth (hojas y diálogos incluidos).
      builder: (context, child) {
        // Tamaño de texto elegido en Ajustes, sobre el tamaño de fuente del sistema.
        final media = MediaQuery.of(context);
        final system = media.textScaler.scale(14) / 14;
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(system * settings.fontScale)),
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: contentMaxWidth(media.size)), child: child)),
          ),
        );
      },
      locale: const Locale('es', 'PA'),
      supportedLocales: const [Locale('es', 'PA'), Locale('es')],
      localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, GlobalWidgetsLocalizations.delegate],
    );
  }
}
