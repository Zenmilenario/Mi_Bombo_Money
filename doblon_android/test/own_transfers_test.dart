// Fictitious data only. Transfers between own accounts (30 November 2026). Seen on a phone: −150 € in a current account
// («Transferencia inmediata · …», categorised «Otros gastos») and +150 € in an investment account on the same day,
// shown as an expense and an income. The detection skipped every side that had a category other than a transfer
// one, and any amount with two candidates; nothing joined an evident pair on its own. In the chat, «hay dos
// movimientos de 150 € que son transferencias entre cuentas» listed the category «Transferencias», and «el de 28 de
// noviembre de 150 es una transferencia» asked for the amount and day again.
// What is checked is the stored document, the balances, the month's income and spending and the net worth.
import 'package:doblon/assistant.dart';
import 'package:doblon/automation.dart';
import 'package:doblon/banking.dart';
import 'package:doblon/edits.dart';
import 'package:doblon/finance.dart';
import 'package:doblon/models.dart';
import 'package:doblon/reconcile.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 30, 9);
final nominaRemote = RemoteAccount(id: 'remoto-nomina', currency: 'EUR', lastFour: '1111');
final inversionRemote = RemoteAccount(id: 'remoto-inversion', currency: 'EUR', lastFour: '2222');
final nominaBank = RemoteConnection(id: '00000000-0000-4000-8000-0000000000a1', bank: 'Banco Uno Ficticio', validUntil: '2027-01-01', accounts: [nominaRemote]);
final inversionBank = RemoteConnection(id: '00000000-0000-4000-8000-0000000000a2', bank: 'Banco Dos Ficticio', validUntil: '2027-01-01', accounts: [inversionRemote]);

Map<String, dynamic> base() => {
      'formatVersion': 2,
      for (final key in ['cards', 'categoryRules', 'budgets', 'recurringBudgets', 'goals', 'importBatches', 'recurringMovements', 'reservedFunds', 'snapshots', 'installmentPlans', 'transactions'])
        key: <dynamic>[],
      'institutions': <dynamic>[],
      'categories': <dynamic>[
        {'id': 'otros', 'name': 'Otros gastos', 'kindRaw': 'expense'},
        {'id': 'transferencias', 'name': 'Transferencias', 'kindRaw': 'expense'},
        {'id': 'super', 'name': 'Supermercado', 'kindRaw': 'expense'},
        {'id': 'ocio', 'name': 'Ocio', 'kindRaw': 'expense'},
        {'id': 'sueldo', 'name': 'Sueldo', 'kindRaw': 'income'},
      ],
      'accounts': [
        {'id': 'nomina', 'name': 'Nómina + uso corriente', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 200000, 'bankIdentityKey': accountIdentity(nominaRemote.id)},
        {'id': 'inversion', 'name': 'Inversión + rentabilidad', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 50000, 'bankIdentityKey': accountIdentity(inversionRemote.id)},
        {'id': 'efectivo', 'name': 'Efectivo', 'typeRaw': 'cash', 'openingDate': 0},
      ],
    };

AccountFeed feed(RemoteConnection c, RemoteAccount a, List<Movement> m) => AccountFeed(connection: c, account: a, balances: const [], movements: m);
Movement mv(String id, String day, int signed, String text) => Movement(id: id, bookingDate: day, signedAmountMinor: signed, currency: 'EUR', description: text);

final debitFeed = feed(nominaBank, nominaRemote, [mv('n-150', '2026-11-28', -15000, 'Transferencia inmediata · Persona Ficticia')]);
final creditFeed = feed(inversionBank, inversionRemote, [mv('i-150', '2026-11-28', 15000, 'Movimiento bancario')]);

Map<String, dynamic> imported(Map<String, dynamic> doc, List<AccountFeed> feeds) => importFeeds(doc, feeds, now).$1;
List<Map<String, dynamic>> rows(Map<String, dynamic> doc) => (doc['transactions'] as List).cast<Map<String, dynamic>>();
Map<String, dynamic> withText(Map<String, dynamic> doc, String text) => rows(doc).firstWhere((t) => '${t['descriptionText']}'.contains(text));

