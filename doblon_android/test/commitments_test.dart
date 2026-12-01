// Fictitious data only. Payments of the same commitment and their reserve (1 December 2026). Seen on a phone: the
// monthly receipt of a school stayed without category and without its reserve although the previous one had both;
// its bank text carries a new reference every month, so the history (the exact concept, twice) never matched. In the
// chat, «el adeudo … hay que sacarlo del dinero reservado» prepared a NEW expense of the same amount.
// What is checked is the stored document: categories, reserves, balances, reserves per account and budgets.
import 'package:doblon/assistant.dart';
import 'package:doblon/auto_category.dart';
import 'package:doblon/automation.dart';
import 'package:doblon/banking.dart' show referenceSeconds;
import 'package:doblon/commitments.dart';
import 'package:doblon/edits.dart';
import 'package:doblon/finance.dart';
import 'package:doblon/learning.dart';
import 'package:doblon/models.dart';
import 'package:doblon/saveback.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 1, 9);
const receipt = 'ADEUDO A SU CARGO // PAGO DE ADEUDO DIRECTO SEPA // N 2026306001252099 ACADEMIA FICTICIA DE MADRID, S.A.';
const december = 'ADEUDO A SU CARGO // PAGO DE ADEUDO DIRECTO SEPA // N 2026335000436816 ACADEMIA FICTICIA DE MADRID, S.A.';

Map<String, dynamic> tx(String id, DateTime date, String type, int amount, String text,
        {String account = 'domi', String? to, String? category, String? fund, int? reserved, bool bank = true}) =>
    {
      'id': id,
      'date': referenceSeconds(date),
      'typeRaw': type,
      'amountMinor': amount,
      'descriptionText': text,
      'sourceAccountID': account,
      'destinationAccountID': to,
      'categoryID': category,
      'reservedFundID': fund,
      'reservedAmountMinor': reserved,
      'bankEntryKey': bank ? 'enable-entry:s:$account:$id' : null,
    };

/// The school's money is set aside in an investment account and moved, when due, to the account that pays the
/// receipt (a real transfer linked to the reserve). [moved]: this month's move happened; [amount]: December's receipt.
Map<String, dynamic> document({bool moved = true, int amount = 97750, int? movedAmount}) => {
      'formatVersion': 2,
      for (final key in ['cards', 'categoryRules', 'budgets', 'recurringBudgets', 'goals', 'importBatches', 'recurringMovements', 'snapshots', 'installmentPlans'])
        key: <dynamic>[],
      'institutions': <dynamic>[],
      'categories': <dynamic>[
        {'id': 'educacion', 'name': 'Educación', 'kindRaw': 'expense'},
        {'id': 'formacion', 'name': 'Formación', 'kindRaw': 'expense'},
        {'id': 'recompensas', 'name': 'Recompensas y cashback', 'kindRaw': 'income'},
        {'id': 'intereses', 'name': 'Intereses', 'kindRaw': 'income'},
      ],
      'accounts': <dynamic>[
        {'id': 'domi', 'name': 'Cuenta de recibos', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 10000},
        {'id': 'inv', 'name': 'Cuenta de ahorro', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 500000},
        {'id': 'nomina', 'name': 'Cuenta nómina', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 300000},
      ],
      'reservedFunds': <dynamic>[
        {'id': 'estudios', 'name': 'Dinero de los estudios', 'amountMinor': 300000, 'accountID': 'inv', 'createdAt': referenceSeconds(DateTime(2026, 9, 1))},
      ],
      'transactions': <dynamic>[
        tx('mov-oct', DateTime(2026, 10, 31), 'transfer', 97750, 'Para el recibo', account: 'inv', to: 'domi', fund: 'estudios', reserved: 97750),
        tx('nov', DateTime(2026, 11, 2), 'expense', 97750, receipt, category: 'educacion', fund: 'estudios', reserved: 97750),
        if (moved) tx('mov-nov', DateTime(2026, 11, 30), 'transfer', movedAmount ?? 97750, 'Para el recibo', account: 'inv', to: 'domi', fund: 'estudios', reserved: movedAmount ?? 97750),
        tx('dic', DateTime(2026, 12, 1), 'expense', amount, december),
        tx('cafe', DateTime(2026, 11, 20), 'expense', 250, 'CAFETERIA FICTICIA', account: 'nomina'),
      ],
    };

