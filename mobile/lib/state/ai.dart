import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../data/ai/ai_chat.dart';
import '../data/ai/ai_settings.dart';
import '../data/ai/drafts.dart';
import '../data/ai/finance_tools.dart';
import '../data/ai/usage.dart';
import '../data/business.dart';
import '../data/models.dart';
import '../data/period.dart';
import '../core/money/decimal.dart';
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
    await ref.read(aiUsageStoreProvider).forget(userId);
    ref.invalidate(aiUsageProvider);
    state = const AsyncData(AiSettings());
  }
}

final aiSettingsProvider = AsyncNotifierProvider<AiSettingsNotifier, AiSettings>(AiSettingsNotifier.new);

final aiUsageStoreProvider = Provider<AiUsageStore>((ref) => AiUsageStore());

/// Historial de consumo de la cuenta (lo más reciente primero).
class AiUsageNotifier extends AsyncNotifier<List<AiUsageEntry>> {
  @override
  Future<List<AiUsageEntry>> build() async {
    final userId = ref.watch(sessionProvider.select((s) => s.me?.user.id));
    return userId == null ? const [] : ref.read(aiUsageStoreProvider).read(userId);
  }

  Future<void> add(String userId, AiUsageEntry entry) async {
    // Si ya se cerró la sesión, no se vuelve a escribir lo que se acaba de borrar.
    if (ref.read(sessionProvider).me?.user.id != userId) return;
    state = AsyncData(await ref.read(aiUsageStoreProvider).add(userId, entry));
  }

  Future<void> clear() async {
    final userId = ref.read(sessionProvider).me?.user.id;
    if (userId == null) return;
    await ref.read(aiUsageStoreProvider).forget(userId);
    state = const AsyncData([]);
  }
}

final aiUsageProvider = AsyncNotifierProvider<AiUsageNotifier, List<AiUsageEntry>>(AiUsageNotifier.new);

class ChatMessage {
  const ChatMessage(this.text, {this.mine = false, this.error = false, this.image, this.drafts = const [], this.usage});