/// Joins every unequivocal own transfer, as the phone does after a download (`autoJoinOwnTransfers`).
List<MergeTrace> autoJoin(Map<String, dynamic> doc, {Set<String> keptApart = const {}}) {
  final traces = <MergeTrace>[];
  for (var i = 0; i < 20; i++) {
    final data = Finances.fromDocument(doc);
    final c = unequivocalOwnTransfer(data, keptApart: keptApart);
    if (c == null) break;
    final planned = joinOperation(c, data, doc, now)!;
    applyOperation(doc, planned.op);
    traces.add(planned.trace);
  }
  return traces;
}

({int nomina, int inversion, int net, int income, int expense}) totals(Map<String, dynamic> doc) {
  final calc = FinanceCalculator(Finances.fromDocument(doc));
  final m = calc.monthlySummary(DateTime(2026, 11));
  return (
    nomina: calc.balance(calc.data.account('nomina')!),
    inversion: calc.balance(calc.data.account('inversion')!),
    net: calc.netWorth(),
    income: m.incomeMinor,
    expense: m.expenseMinor
  );
}

/// The phone's case: the 150 € pair (the charge categorised «Otros gastos»), a 6,30 € expense and another transfer.
Map<String, dynamic> phoneDocument() {
    final doc = imported(base(), [
      debitFeed,
      creditFeed,
      // Other transfers of other amounts, already joined: what the chat wrongly showed («Transferencias»).
      feed(nominaBank, nominaRemote, [mv('n-6', '2026-11-28', -630, 'Alimentacion Ficticia Uno')]),
    ]);
    withText(doc, 'Transferencia inmediata')['categoryID'] = 'otros';
    rows(doc).add({
      'id': 'otra',
      'date': referenceSeconds(DateTime(2026, 11, 9)),
      'typeRaw': 'transfer',
      'amountMinor': 5000,
      'descriptionText': 'Movimiento bancario',
      'sourceAccountID': 'inversion',
      'destinationAccountID': 'nomina',
      'categoryID': 'transferencias',
    });
    return doc;
  }