List<Map<String, dynamic>> rows(Map<String, dynamic> doc) => (doc['transactions'] as List).cast<Map<String, dynamic>>();
Map<String, dynamic> row(Map<String, dynamic> doc, String id) => rows(doc).firstWhere((t) => t['id'] == id);

/// What a download does after importing: the categories and reserves the person's own evidence gives.
List<AutoCategory> applyAuto(Map<String, dynamic> doc, {Set<String> disabled = const {}}) {
  final found = autoCategories(Finances.fromDocument(doc), disabledCommitments: disabled);
  for (final a in found) {
    applyOperation(doc, Operation('patch', {
      'id': a.transactionId,
      'fields': {
        if (a.categoryId != null) 'categoryID': a.categoryId,
        if (a.fundId != null) 'reservedFundID': a.fundId,
        if (a.fundId != null) 'reservedAmountMinor': a.reservedMinor,
      }
    }));
  }
  return found;
}

int reserveIn(Map<String, dynamic> doc, String account) {
  final data = Finances.fromDocument(doc);
  final f = data.reservedFunds.single;
  return reservedBalances(f.accountId!, f.amountMinor, fundEntries(f, data.transactions))![account] ?? 0;
}

int educationSpending(Map<String, dynamic> doc) =>
    FinanceCalculator(Finances.fromDocument(doc)).budgetProgress(DateTime(2026, 12)).where((b) => b.category.id == 'educacion').firstOrNull?.spentMinor ?? 0;

