// Automatic help, with the same rules as the iPhone app: periodic movements (`RecurringMovementService`),
// category rules (`CategoryRuleService`), own-transfer pairing (`PersonalBankingImporter.ownTransferPairs`)
// and Don Bigotes' notes (`CompanionView`). Everything returns operations for the shared queue.
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'bank_activity.dart';
import 'commitments.dart' show commitmentFor, commitments;
import 'banking.dart' show referenceSeconds;
import 'edits.dart';
import 'contributions.dart' show contributionPeriod;
import 'models.dart';
import 'presentation.dart' show money;
import 'reconcile.dart' show MatchCase, MatchKind, reservePaymentCases, rereportedCases, sameTransferCases;

// ---------------------------------------------------------------- periodic movements

/// Adds months like a calendar does: 31 January + 1 month is the last day of February.
DateTime addMonths(DateTime date, int months) {
  final target = DateTime(date.year, date.month + months);
  final lastDay = DateTime(target.year, target.month + 1, 0).day;
  return DateTime(target.year, target.month, date.day > lastDay ? lastDay : date.day, date.hour, date.minute, date.second);
}

/// Swift `RecurringMovementService.nextDate`.
DateTime nextDueDate(DateTime date, Frequency frequency, int interval) {
  final step = interval < 1 ? 1 : interval;
  return switch (frequency) {
    Frequency.weekly => DateTime(date.year, date.month, date.day + 7 * step, date.hour, date.minute, date.second),
    Frequency.monthly => addMonths(date, step),
    Frequency.quarterly => addMonths(date, 3 * step),
    Frequency.yearly => addMonths(date, 12 * step),
  };
}