void main() {
  group('recognising both sides', () {
    test('the sides arrive in two downloads; with no decision on either they are joined once, with both references', () {
      var doc = imported(base(), [debitFeed]);
      expect(ownTransferPairs(Finances.fromDocument(doc)), isEmpty, reason: 'Only one side yet');
      doc = imported(doc, [creditFeed]);
      final before = totals(doc);
      final pairs = ownTransferPairs(Finances.fromDocument(doc));
      expect(pairs.single.unequivocal, isTrue, reason: 'Only pair, same day, the bank text says «Transferencia»');
      final traces = autoJoin(doc);
      expect(traces, hasLength(1));
      final t = rows(doc).single;
      expect((t['typeRaw'], t['sourceAccountID'], t['destinationAccountID']), ('transfer', 'nomina', 'inversion'));
      expect(bankKeys(t['bankEntryKey'] as String), hasLength(2), reason: 'Both bank references kept');
      final after = totals(doc);
      expect((after.nomina, after.inversion, after.net), (before.nomina, before.inversion, before.net), reason: 'Each account keeps −150/+150; the net worth does not move');
      expect((after.income, after.expense), (before.income - 15000, before.expense - 15000), reason: 'No longer inflates income and spending');

      // A new download of both banks, and a restart (the document as stored): nothing comes back.
      final again = importFeeds(doc, [debitFeed, creditFeed], now.add(const Duration(hours: 5)));
      expect(again.$2.inserted, 0);
      expect(rows(again.$1), hasLength(1));
      expect(autoJoin(again.$1), isEmpty);

      // Undone: the two bank entries as they were, still recognised by the next download (no third copy).
      applyOperation(doc, traces.single.undo(now));
      expect(rows(doc), hasLength(2));
      expect(totals(doc).expense, before.expense);
      final third = importFeeds(doc, [debitFeed, creditFeed], now.add(const Duration(hours: 6)));
      expect((third.$2.inserted, rows(third.$1).length), (0, 2));
    });

    test('a side already categorised («Otros gastos») is still a candidate, proposed for review, not joined alone', () {
      final doc = imported(base(), [debitFeed, creditFeed]);
      withText(doc, 'Transferencia inmediata')['categoryID'] = 'otros';
      final data = Finances.fromDocument(doc);
      final pair = ownTransferPairs(data).single;
      expect((pair.debit.categoryId, pair.unique, pair.evidence, pair.unequivocal), ('otros', true, true, false));
      expect(matchCases(data).where((c) => c.kind == MatchKind.transfer), hasLength(1), reason: 'In «Revisar y unir»');
      expect(companionNotes(data, now).where((n) => n.id.startsWith('pairs:')), isNotEmpty, reason: 'Don Bigotes points it out');
      expect(autoJoin(doc), isEmpty, reason: 'A category the person may have chosen is not overridden on its own');
    });

    test('several pairs of the same amount: all proposed, none joined alone', () {
      final doc = imported(base(), [
        feed(nominaBank, nominaRemote, [mv('n1', '2026-11-28', -15000, 'Transferencia a inversión'), mv('n2', '2026-11-27', -15000, 'Transferencia a inversión')]),
        creditFeed,
      ]);
      final pairs = ownTransferPairs(Finances.fromDocument(doc));
      expect(pairs, hasLength(2));
      expect(pairs.any((p) => p.unique), isFalse);
      expect(autoJoin(doc), isEmpty);
    });

    test('unrelated operations of the same amount and day are not joined', () {
      final doc = imported(base(), [
        feed(nominaBank, nominaRemote, [mv('n-tienda', '2026-11-28', -15000, 'Compra Tienda Ficticia')]),
        feed(inversionBank, inversionRemote, [mv('i-nomina', '2026-11-28', 15000, 'Abono de Empresa Ficticia')]),
      ]);
      final pair = ownTransferPairs(Finances.fromDocument(doc)).single;
      expect(pair.evidence, isFalse, reason: 'Nothing in either text says it is a transfer');
      expect(autoJoin(doc), isEmpty);
      expect(rows(doc), hasLength(2));
    });

    test('a pair the person kept apart is never joined nor proposed again', () {
      final doc = imported(base(), [debitFeed, creditFeed]);
      final data = Finances.fromDocument(doc);
      final p = ownTransferPairs(data).single;
      final id = MatchCase(MatchKind.transfer, p.debit, p.credit).id;
      expect(autoJoin(doc, keptApart: {id}), isEmpty);
      expect(matchCases(data, keptApart: {id}), isEmpty);
    });

    test('a reserve on one side is kept by the join', () {
      final doc = imported(base(), [debitFeed, creditFeed]);
      (doc['reservedFunds'] as List).add({'id': 'fondo', 'name': 'Fondo', 'amountMinor': 15000, 'accountID': 'nomina'});
      withText(doc, 'Transferencia inmediata')
        ..['reservedFundID'] = 'fondo'
        ..['reservedAmountMinor'] = 15000;
      final data = Finances.fromDocument(doc);
      final p = ownTransferPairs(data).single;
      expect(p.unequivocal, isFalse, reason: 'A reserve is a decision: proposed, not joined alone');
      applyOperation(doc, joinOperation(MatchCase(MatchKind.transfer, p.debit, p.credit), data, doc, now)!.op);
      expect((rows(doc).single['reservedFundID'], rows(doc).single['reservedAmountMinor']), ('fondo', 15000));
    });
  });

  group('Don Bigotes', () {
    Map<String, dynamic> phone() => phoneDocument();

    AssistantSession session(Map<String, dynamic> doc, [List<Object?> answers = const []]) {
      final queue = [...answers];
      var n = 0;
      return AssistantSession(
        newId: () => 'nuevo-${++n}',
        remote: answers.isEmpty
            ? null
            : (context) async {
                var next = queue.isEmpty ? null : queue.removeAt(0);
                if (next is Map<String, Object?> Function(Map<String, Object?>)) next = next(context);
                return next == null ? (intent: null, error: 'network') : (intent: AssistantIntent.fromJson(next as Map<String, Object?>), error: null);
              },
        record: (entity, id) => rawRecord(doc, entity, id),
      );
    }

    String amountSaid(Map<String, Object?> context) => RegExp(r'N\d+').firstMatch('${context['sentence']}')!.group(0)!;
    String category(Map<String, Object?> context) => RegExp(r'CATEGORIA_\d+').firstMatch('${context['sentence']}')!.group(0)!;

    Future<void> reconciled(AssistantSession s, AssistantReply r, Map<String, dynamic> doc) async {
      expect(r, isA<AssistantPreview>(), reason: 'Neither the amount nor the day is asked again; no list of the category');
      final p = r as AssistantPreview;
      expect(p.lines.firstWhere((l) => l.$1 == 'Desde').$2, 'Nómina + uso corriente');
      expect(p.lines.firstWhere((l) => l.$1 == 'A').$2, 'Inversión + rentabilidad');
      expect(p.effects.join(' '), contains('Deja de contar en «Otros gastos»'));
      final before = totals(doc);
      final count = rows(doc).length;
      applyOperation(doc, s.confirm(p, Finances.fromDocument(doc))!);
      final after = totals(doc);
      expect(rows(doc).length, count - 1, reason: 'Two records become one; nothing is created');
      final joined = rows(doc).firstWhere((t) => t['typeRaw'] == 'transfer' && t['amountMinor'] == 15000);
      expect(bankKeys(joined['bankEntryKey'] as String), hasLength(2));
      expect((after.nomina, after.inversion, after.net), (before.nomina, before.inversion, before.net));
      expect((after.income, after.expense), (before.income - 15000, before.expense - 15000));
      // Undo from the chat: both records back as they were.
      applyOperation(doc, s.undo(p, Finances.fromDocument(doc), now)!);
      expect(rows(doc).length, count);
      expect(totals(doc).expense, before.expense);
    }

    test('interpreter as on the phone: «Transferencias» read as a category list is the reconciliation of the 150 € pair', () async {
      final doc = phone();
      final s = session(doc, [
        (Map<String, Object?> c) => {'kind': 'listMovements', 'category': category(c), 'limit': 2},
      ]);
      final r = await s.say('Hay dos movimientos de 150€ que son transferencias entre cuentas', FinanceCalculator(Finances.fromDocument(doc)), now);
      await reconciled(s, r, doc);
    });

    for (final answer in <Map<String, Object?> Function(Map<String, Object?>)>[
      (c) => {'kind': 'editMovement'},
      (c) => {'kind': 'editMovement', 'amount': amountSaid(c), 'date': '2026-11-28'},
      (c) => {'kind': 'transfer', 'amount': amountSaid(c)},
      (c) => {'kind': 'describeExisting', 'findAmount': amountSaid(c), 'findDate': '2026-11-28'},
    ]) {
      test('«El de 28 de noviembre de 150 es una transferencia» keeps the amount and the day (${answer({'sentence': 'N1'})['kind']})', () async {
        final doc = phone();
        final s = session(doc, [answer]);
        final r = await s.say('El de 28 de noviembre de 150 es una transferencia', FinanceCalculator(Finances.fromDocument(doc)), now);
        await reconciled(s, r, doc);
      });
    }

    test('rules: the same without the interpreter', () async {
      final doc = phone();
      final s = session(doc);
      await reconciled(s, await s.say('El de 28 de noviembre de 150 es una transferencia', FinanceCalculator(Finances.fromDocument(doc)), now), doc);
    });

    test('several compatible pairs: asks only which one, then the same card', () async {
      final doc = imported(base(), [
        feed(nominaBank, nominaRemote, [mv('n1', '2026-11-28', -15000, 'Transferencia'), mv('n2', '2026-11-12', -15000, 'Transferencia')]),
        feed(inversionBank, inversionRemote, [mv('i1', '2026-11-28', 15000, 'Movimiento bancario'), mv('i2', '2026-11-12', 15000, 'Movimiento bancario')]),
      ]);
      final s = session(doc);
      final calc = FinanceCalculator(Finances.fromDocument(doc));
      final q = await s.say('Hay dos movimientos de 150 € que son transferencias entre mis cuentas', calc, now) as AssistantQuestion;
      expect(q.options, hasLength(2));
      expect(q.text, contains('¿Cuál'));
      final p = await s.choose(q.options.first.$2, calc, now) as AssistantPreview;
      expect(p.lines.firstWhere((l) => l.$1 == 'Fecha').$2, isNot(isEmpty));
      applyOperation(doc, s.confirm(p, Finances.fromDocument(doc))!);
      expect(rows(doc).where((t) => t['typeRaw'] == 'transfer'), hasLength(1), reason: 'Only the pair chosen');
    });

    test('a new transfer to make is still a new transfer', () async {
      final doc = phone();
      final r = await session(doc).say('Haz un traspaso de 300 € de Nómina + uso corriente a Inversión + rentabilidad', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isNot(isA<AssistantMessage>().having((m) => m.text, 'text', contains('No encuentro las dos partes'))));
      expect(r is AssistantPreview ? r.title : (r as dynamic).text as String, isNot(contains('entre tus cuentas')), reason: 'It is not taken for two saved movements');
    });
  });

  group('categories from what the concept says', () {
    Map<String, dynamic> shops() {
      final doc = base();
      (doc['categories'] as List).addAll([
        {'id': 'ropa', 'name': 'Ropa', 'kindRaw': 'expense'},
        {'id': 'mascotas', 'name': 'Mascotas', 'kindRaw': 'expense'},
      ]);
      for (final (id, text, amount, category) in [
        ('a', 'Alimentacion Ficticia Uno', 630, null),
        ('b', 'Fruteria La Huerta Inventada', 840, null),
        ('c', 'Zapateria Calzados Imaginarios', 4999, null),
        ('d', 'Clinica Veterinario Patas', 3500, null),
        ('e', 'Pago Ficticio XJ-77', 1200, null),
        ('f', 'Alimentacion Otra Inventada', 990, 'ocio'),
      ]) {
        rows(doc).add({
          'id': id,
          'date': referenceSeconds(DateTime(2026, 11, 20)),
          'typeRaw': 'expense',
          'amountMinor': amount,
          'descriptionText': text,
          'sourceAccountID': 'efectivo',
          'categoryID': category,
        });
      }
      return doc;
    }

    test('informative concepts get a compatible proposal; an unknown one asks; a category chosen by the person is kept', () async {
      final doc = shops();
      final s = AssistantSession(newId: () => 'x');
      final p = await s.say('Ponles categoría a los sin categoría', FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
      String? proposed(String id) => p.items.firstWhere((i) => i.transaction.id == id).categoryId;
      expect(proposed('a'), 'super');
      expect(proposed('b'), 'super');
      expect(proposed('c'), isNull, reason: '«Zapatería» is not in the dictionary: asked, never forced');
      expect(proposed('d'), 'mascotas');
      expect(proposed('e'), isNull, reason: 'Nothing says what it is');
      expect(p.items.any((i) => i.transaction.id == 'f'), isFalse, reason: 'A category already chosen is not touched');
      applyOperation(doc, s.confirm(p, Finances.fromDocument(doc))!);
      expect(rows(doc).firstWhere((t) => t['id'] == 'a')['categoryID'], 'super');
      expect(rows(doc).firstWhere((t) => t['id'] == 'f')['categoryID'], 'ocio');
    });
  });
}