  /// Lo que costó esta respuesta.
  final AiUsageEntry? usage;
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
    final userId = ref.read(sessionProvider).me?.user.id;
    AiUsageEntry? usage;
    var asked = false;
    ChatMessage answer;
    try {
      final data = await _load(business: settings.business);
      if (epoch != _epoch) return; // se bloqueó o se reinició mientras cargaba
      final note = _events.isEmpty ? '' : '[Nota de la app: ${_events.join(' ')}]\n';
      chat.rounds.clear();
      asked = true;
      final text = await chat.ask('$note$q', (name, input) {
        if (!canWrite || !name.startsWith('propose_') || !chat.tools.any((t) => t.name == name)) return data.run(name, input);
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
    // Se anota aunque la conversación se haya borrado: los tokens ya se gastaron.
    if (asked && userId != null && chat.rounds.isNotEmpty) {
      usage = AiUsageEntry(
        at: DateTime.now().toIso8601String(),
        question: q.length > 160 ? '${q.substring(0, 160)}…' : q,
        model: chat.model,
        rounds: List.of(chat.rounds),
        failed: answer.error,
        photo: image != null,
      );
      try {
        await ref.read(aiUsageProvider.notifier).add(userId, usage);
      } catch (_) {
        // Si no se pudo guardar el historial, la respuesta se muestra igual.
      }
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
    state = ChatState(messages: [...state.messages, ChatMessage(answer.text, error: answer.error, drafts: answer.drafts, usage: usage)]);
  }

  Iterable<AiDraft> get _allDrafts => state.messages.expand((m) => m.drafts);
  AiDraft? _draft(int id) => _allDrafts.where((d) => d.id == id).firstOrNull;

  void update(AiDraft draft) {
    state = ChatState(busy: state.busy, messages: [
      for (final m in state.messages)
        m.drafts.any((d) => d.id == draft.id)
            ? ChatMessage(m.text, mine: m.mine, error: m.error, image: m.image, usage: m.usage, drafts: [for (final d in m.drafts) d.id == draft.id ? draft : d])
            : m,
    ]);
  }

  void discard(int id) {
    final d = _draft(id);
    if (d == null || d.status != DraftStatus.pending) return;
    update(d.copyWith(status: DraftStatus.discarded));
    _events.add('La persona descartó la propuesta de ${d.kind.label.toLowerCase()} "${d.description}".');
  }

  /// La propuesta se guardó desde el editor completo (documentos de Negocio).
  void markSaved(int id) {
    final d = _draft(id);
    if (d == null || d.status != DraftStatus.pending) return;
    _events.add('La persona guardó el borrador de ${d.kind.label.toLowerCase()} para "${d.description}" (pudo cambiarlo antes).');
    update(d.copyWith(status: DraftStatus.saved));
  }

  /// Junto con [markSaved], el único camino que escribe: se llama desde el botón Guardar.
  Future<void> confirm(int id) async {
    final d = _draft(id);
    final repo = ref.read(repositoryProvider);
    if (d == null || d.status != DraftStatus.pending || repo == null || !repo.household.canWrite) return;
    final epoch = _epoch;
    final photo = _photos[id];
    update(d.copyWith(status: DraftStatus.saving));
    String? transactionId, debtId;
    try {
      switch (d.kind) {
        case DraftKind.debt:
          debtId = await repo.createDebt(
            DebtDraft(name: d.description, kind: d.debtKind, currency: d.currency, originalAmount: d.amount, startDate: d.date, lender: d.lender, rateType: 'NONE'),
            receivedIn: d.accountId,
          );
        case DraftKind.expense || DraftKind.income:
          final type = d.kind == DraftKind.income ? TxType.income : TxType.expense;
          transactionId = (await repo.createTransaction(type: type, accountId: d.accountId!, categoryId: d.categoryId, date: d.date, amount: d.amount, description: d.description)).id;
        case DraftKind.transfer:
          transactionId = await repo.createTransfer(fromAccountId: d.accountId!, toAccountId: d.toAccountId!, date: d.date, amountOut: d.amount, amountIn: d.amountIn!, description: d.description);
        case DraftKind.debtPayment:
          // Se lee de nuevo: el saldo y la revisión pueden haber cambiado desde la propuesta.
          final debt = (await repo.debts()).where((x) => x.id == d.debtId).firstOrNull;
          if (debt == null) throw const AiException('Esa deuda ya no existe.');
          final category = (await repo.categories()).where((c) => c.systemKey == 'debt.payments').firstOrNull;
          transactionId = await repo.addDebtPayment(
            debt,
            date: d.date,
            accountId: d.accountId!,
            categoryId: category?.id,
            amount: d.amount,
            principalPart: d.interest == null ? null : subDecimals(d.amount, d.interest!),
            interestPart: d.interest,
            description: 'Pago de ${debt.name}',
          );
        case DraftKind.quote || DraftKind.invoice:
          if (ref.read(aiSettingsProvider).value?.business != true) throw const AiException('Los documentos de Negocio están bloqueados.');
          final biz = await repo.business();
          final issuer = biz.issuer;
          if (!biz.entitled || issuer == null) throw const AiException('Necesitas el perfil del negocio y el plan Emprendedor vigente.');
          final doc = d.doc!;
          final client = biz.clients.where((c) => c.id == doc.clientId).firstOrNull;
          await repo.saveDocument(
            kind: d.kind == DraftKind.quote ? 'QUOTE' : 'INVOICE',
            clientId: client?.id,
            issueDate: d.date,
            dueDate: doc.dueDate,
            currency: d.currency,
            payload: docPayload(issuer: issuer, client: client ?? Party(name: doc.clientName), items: doc.items, notes: doc.notes, terms: doc.terms),
          );
      }
    } catch (e) {
      if (epoch != _epoch) return;
      final reason = switch (e) {
        ApiException() => e.message,
        AiException() => e.message,
        _ => 'No se pudo guardar.',
      };
      update(d.copyWith(note: '$reason Revisa que no se haya guardado antes de reintentar.'));
      return;
    }
    String? warning;
    // Los documentos de Negocio no llevan adjuntos.
    if (photo != null && !d.kind.isDocument) {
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
    if (d.kind.isDocument) ref.invalidate(businessProvider);
    _events.add('La persona guardó: ${d.kind.label.toLowerCase()} "${d.description}" por ${d.amount} ${d.currency} con fecha ${d.date}.');
    update(d.copyWith(status: DraftStatus.saved, note: warning));
  }

  /// Usa lo que la app ya tiene en memoria y pide solo lo que falte.
  Future<FinanceData> _load({required bool business}) async {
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
    final biz = business ? optional(ref.read(businessProvider), repo.business) : Future<Business?>.value();
    // Se esperan juntas para que un fallo no quede sin atender.
    await Future.wait<Object?>([accounts, categories, transactions, converter, budgets, debts, goals, recurring, deposits, investments, plans, biz]);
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
      allowBusiness: business,
      business: await biz,
    );
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(ChatNotifier.new);
