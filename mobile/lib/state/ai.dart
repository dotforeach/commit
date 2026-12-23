import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../data/ai/ai_chat.dart';
import '../data/ai/ai_settings.dart';
import '../data/ai/drafts.dart';
import '../data/ai/finance_tools.dart';
import '../data/models.dart';
import '../data/period.dart';
import 'data.dart';
import 'session.dart';

final aiStoreProvider = Provider<AiStore>((ref) => AiStore());

/// Cliente HTTP propio para los proveedores de IA (sin las credenciales de Commit).
final aiHttpProvider = Provider<Dio>((ref) => Dio(BaseOptions(connectTimeout: const Duration(seconds: 30), receiveTimeout: const Duration(minutes: 5))));

class AiSettingsNotifier extends AsyncNotifier<AiSettings> {
  @override
  Future<AiSettings> build() async {
    final userId = ref.watch(sessionProvider.select((s) => s.me?.user.id));
    return userId == null ? const AiSettings() : ref.read(aiStoreProvider).read(userId);
  }

  Future<void> save(AiSettings s) async {
    final userId = ref.read(sessionProvider).me?.user.id;
    if (userId == null) return;
    await ref.read(aiStoreProvider).write(userId, s);
    state = AsyncData(s);
  }

  /// Borra claves, modelos y la aceptación del aviso.
  Future<void> disable() async {
    final userId = ref.read(sessionProvider).me?.user.id;
    if (userId == null) return;
    await ref.read(aiStoreProvider).forget(userId);
    state = const AsyncData(AiSettings());
  }
}

final aiSettingsProvider = AsyncNotifierProvider<AiSettingsNotifier, AiSettings>(AiSettingsNotifier.new);

class ChatMessage {
  const ChatMessage(this.text, {this.mine = false, this.error = false, this.image, this.drafts = const []});
  final String text;
  final bool mine;
  final bool error;
  final ChatImage? image;
  final List<AiDraft> drafts;
}

class ChatState {
  const ChatState({this.messages = const [], this.busy = false});
  final List<ChatMessage> messages;
  final bool busy;
}

/// La conversación vive solo en memoria: se borra al bloquear, cambiar de hogar o de configuración.
class ChatNotifier extends Notifier<ChatState> {
  AiChat? _chat;
  int _epoch = 0;
  int _draftId = 0;

  /// Fotos por propuesta, para adjuntarlas al guardar.
  final _photos = <int, ChatImage>{};

  /// Lo que pasó con las propuestas, para contárselo al modelo en la siguiente pregunta.
  final _events = <String>[];

  @override
  ChatState build() {
    ref.watch(repositoryProvider);
    ref.watch(aiSettingsProvider);
    _clear();
    return const ChatState();
  }

  void _clear() {
    _chat = null;
    _epoch++;
    _photos.clear();
    _events.clear();
  }

  void reset() {
    _clear();
    state = const ChatState();
  }

  Future<void> send(String question, {ChatImage? image}) async {
    final q = question.trim().isEmpty && image != null ? 'Registra este comprobante.' : question.trim();
    final settings = ref.read(aiSettingsProvider).value;
    final repo = ref.read(repositoryProvider);
    if (q.isEmpty || state.busy || settings == null || !settings.ready || repo == null) return;
    final epoch = _epoch;
    state = ChatState(messages: [...state.messages, ChatMessage(q, mine: true, image: image)], busy: true);
    final canWrite = repo.household.canWrite;
    final chat = _chat ??= AiChat.of(settings, dio: ref.read(aiHttpProvider), today: todayIso(), canWrite: canWrite);
    final drafts = <AiDraft>[];
    ChatMessage answer;
    try {
      final data = await _load();
      if (epoch != _epoch) return; // se bloqueó o se reinició mientras cargaba
      final note = _events.isEmpty ? '' : '[Nota de la app: ${_events.join(' ')}]\n';
      final text = await chat.ask('$note$q', (name, input) {
        if (!canWrite || !proposalTools.any((t) => t.name == name)) return data.run(name, input);
        drafts.add(buildDraft(++_draftId, name, input, data));
        return 'Propuesta mostrada a la persona. Todavía NO está guardada: pídele que la revise y toque Guardar.';
      }, image: image);
      _events.clear();
      answer = ChatMessage(text, drafts: drafts);
    } on AiException catch (e) {
      answer = ChatMessage(e.message, error: true);
    } catch (_) {
      answer = const ChatMessage('No se pudieron leer tus datos. Inténtalo de nuevo.', error: true);
    }
    if (epoch != _epoch) return;
    if (answer.drafts.isNotEmpty) {
      // Una propuesta nueva suele corregir la anterior: se retira para no guardar dos veces.
      for (final d in _allDrafts.where((d) => d.status == DraftStatus.pending).toList()) {
        update(d.copyWith(status: DraftStatus.discarded));
      }
      if (image != null) {
        for (final d in answer.drafts) {
          _photos[d.id] = image;
        }
      }
    }
    state = ChatState(messages: [...state.messages, answer]);
  }