/// Swift `RecurringMovementService.occurrenceID`: the same scheduled payment gets the same ID on every
/// device, so the iPhone and Android never post it twice.
String occurrenceId(String ruleId, DateTime scheduledDate) {
  final day = scheduledDate.toUtc().toIso8601String().substring(0, 10);
  final bytes = sha256.convert(utf8.encode('recurring-v1:${ruleId.toLowerCase()}:$day')).bytes.sublist(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

bool _sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

DateTime _startOfDay(DateTime d) {
  final l = d.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// Posts the periodic movements that are due and set to post automatically (Swift `postDueMovements`).
/// Linked bank accounts are skipped (the bank sends the real posting); at most 120 occurrences per rule.
Operation? postDueMovements(Finances data, DateTime now) {
  final today = _startOfDay(now);
  final ops = <Operation>[];
  final posted = <Transaction>[...data.transactions];
  for (final rule in data.recurringMovements) {
    if (!rule.isActive || rule.postsAutomatically != true || rule.amountMinor <= 0) continue;
    final source = data.account(rule.sourceAccountId);
    if (source == null || source.isArchived) continue;
    final destination = rule.type == TransactionType.transfer ? data.account(rule.destinationAccountId) : null;
    if (source.bankIdentityKey != null || destination?.bankIdentityKey != null) continue;
    if (rule.type == TransactionType.transfer) {
      if (destination == null || destination.isArchived || destination.id == source.id) continue;
    } else {
      final category = data.category(rule.categoryId);
      if (category == null || !categorySupports(category, rule.type)) continue;
    }
    final firstAccountDate = destination != null && destination.openingDate.isAfter(source.openingDate) ? destination.openingDate : source.openingDate;
    var next = rule.nextDueDate;
    var active = true;
    var changed = false;
    for (var i = 0; i < 120 && !_startOfDay(next).isAfter(today); i++) {
      if (rule.endDate != null && _startOfDay(next).isAfter(_startOfDay(rule.endDate!))) {
        active = false;
        changed = true;
        break;
      }
      final scheduled = next;
      next = nextDueDate(scheduled, rule.frequency, rule.interval);
      changed = true;
      if (_startOfDay(scheduled).isBefore(_startOfDay(firstAccountDate))) continue;
      final id = occurrenceId(rule.id, scheduled);
      if (posted.any((t) => t.id == id || (t.recurringMovementId == rule.id && _sameDay(t.date, scheduled)))) continue;
      if (rule.type == TransactionType.transfer && destination?.type == AccountType.investment) {
        final (start, end) = contributionPeriod(rule, scheduled);
        final confirmed = posted
            .where((t) =>
                t.type == TransactionType.transfer &&
                t.recurringMovementId == rule.id &&
                t.bankEntryKey != null &&
                t.sourceAccountId == source.id &&
                t.destinationAccountId == destination!.id &&
                !t.date.isBefore(start) &&
                t.date.isBefore(end))
            .fold(0, (sum, t) => sum + t.amountMinor);
        if (confirmed >= rule.amountMinor) continue;
      }
      final date = _startOfDay(scheduled).isBefore(firstAccountDate) ? firstAccountDate : _startOfDay(scheduled);
      final record = occurrenceRecord(rule, id, date, now);
      ops.add(Operation('insert', {'record': record}));
      posted.add(Transaction.fromJson(record));
    }
    if (changed) {
      ops.add(upsertOperation(
          'recurringMovements',
          {
            'id': rule.id,
            'nextDueDate': referenceSeconds(next),
            'isActive': active,
            'updatedAt': referenceSeconds(now),
          },
          create: false));
    }
  }
  return ops.isEmpty ? null : batchOperation(ops);
}

/// The movement of one due date of [rule], as stored (the same on every device: its id is [occurrenceId]).
Map<String, dynamic> occurrenceRecord(RecurringMovement rule, String id, DateTime date, DateTime now) {
  final destination = rule.type == TransactionType.transfer ? rule.destinationAccountId : null;
  return {
    'id': id,
    'date': referenceSeconds(date),
    'typeRaw': rule.type.name,
    'amountMinor': rule.amountMinor,
    'descriptionText': rule.descriptionText.trim().isEmpty ? rule.name : rule.descriptionText,
    'notes': rule.notes,
    'isReconciled': false,
    'fingerprint': fingerprint(
        date: date, source: rule.sourceAccountId, destination: destination, type: rule.type, amountMinor: rule.amountMinor, description: rule.descriptionText),
    'duplicateStateRaw': 'none',
    'externalID': null,
    'importBatchID': null,
    'recurringMovementID': rule.id,
    'reservedFundID': null,
    'reservedAmountMinor': null,
    'createdAt': referenceSeconds(now),
    'updatedAt': referenceSeconds(now),
    'sourceAccountID': rule.sourceAccountId,
    'destinationAccountID': destination,
    'categoryID': rule.type == TransactionType.transfer ? null : rule.categoryId,
    'bankEntryKey': null,
  };
}

/// One due date of a periodic movement, as the notice that opens it shows it: the movement that is its execution
/// (if any), and the movements that may be it (same account and kind, same amount, a week around the date, not
/// linked to anything periodic) to reconcile instead of recording another.
({Transaction? recorded, List<Transaction> candidates, bool pending}) occurrenceState(Finances data, RecurringMovement rule, DateTime due) {
  final id = occurrenceId(rule.id, due);
  // A movement linked to the rule a few days off the date is still this one (a bank books it a day early or late).
  final window = rule.frequency == Frequency.weekly ? 3 : 7;
  final recorded = data.transactions.where((t) => t.id == id || (t.recurringMovementId == rule.id && t.date.difference(due).inDays.abs() <= window)).firstOrNull;
  final candidates = recorded != null
      ? const <Transaction>[]
      : [
          for (final t in data.transactions)
            if (t.recurringMovementId == null &&
                t.type == rule.type &&
                t.sourceAccountId == rule.sourceAccountId &&
                t.amountMinor == rule.amountMinor &&
                t.date.difference(due).inDays.abs() <= 7)
              t
        ];
  // A due date the rule has gone past without a movement was skipped (or the rule ended): nothing is pending.
  final pending = recorded == null && rule.isActive && !_startOfDay(rule.nextDueDate).isAfter(_startOfDay(due));
  return (recorded: recorded, candidates: candidates, pending: pending);
}

/// The rule after its due date [due] is dealt with: the next date (or inactive past its end). Only when [due] is
/// the one it was waiting for; an older one changes nothing.
Operation? _advancePast(RecurringMovement rule, DateTime due, DateTime now) {
  if (!_sameDay(rule.nextDueDate, due)) return null;
  final next = nextDueDate(rule.nextDueDate, rule.frequency, rule.interval);
  final ended = rule.endDate != null && _startOfDay(next).isAfter(_startOfDay(rule.endDate!));
  return upsertOperation('recurringMovements', {'id': rule.id, 'nextDueDate': referenceSeconds(next), 'isActive': !ended, 'updatedAt': referenceSeconds(now)},
      create: false);
}

/// Records the execution of the due date [due] (its own id: recording it twice, or here and on the iPhone, keeps one).
Operation recordOccurrenceOperation(RecurringMovement rule, DateTime due, DateTime now) {
  final date = _startOfDay(due);
  return batchOperation([
    Operation('insert', {'record': occurrenceRecord(rule, occurrenceId(rule.id, due), date, now)}),
    if (_advancePast(rule, due, now) case final advance?) advance,
  ]);
}

/// An existing movement is the execution of the due date [due]: linked, never recorded again.
Operation linkOccurrenceOperation(RecurringMovement rule, Transaction t, DateTime due, DateTime now) => batchOperation([
      Operation('patch', {
        'id': t.id,
        'fields': {'recurringMovementID': rule.id, 'updatedAt': referenceSeconds(now)}
      }),
      if (_advancePast(rule, due, now) case final advance?) advance,
    ]);

/// This due date will not happen (cancelled): the rule goes on to the next one, nothing is recorded.
Operation? skipOccurrenceOperation(RecurringMovement rule, DateTime due, DateTime now) => _advancePast(rule, due, now);

// ---------------------------------------------------------------- category rules

/// Swift `CategoryRuleService.normalized` (keeps one-letter words, unlike the duplicate check).
String ruleText(String text) {
  const folding = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'à': 'a', 'è': 'e', 'ò': 'o', 'ç': 'c'};
  final folded = text.toLowerCase().split('').map((c) => folding[c] ?? c).join();
  return folded.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

/// The category a rule gives to a concept: the longest matching phrase, then the most recent rule.
Category? matchRule(String description, TransactionType type, Finances data) {
  final text = ruleText(description);
  if (text.isEmpty) return null;
  final matches = data.categoryRules.where((rule) {
    final phrase = ruleText(rule.phrase);
    final category = data.category(rule.categoryId);
    return rule.isActive && rule.transactionType == type && phrase.length >= 3 && text.contains(phrase) && category != null && categorySupports(category, type);
  }).toList()
    ..sort((a, b) {
      final la = ruleText(a.phrase).length, lb = ruleText(b.phrase).length;
      return la == lb ? b.updatedAt.compareTo(a.updatedAt) : lb.compareTo(la);
    });
  return matches.isEmpty ? null : data.category(matches.first.categoryId);
}

/// Swift `CategoryRuleService.remember`: updates the rule with the same phrase and type, or creates one.
Operation? rememberRule(String phrase, TransactionType type, Category category, Finances data, DateTime now, String newId) {
  final clean = phrase.trim();
  if (ruleText(clean).length < 3) return null;
  final existing = data.categoryRules.where((r) => r.transactionType == type && ruleText(r.phrase) == ruleText(clean)).firstOrNull;
  if (existing != null) {
    return upsertOperation('categoryRules', {'id': existing.id, 'categoryID': category.id, 'isActive': true, 'updatedAt': referenceSeconds(now)},
        create: false);
  }
  return upsertOperation(
      'categoryRules',
      {
        'id': newId,
        'phrase': clean,
        'transactionTypeRaw': type.name,
        'isActive': true,
        'createdAt': referenceSeconds(now),
        'updatedAt': referenceSeconds(now),
        'categoryID': category.id,
      },
      create: true);
}

// ---------------------------------------------------------------- own transfers

class OwnTransferPair {
  OwnTransferPair(this.debit, this.credit, {this.unique = true, this.evidence = false, this.days = 0});
  final Transaction debit;
  final Transaction credit;

  /// The only counterpart on each side (another charge or credit of that amount and days makes it ambiguous).
  final bool unique;

  /// A bank text says it is a transfer or names the other account (its name or its bank).
  final bool evidence;

  /// Days between the two bookings.
  final int days;

  /// Joined without asking: unique, at most two days apart, with evidence, and neither side carries a decision of the
  /// person (a category other than a transfer one, a reserve). Everything else is proposed for review.
  bool get unequivocal => unique && evidence && days <= 2 && _free(debit) && _free(credit);

  static bool _free(Transaction t) => t.categoryId == null && t.reservedFundId == null && t.reservedAmountMinor == null;
}

/// Words a bank uses for a transfer. «Bizum» is to other people: never evidence of an own transfer.
const _transferWords = ['transferencia', 'transf', 'traspaso', 'trans inm', 'trf', 'transfer'];

List<String> bankKeys(String? value) {
  if (value == null) return const [];
  if (value.startsWith('enable-entry:')) return [value];
  if (!value.startsWith('enable-keys:')) return const [];
  try {
    return (jsonDecode(value.substring('enable-keys:'.length)) as List).cast<String>();
  } catch (_) {
    return const [];
  }
}

/// Swift `PersonalBankingPlan.encodedKeys`: one key as it is, two as a sorted JSON list.
String encodedKeys(List<String> keys) {
  final unique = keys.toSet().toList()..sort();
  return unique.length == 1 ? unique.single : 'enable-keys:${jsonEncode(unique)}';
}

/// The two sides of a transfer between own accounts (Swift `ownTransferPairs`, widened 30/11/2026): a charge in one
/// linked account and the same amount credited in another one, at most three days apart, as candidates. Equal
/// amount, opposite sides and close dates make a candidate, never a join on their own: [OwnTransferPair.unequivocal]
/// says which can be joined without asking. A side that already has a category is still a candidate (the bank's
/// download or the automatic categories may have given it one); several counterparts give every pair, for review.
List<OwnTransferPair> ownTransferPairs(Finances data) {
  bool leg(Transaction t) {
    final account = data.account(t.sourceAccountId);
    return (t.type == TransactionType.expense || t.type == TransactionType.income) &&
        t.destinationAccountId == null &&
        t.amountMinor > 0 &&
        account != null &&
        account.bankIdentityKey != null &&
        !account.isArchived &&
        t.recurringMovementId == null &&
        t.externalId == null &&
        t.duplicateState == 'none' &&
        bankKeys(t.bankEntryKey).length == 1;
  }

  final legs = data.transactions.where(leg).toList();
  final debits = legs.where((t) => t.type == TransactionType.expense).toList();
  final credits = legs.where((t) => t.type == TransactionType.income).toList();
  bool near(Transaction d, Transaction c) =>
      d.amountMinor == c.amountMinor &&
      d.sourceAccountId != c.sourceAccountId &&
      data.account(d.sourceAccountId)?.currencyCode == data.account(c.sourceAccountId)?.currencyCode &&
      d.date.difference(c.date).inSeconds.abs() <= 3 * 86400;
  bool names(Transaction t, Account? other) {
    if (other == null) return false;
    final text = ' ${normalizeText('${t.descriptionText} ${t.notes}')} ';
    if (text.contains(' bizum ')) return false;
    if (_transferWords.any((w) => text.contains(' $w'))) return true;
    final bank = data.institutionName(other.institutionId);
    final words = {...normalizeText(other.name).split(' '), ...normalizeText(bank ?? '').split(' ')}.where((w) => w.length >= 5);
    return words.any((w) => text.contains(' $w '));
  }

  final pairs = <OwnTransferPair>[];
  for (final debit in debits) {
    final options = credits.where((c) => near(debit, c)).toList();
    for (final credit in options) {
      final recorded = data.transactions.any((t) =>
          t.type == TransactionType.transfer &&
          t.amountMinor == debit.amountMinor &&
          t.sourceAccountId == debit.sourceAccountId &&
          t.destinationAccountId == credit.sourceAccountId &&
          t.date.difference(debit.date).inSeconds.abs() <= 2 * 86400);
      if (recorded) continue;
      final unique = options.length == 1 && debits.where((d) => near(d, credit)).length == 1;
      final evidence = names(debit, data.account(credit.sourceAccountId)) || names(credit, data.account(debit.sourceAccountId));
      final days = DateTime(debit.date.year, debit.date.month, debit.date.day).difference(DateTime(credit.date.year, credit.date.month, credit.date.day)).inDays.abs();
      pairs.add(OwnTransferPair(debit, credit, unique: unique, evidence: evidence, days: days));
    }
  }
  pairs.sort((a, b) => a.debit.date.compareTo(b.debit.date));
  return pairs;
}

/// Swift `join`: the charge becomes the transfer (with both bank keys) and the credit leg is removed.
Operation joinOwnTransfer(OwnTransferPair pair, Finances data, DateTime now) {
  final debit = pair.debit, credit = pair.credit;
  final concept = credit.descriptionText.trim();
  var text = debit.descriptionText;
  final notes = [debit.notes, credit.notes].where((n) => n.isNotEmpty).toList();
  if (text == 'Movimiento bancario' && concept.isNotEmpty && concept != 'Movimiento bancario') {
    text = concept;
  } else if (concept.isNotEmpty && concept != text && concept != 'Movimiento bancario') {
    notes.add('Concepto bancario del otro apunte: $concept');
  }
  final category = data.category(debit.categoryId);
  return batchOperation([
    Operation('patch', {
      'id': debit.id,
      'fields': {
        'typeRaw': 'transfer',
        'destinationAccountID': credit.sourceAccountId,
        'bankEntryKey': encodedKeys([...bankKeys(debit.bankEntryKey), ...bankKeys(credit.bankEntryKey)]),
        'descriptionText': text,
        'notes': notes.join('\n\n'),
        'categoryID': category?.kind == CategoryKind.transfer ? category!.id : null,
        'isReconciled': debit.isReconciled && credit.isReconciled,
        'fingerprint': fingerprint(
            date: debit.date,
            source: debit.sourceAccountId,
            destination: credit.sourceAccountId,
            type: TransactionType.transfer,
            amountMinor: debit.amountMinor,
            description: text),
        'updatedAt': referenceSeconds(now),
      }
    }),
    deleteOperation(credit),
  ]);
}

// ---------------------------------------------------------------- Don Bigotes

class CompanionNote {
  CompanionNote({required this.id, required this.title, required this.detail, required this.tab, this.urgent = false});
  final String id;
  final String title;
  final String detail;

  /// 0 Inicio, 1 Movimientos, 2 Cuentas, 3 Presupuestos, 4 Ajustes.
  final int tab;
  final bool urgent;
}

/// What Don Bigotes points out. Never advice: only facts about the person's own data.
List<CompanionNote> companionNotes(Finances data, DateTime now,
    {int pendingBankReview = 0,
    List<BankHold> holds = const [],
    List<({String bank, int days})> renewals = const [],
    int overBudget = 0,
    String budgetMonth = '',
    Set<String> keptApart = const {},
    Set<String> disabledCommitments = const {},
    bool concise = false}) {
  final notes = <CompanionNote>[];
  // A bank permission about to expire: renewing it takes a minute, letting it expire stops the downloads.
  for (final (:bank, :days) in renewals) {
    notes.add(CompanionNote(
        id: 'renew:$bank:${DateTime(now.year, now.month, now.day).add(Duration(days: days)).toIso8601String().substring(0, 10)}',
        title: days < 0 ? 'El acceso a $bank ha caducado' : 'Renueva el acceso a $bank',
        detail: days < 0
            ? 'Ya no llegan sus movimientos. Renuévalo en Mis bancos; los que tienes se conservan.'
            : days == 0
                ? 'Caduca hoy. Se renueva en un minuto desde Mis bancos.'
                : 'Caduca en ${days == 1 ? '1 día' : '$days días'}. Se renueva en un minuto desde Mis bancos.',
        tab: 4,
        urgent: days <= 2));
  }
  if (pendingBankReview > 0) {
    notes.add(CompanionNote(
        id: 'bankReview', title: 'Descarga del banco por revisar', detail: '$pendingBankReview movimientos esperan tu confirmación', tab: 4, urgent: true));
  }
  // Charges the bank holds and has not booked yet (Swift «cargos en camino»).
  final charges = holds.where((h) => h.movement.signedAmountMinor < 0).toList();
  if (charges.isNotEmpty) {
    final total = charges.fold(0, (sum, h) => sum + h.movement.signedAmountMinor);
    notes.add(CompanionNote(
        id: 'holds:${(charges.map((h) => h.id).toList()..sort()).join(',')}',
        title: charges.length == 1 ? '1 cargo en camino' : '${charges.length} cargos en camino',
        detail: 'Retenidos por el banco · ${money(total)}',
        tab: 1,
        urgent: true));
  }
  // Budgets over their limit this month (it was a separate notice on Inicio: now said once, here).
  if (overBudget > 0) {
    notes.add(CompanionNote(
        id: 'budgets:$budgetMonth:$overBudget',
        title: overBudget == 1 ? 'Has superado 1 presupuesto' : 'Has superado $overBudget presupuestos',
        detail: 'Mira qué categorías se han pasado este mes',
        tab: 3));
  }
  final review = data.transactions.where((t) => pendingIssues(t, data.category(t.categoryId)).isNotEmpty).length;
  if (review > 0) {
    notes.add(CompanionNote(
        id: 'review:$review',
        title: review == 1 ? '1 movimiento por revisar' : '$review movimientos por revisar',
        detail: 'Posibles duplicados o categorías que no encajan',
        tab: 1));
  }
  // Charge and credit between own accounts, and transfers recorded twice; not those the person kept apart.
  final pairs = [
        for (final p in ownTransferPairs(data))
          if (!keptApart.contains(MatchCase(MatchKind.transfer, p.debit, p.credit).id)) p,
      ].length +
      sameTransferCases(data, keptApart: keptApart).length;
  // The same bank entry downloaded twice with two references: proposed, never joined alone.
  final again = rereportedCases(data, keptApart: keptApart).length;
  if (again > 0) {
    notes.add(CompanionNote(
        id: 'pairs:again:$again',
        title: again == 1 ? '1 movimiento puede estar repetido' : '$again movimientos pueden estar repetidos',
        detail: 'El banco los envió en dos descargas con referencias distintas',
        tab: 1,
        urgent: true));
  }
  if (pairs > 0) {
    notes.add(CompanionNote(
        id: 'pairs:$pairs',
        title: pairs == 1 ? '1 posible traspaso entre tus cuentas' : '$pairs posibles traspasos entre tus cuentas',
        detail: 'Un cargo y un abono del mismo importe',
        tab: 1));
  }
  // Payments that look like those made with a reserve: proposed, never linked on their own.
  final reservePayments = reservePaymentCases(data, keptApart: keptApart).length;
  if (reservePayments > 0) {
    notes.add(CompanionNote(
        id: 'reservePay:$reservePayments',
        title: reservePayments == 1 ? '1 pago puede salir de una reserva' : '$reservePayments pagos pueden salir de una reserva',
        detail: 'Se parecen a pagos anteriores hechos con ella',
        tab: 1));
  }
  // A new receipt of a commitment whose reserve does not have the money in the paying account: said, with what is
  // missing (the money is never assumed to be there; a real transfer moves it).
  final known = commitments(data);
  for (final t in data.transactions) {
    if (!t.type.countsAsExpense || t.date.isBefore(now.subtract(const Duration(days: 45)))) continue;
    final partial = t.reservedFundId != null && (t.reservedAmountMinor ?? 0) < t.amountMinor;
    if (t.reservedFundId != null && !partial) continue;
    final m = commitmentFor(t, data, known: known, disabled: disabledCommitments);
    if (m == null || !m.amountClose) continue;
    final last = m.commitment.latest;
    if (partial) {
      // Covered only in part while the last one was covered whole.
      if ((last.reservedAmountMinor ?? 0) < last.amountMinor || keptApart.contains('commitment:${t.id}')) continue;
      notes.add(CompanionNote(
          id: 'commitment:${t.id}',
          title: 'Pago de ${money(t.amountMinor)} cubierto solo en parte',
          detail: concise ? 'La reserva paga ${money(t.reservedAmountMinor ?? 0)}' : 'La reserva paga ${money(t.reservedAmountMinor ?? 0)}; la otra vez cubrió el pago entero',
          tab: 1));
      continue;
    }
    if (m.fund == null || m.reserveCovered || keptApart.contains('reserve:${t.id}:${m.fund!.id}')) continue;
    notes.add(CompanionNote(
        id: 'commitment:${t.id}',
        title: 'Pago de ${money(t.amountMinor)} sin su reserva',
        detail: concise
            ? 'Falta dinero en «${m.fund!.name}»'
            : 'La otra vez lo pagaste con «${m.fund!.name}». '
                '${m.reserveAvailable > 0 ? 'Tiene ${money(m.reserveAvailable)} en esa cuenta; faltan ${money(m.reserveShort)}' : 'No tiene dinero en la cuenta que lo pagó'}',
        tab: 1));
  }
  final soon = now.add(const Duration(days: 3));
  final next = data.recurringMovements
      .where((r) => r.isActive && !r.nextDueDate.isBefore(_startOfDay(now)) && !r.nextDueDate.isAfter(soon) && occurrenceState(data, r, r.nextDueDate).recorded == null)
      .firstOrNull;
  if (next != null) {
    notes.add(CompanionNote(
        id: 'recurring:${next.id}:${next.nextDueDate.millisecondsSinceEpoch}',
        title: 'Cargo previsto: ${next.name}',
        detail: '${next.nextDueDate.day}/${next.nextDueDate.month}',
        tab: 2,
        urgent: next.nextDueDate.isBefore(now.add(const Duration(days: 1)))));
  }
  final limit = now.subtract(const Duration(days: 30));
  final staleAccounts = data.accounts.where((a) => !a.isArchived && a.bankIdentityKey == null && a.lastUpdatedAt.isBefore(limit)).toList();
  final stale = staleAccounts.length;
  if (stale > 0) {
    notes.add(CompanionNote(
        // One account: its id, so «Ver» opens that account (several: the tab with all of them).
        id: stale == 1 ? 'stale:1:${staleAccounts.single.id}' : 'stale:$stale',
        title: stale == 1 ? '1 cuenta sin actualizar' : '$stale cuentas sin actualizar',
        detail: 'Más de 30 días con el mismo saldo',
        tab: 2));
  }
  final overdue = data.transactions.where((t) => t.awaitsBank && t.date.isBefore(now.subtract(const Duration(days: 5)))).length;
  if (overdue > 0) {
    notes.add(CompanionNote(
        id: 'awaiting:$overdue',
        title: overdue == 1 ? '1 pago sigue sin llegar del banco' : '$overdue pagos siguen sin llegar del banco',
        detail: 'Apuntados al pagar hace más de 5 días',
        tab: 1));
  }
  return notes;
}
