// Fictitious data only. A credit turned into a transfer in the form (1 December 2026). Seen on a phone: a bank credit
// of an investment account, edited to «Traspaso», kept its account as the origin: the money the bank said came in
// was counted as leaving (−x where the bank says +x). Now the account becomes where the transfer arrives and the
// origin is asked. As administrator and as an encrypted guest; what is stored is checked.
import 'package:doblon/banking.dart' show referenceSeconds;
import 'package:doblon/finance.dart';
import 'package:doblon/models.dart';
import 'package:doblon/screens/transaction_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_screens_test.dart' as screens show app, repository, settle;
import 'commitments_test.dart' as commitment show document, tx;

Map<String, dynamic> document() {
  final doc = commitment.document();
  (doc['transactions'] as List).add(commitment.tx('abono', DateTime(2026, 12, 1), 'income', 1215, 'Movimiento bancario', account: 'inv'));
  return doc;
}

void main() {
  for (final encrypted in [false, true]) {
    testWidgets('${encrypted ? 'guest' : 'administrator'}: a bank credit turned into a transfer arrives in its account; its origin is asked', (tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await screens.repository(tester, encrypted, document(), 'direction');
      final before = FinanceCalculator(repo.finances!);
      final inv = before.balance(repo.finances!.account('inv')!), nomina = before.balance(repo.finances!.account('nomina')!);
      final credit = repo.finances!.transactions.firstWhere((t) => t.id == 'abono');
      await tester.pumpWidget(screens.app(TransactionFormScreen(repository: repo, editing: credit), Brightness.dark, 1));
      await screens.settle(tester, 5);

      await tester.tap(find.text('Traspaso'));
      await screens.settle(tester, 3);
      expect(find.text('El dinero entró en Cuenta de ahorro: elige de qué cuenta salió.'), findsOneWidget);
      // Back to an income: the account is where it was.
      await tester.tap(find.text('Ingreso'));
      await screens.settle(tester, 3);
      expect(find.textContaining('elige de qué cuenta salió'), findsNothing);
      await tester.tap(find.text('Traspaso'));
      await screens.settle(tester, 3);

      await tester.tap(find.byKey(const ValueKey('desde-transfer-null')));
      await screens.settle(tester, 3);
      await tester.tap(find.text('Cuenta nómina').last);
      await screens.settle(tester, 3);
      await tester.ensureVisible(find.text('Guardar cambios'));
      await tester.tap(find.text('Guardar cambios'));
      Transaction saved() => repo.finances!.transactions.firstWhere((t) => t.id == 'abono');
      for (var i = 0; i < 200 && saved().type != TransactionType.transfer; i++) {
        await screens.settle(tester, 2);
      }
      expect((saved().type, saved().sourceAccountId, saved().destinationAccountId), (TransactionType.transfer, 'nomina', 'inv'));
      final after = FinanceCalculator(repo.finances!);
      expect(after.balance(repo.finances!.account('inv')!), inv, reason: 'The bank\'s +12,15 still comes in');
      expect(after.balance(repo.finances!.account('nomina')!), nomina - 1215, reason: 'It left the account chosen as origin');
      expect(referenceSeconds(saved().date), referenceSeconds(credit.date));
    });
  }
}