void main() {
  group('a new receipt of the same commitment', () {
    test('the payee is recognised although the reference changes; category and reserve as the last time', () {
      expect(payeeWords(receipt), {'academia', 'ficticia', 'madrid'});
      expect(samePayee(payeeWords(receipt), payeeWords(december)), isTrue);
      final doc = document();
      final balance = FinanceCalculator(Finances.fromDocument(doc)).balance(Finances.fromDocument(doc).account('domi')!);
      final found = applyAuto(doc);
      expect(found.map((a) => (a.transactionId, a.categoryId, a.fundId, a.reservedMinor, a.source)), [('dic', 'educacion', 'estudios', 97750, 'commitment')]);
      expect((row(doc, 'dic')['categoryID'], row(doc, 'dic')['reservedFundID'], row(doc, 'dic')['reservedAmountMinor']), ('educacion', 'estudios', 97750));
      expect(rows(doc), hasLength(5), reason: 'Nothing new is recorded');
      final data = Finances.fromDocument(doc);
      expect(FinanceCalculator(data).balance(data.account('domi')!), balance, reason: 'The bank balance is the bank\'s');
      expect(reserveIn(doc, 'domi'), 0, reason: 'The money moved for it is used');
      expect(educationSpending(doc), 0, reason: 'Paid with the reserve: not everyday spending, nor the budget');
      // A new download, a restart or another device: nothing applied twice.
      expect(applyAuto(doc), isEmpty);
    });

    test('a small change of amount still fits; a large one is asked, not applied', () {
      final close = document(amount: 99000, movedAmount: 99000);
      expect(applyAuto(close).single.categoryId, 'educacion');
      final far = document(amount: 150000);
      expect(applyAuto(far), isEmpty, reason: 'Something relevant changed: not assumed');
    });

    test('the category and the reserve are separate: without the money moved, only the category, and the gap is said', () {
      final doc = document(moved: false);
      final found = applyAuto(doc);
      expect((found.single.categoryId, found.single.fundId), ('educacion', null), reason: 'No money of the reserve in the paying account: never invented');
      expect(row(doc, 'dic')['reservedFundID'], isNull);
      final note = companionNotes(Finances.fromDocument(doc), now).where((n) => n.id == 'commitment:dic').single;
      expect(note.detail, contains('No tiene dinero en la cuenta que lo pagó'));
    });

    test('a later correction is followed; a commitment turned off is not applied', () {
      final doc = document();
      row(doc, 'nov')['categoryID'] = 'formacion';
      expect(applyAuto(document()..['transactions'] = rows(doc).map((r) => {...r}).toList()).single.categoryId, 'formacion');
      final key = commitments(Finances.fromDocument(doc)).firstWhere((c) => c.words.contains('academia')).key;
      expect(applyAuto(document(), disabled: {key}), isEmpty);
    });

    test('turned off on one device, off on the other (the shared learning), and back on', () async {
      final key = commitments(Finances.fromDocument(document())).firstWhere((c) => c.words.contains('academia')).key;
      final one = Learning();
      await one.setCommitment(key, enabled: false);
      final other = Learning()..adopt(mergeLearning(Learning().toShared(), one.toShared()));
      expect(other.commitmentsOff, {key});
      expect(other.toShared().toString(), isNot(contains('ACADEMIA')), reason: 'Only a hash reaches the cloud');
      await other.setCommitment(key, enabled: true);
      expect(Learning()..adopt(mergeLearning(one.toShared(), other.toShared())), isA<Learning>().having((l) => l.commitmentsOff, 'off', isEmpty));
    });

    test('another payee, or another account, is not the same commitment', () {
      final doc = document();
      row(doc, 'dic')['descriptionText'] = 'ADEUDO A SU CARGO // N 2026335000436816 GIMNASIO INVENTADO';
      expect(applyAuto(doc), isEmpty);
      final other = document();
      row(other, 'dic')['sourceAccountID'] = 'nomina';
      expect(applyAuto(other).where((a) => a.transactionId == 'dic'), isEmpty);
    });
  });

  group('the chat pays a saved charge with the reserve', () {
    AssistantSession session(Map<String, dynamic> doc, [List<Map<String, Object?>?> answers = const []]) {
      final queue = [...answers];
      var n = 0;
      return AssistantSession(
          newId: () => 'nuevo-${++n}',
          remote: answers.isEmpty
              ? null
              : (context) async {
                  final next = queue.isEmpty ? null : queue.removeAt(0);
                  return next == null ? (intent: null, error: 'network') : (intent: AssistantIntent.fromJson(next), error: null);
                });
    }

    Future<void> paid(AssistantSession s, AssistantReply r, Map<String, dynamic> doc, {required int covered}) async {
      expect(r, isA<AssistantPreview>(), reason: 'Not a new expense, nor a duplicate warning');
      final p = r as AssistantPreview;
      expect(p.title, startsWith('Pagar con la reserva'));
      expect(p.targetId, 'dic');
      expect(p.lines.firstWhere((l) => l.$1 == 'Reserva').$2, 'Dinero de los estudios');
      final data = Finances.fromDocument(doc);
      final balance = FinanceCalculator(data).balance(data.account('domi')!);
      final count = rows(doc).length;
      applyOperation(doc, s.confirm(p, data)!);
      final after = Finances.fromDocument(doc);
      expect(rows(doc).length, count, reason: 'No other expense');
      expect(FinanceCalculator(after).balance(after.account('domi')!), balance, reason: 'The bank balance is not discounted again');
      expect((row(doc, 'dic')['reservedFundID'], row(doc, 'dic')['reservedAmountMinor']), ('estudios', covered));
      expect(row(doc, 'dic')['bankEntryKey'], 'enable-entry:s:domi:dic', reason: 'Its identity and bank reference are kept');
      expect(s.confirm(p, after), isNull, reason: 'Confirmed twice, applied once');
      applyOperation(doc, s.undo(p, after, now)!);
      expect(row(doc, 'dic')['reservedFundID'], isNull, reason: 'Undone');
    }

    test('as on the phone: the interpreter reads a new expense; the saved receipt is paid with the reserve', () async {
      final doc = document();
      final s = session(doc, [
        {'kind': 'expense', 'concept': 'adeudo'},
      ]);
      final r = await s.say('El adeudo de la academia hay que sacarlo del dinero reservado', FinanceCalculator(Finances.fromDocument(doc)), now);
      await paid(s, r, doc, covered: 97750);
    });

    test('rules: the same, and «el de la academia de 977,50» when two charges fit', () async {
      final doc = document();
      rows(doc).add(tx('dic2', DateTime(2026, 11, 28), 'expense', 4000, 'ACADEMIA FICTICIA MATERIAL'));
      final s = session(doc);
      final calc = FinanceCalculator(Finances.fromDocument(doc));
      final q = await s.say('El recibo de la academia págalo con la reserva', calc, now) as AssistantQuestion;
      expect(q.options, hasLength(2), reason: 'Only those of that payee');
      final r = await s.say('El de la academia de 977,50', calc, now);
      await paid(s, r, doc, covered: 97750);
    });

    test('partial: only what the reserve has in the paying account is covered, and the rest is said', () async {
      final doc = document(movedAmount: 50000);
      final s = session(doc);
      final r = await s.say('El adeudo de 977,50 sácalo de la reserva', FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
      expect(r.lines.firstWhere((l) => l.$1 == 'Sin cubrir').$2, isNotEmpty);
      expect(r.effects.join(' '), contains('solo cuenta lo que ya está en Cuenta de recibos'));
      await paid(s, r, doc, covered: 50000);
    });

    test('no money of the reserve in the paying account: said where it is, nothing invented, nothing changed', () async {
      final doc = document(moved: false);
      final r = await session(doc).say('El adeudo de la academia hay que sacarlo del dinero reservado', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isA<AssistantMessage>().having((m) => m.text, 'text', allOf(contains('no invento'), contains('Cuenta de ahorro'))));
      expect(row(doc, 'dic')['reservedFundID'], isNull);
    });

    test('a new expense paid with a reserve is still a new expense', () async {
      final doc = document();
      final r = await session(doc).say('Apunta 30 € de libros pagados con la reserva', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isNot(isA<AssistantPreview>().having((p) => p.title, 'title', startsWith('Pagar con la reserva'))));
    });
  });

  group('Saveback and Round up', () {
    Map<String, dynamic> credits() {
      final doc = document();
      rows(doc).addAll([
        tx('a', DateTime(2026, 12, 1), 'income', 2438, 'Movimiento bancario', account: 'inv'),
        tx('b', DateTime(2026, 12, 1), 'income', 1215, 'Movimiento bancario', account: 'inv'),
      ]);
      return doc;
    }

    test('the bank text says nothing: nothing is assigned on its own (not by amount, sign or day)', () {
      final doc = credits();
      expect(applyAuto(doc).where((a) => a.transactionId == 'a' || a.transactionId == 'b'), isEmpty);
    });

    test('«el de 12,15 es el saveback»: without an investment account of that bank nothing is guessed; «el de 24,38 son intereses»: interest', () async {
      final doc = credits();
      final r = await AssistantSession(newId: () => 'x').say('El de 12,15 es el saveback', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isA<AssistantMessage>().having((m) => m.text, 'text', allOf(contains('cuenta de inversión'), contains('No he cambiado nada'))));
      expect(row(doc, 'b')['sourceAccountID'], 'inv');
      final s2 = AssistantSession(newId: () => 'y');
      final q = await s2.say('El de 24,38 son intereses', FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
      expect(q.targetId, 'a');
      applyOperation(doc, s2.confirm(q, Finances.fromDocument(doc))!);
      expect(row(doc, 'a')['categoryID'], 'intereses');
    });

    // The broker pays the Saveback into the plan: it never goes through the cash. Reported as a cash credit (December)
    // or as a cash debit moved to the investments (November), it becomes an income in the investment account.
    Map<String, dynamic> broker() {
      final doc = credits();
      (doc['institutions'] as List).add({'id': 'broker', 'name': 'Bróker Ficticio'});
      for (final a in (doc['accounts'] as List).cast<Map<String, dynamic>>()) {
        if (a['id'] == 'inv') a['institutionID'] = 'broker';
      }
      (doc['accounts'] as List).add({'id': 'valores', 'name': 'Cuenta de valores', 'typeRaw': 'investment', 'openingDate': 0, 'institutionID': 'broker'});
      rows(doc).add(tx('nov-sb', DateTime(2026, 11, 1), 'transfer', 271, 'Movimiento bancario', account: 'inv', to: 'valores'));
      return doc;
    }

    for (final (sentence, id, cashChange) in [('El de 12,15 es el saveback', 'b', -1215), ('El de 2,71 fue el saveback', 'nov-sb', 271)]) {
      test('«$sentence»: an income in the investment account, the cash as the broker says', () async {
        final doc = broker();
        final data = Finances.fromDocument(doc);
        final calc = FinanceCalculator(data);
        final cash = calc.balance(data.account('inv')!), invested = calc.balance(data.account('valores')!);
        final amount = (row(doc, id)['amountMinor'] as num).toInt();
        final income = calc.monthlySummary(DateTime(2026, id == 'b' ? 12 : 11)).incomeMinor;
        final s = AssistantSession(newId: () => 'x');
        final p = await s.say(sentence, calc, now) as AssistantPreview;
        expect(p.title, startsWith('Saveback'));
        expect(p.targetId, id);
        final count = rows(doc).length;
        applyOperation(doc, s.confirm(p, data)!);
        expect((row(doc, id)['typeRaw'], row(doc, id)['sourceAccountID'], row(doc, id)['destinationAccountID'], row(doc, id)['categoryID']),
            ('income', 'valores', null, 'recompensas'));
        expect(rows(doc).length, count, reason: 'Nothing new is recorded');
        expect(row(doc, id)['bankEntryKey'], isNotNull, reason: 'Its bank reference stays');
        final after = FinanceCalculator(Finances.fromDocument(doc));
        expect(after.balance(after.data.account('inv')!), cash + cashChange, reason: 'The cash as the broker says');
        expect(after.balance(after.data.account('valores')!), invested + (id == 'b' ? amount : 0), reason: 'The plan gets it (once)');
        expect(after.monthlySummary(DateTime(2026, id == 'b' ? 12 : 11)).incomeMinor, income + (id == 'b' ? 0 : amount), reason: 'Counted once, as a reward');
        applyOperation(doc, s.undo(p, after.data, now)!);
        expect(row(doc, id)['sourceAccountID'], 'inv', reason: 'Undone');
      });
    }

    test('as on the phone: «corrígeme el saveback del 1 de noviembre a la cuenta de valores», read as a change of account', () async {
      final doc = broker();
      rows(doc).add(tx('juego', DateTime(2026, 11, 1), 'expense', 4499, 'Tienda de juegos', account: 'inv'));
      final s = AssistantSession(
          newId: () => 'x',
          // The first sentence read as a change of the account; the answer, offline (the rules read it).
          remote: (context) async {
            final marker = RegExp(r'CUENTA_\d+').allMatches('${context['sentence']}').lastOrNull?.group(0);
            return marker == null ? (intent: null, error: 'network') : (intent: AssistantIntent.fromJson({'kind': 'editMovement', 'account': marker}), error: null);
          });
      final calc = FinanceCalculator(Finances.fromDocument(doc));
      final q = await s.say('Corrígeme el saveback del 1 de noviembre a la cuenta de valores', calc, now);
      expect(q, isA<AssistantQuestion>().having((q) => q.text, 'text', contains('Saveback')), reason: 'Only which one, on that day');
      final p = await s.say('2,71 del 1 de noviembre', calc, now) as AssistantPreview;
      expect(p.title, startsWith('Saveback'));
      applyOperation(doc, s.confirm(p, Finances.fromDocument(doc))!);
      expect((row(doc, 'nov-sb')['typeRaw'], row(doc, 'nov-sb')['sourceAccountID'], row(doc, 'nov-sb')['destinationAccountID']), ('income', 'valores', null));
    });

    test('identified as Saveback in the operation card: the same move (shared function)', () {
      final doc = broker();
      final data = Finances.fromDocument(doc);
      final t = data.transactions.firstWhere((t) => t.id == 'b');
      expect(savebackAccount(t, data)?.id, 'valores');
      applyOperation(doc, savebackOperation(t, data, now)!);
      final moved = Finances.fromDocument(doc).transactions.firstWhere((t) => t.id == 'b');
      expect((moved.type, moved.sourceAccountId), (TransactionType.income, 'valores'));
      expect(savebackOperation(moved, Finances.fromDocument(doc), now), isNull, reason: 'Already there: nothing to change twice');
    });

    test('a Round up is own money: never a new income; with its other side it is a transfer between own accounts', () async {
      final doc = credits();
      final r = await AssistantSession(newId: () => 'x').say('El de 24,38 es el round up', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isA<AssistantMessage>().having((m) => m.text, 'text', contains('no lo cuento como un ingreso nuevo')));
      expect(row(doc, 'a')['categoryID'], isNull);
      rows(doc).add(tx('redondeo', DateTime(2026, 12, 1), 'expense', 2438, 'Redondeo tarjeta', account: 'nomina'));
      final s = AssistantSession(newId: () => 'y');
      final p = await s.say('El de 24,38 es el round up', FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
      expect(p.title, startsWith('Transferencia entre tus cuentas'));
      final income = FinanceCalculator(Finances.fromDocument(doc)).monthlySummary(DateTime(2026, 12)).incomeMinor;
      applyOperation(doc, s.confirm(p, Finances.fromDocument(doc))!);
      expect(FinanceCalculator(Finances.fromDocument(doc)).monthlySummary(DateTime(2026, 12)).incomeMinor, income - 2438, reason: 'Not counted as income');
    });
  });
}