  Iterable<AiDraft> get _allDrafts => state.messages.expand((m) => m.drafts);
  AiDraft? _draft(int id) => _allDrafts.where((d) => d.id == id).firstOrNull;

  void update(AiDraft draft) {
    state = ChatState(busy: state.busy, messages: [
      for (final m in state.messages)
        m.drafts.any((d) => d.id == draft.id)
            ? ChatMessage(m.text, mine: m.mine, error: m.error, image: m.image, drafts: [for (final d in m.drafts) d.id == draft.id ? draft : d])
            : m,
    ]);
  }

  void discard(int id) {
    final d = _draft(id);
    if (d == null || d.status != DraftStatus.pending) return;
    update(d.copyWith(status: DraftStatus.discarded));
    _events.add('La persona descartó la propuesta de ${d.kind.label.toLowerCase()} "${d.description}".');
  }

  /// Único camino que escribe: se llama desde el botón Guardar.
  Future<void> confirm(int id) async {
    final d = _draft(id);
    final repo = ref.read(repositoryProvider);
    if (d == null || d.status != DraftStatus.pending || repo == null || !repo.household.canWrite) return;
    final epoch = _epoch;
    final photo = _photos[id];
    update(d.copyWith(status: DraftStatus.saving));
    String? transactionId, debtId;
    try {
      if (d.kind == DraftKind.debt) {
        debtId = await repo.createDebt(
          DebtDraft(name: d.description, kind: d.debtKind, currency: d.currency, originalAmount: d.amount, startDate: d.date, lender: d.lender, rateType: 'NONE'),
          receivedIn: d.accountId,
        );
      } else {
        final type = d.kind == DraftKind.income ? TxType.income : TxType.expense;
        transactionId = (await repo.createTransaction(type: type, accountId: d.accountId!, categoryId: d.categoryId, date: d.date, amount: d.amount, description: d.description)).id;
      }
    } catch (e) {
      if (epoch != _epoch) return;
      final reason = e is ApiException ? e.message : 'No se pudo guardar.';
      update(d.copyWith(note: '$reason Revisa que no se haya guardado antes de reintentar.'));
      return;
    }
    String? warning;
    if (photo != null) {
      try {
        final ext = photo.mime.split('/').last;
        await repo.addAttachment(transactionId: transactionId, debtId: debtId, name: 'comprobante-${d.date}.$ext', mime: photo.mime, bytes: photo.bytes);
      } catch (_) {
        warning = 'Se guardó, pero no se pudo adjuntar la foto.';
      }
    }
    if (epoch != _epoch) return;
    ref.invalidate(transactionsProvider);
    ref.invalidate(debtsProvider);
    ref.invalidate(attachmentsProvider);
    _events.add('La persona guardó: ${d.kind.label.toLowerCase()} "${d.description}" por ${d.amount} ${d.currency} con fecha ${d.date}.');
    update(d.copyWith(status: DraftStatus.saved, note: warning));
  }

  /// Usa lo que la app ya tiene en memoria y pide solo lo que falte.
  Future<FinanceData> _load() async {
    final repo = ref.read(repositoryProvider)!;
    Future<T> need<T>(AsyncValue<T> cached, Future<T> Function() fetch) async => cached.hasValue && !cached.hasError && !cached.isLoading ? cached.requireValue : await fetch();
    Future<T?> optional<T>(AsyncValue<T> cached, Future<T> Function() fetch) async {
      try {
        return await need(cached, fetch);
      } catch (_) {
        return null;
      }
    }

    final accounts = need(ref.read(accountsProvider), repo.accounts);
    final categories = need(ref.read(categoriesProvider), repo.categories);
    final transactions = need(ref.read(transactionsProvider), repo.transactions);
    final converter = need(ref.read(converterProvider), repo.converter);
    final budgets = optional(ref.read(budgetsProvider), repo.budgets);
    final debts = optional(ref.read(debtsProvider), repo.debts);
    final goals = optional(ref.read(goalsProvider), repo.goals);
    final recurring = optional(ref.read(recurringProvider), repo.recurringRules);
    final deposits = optional(ref.read(depositsProvider), repo.deposits);
    final investments = optional(ref.read(investmentsProvider), repo.investments);
    final plans = optional(ref.read(installmentPlansProvider), repo.installmentPlans);
    // Se esperan juntas para que un fallo no quede sin atender.
    await Future.wait<Object?>([accounts, categories, transactions, converter, budgets, debts, goals, recurring, deposits, investments, plans]);
    return FinanceData(
      baseCurrency: repo.baseCurrency,
      today: todayIso(),
      accounts: await accounts,
      categories: await categories,
      transactions: await transactions,
      converter: await converter,
      budgets: await budgets,
      debts: await debts,
      goals: await goals,
      recurring: await recurring,
      deposits: await deposits,
      investments: await investments,
      installmentPlans: await plans,
    );
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(ChatNotifier.new);
