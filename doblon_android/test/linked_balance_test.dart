// Fictitious data only. A linked account whose bank sends no balance (1 December 2026): Trade Republic sends the
// movements but no balance, so only its own app says the real one. The account's detail did not offer «Actualizar
// saldo» for any linked account, and a gap could not be fixed there. Now it does when the bank sends no balance,
// and still does not when the bank reports it (the bank's balance is the truth there).
import 'package:doblon/banking.dart' show referenceSeconds, stableUuid;
import 'package:doblon/models.dart';
import 'package:doblon/screens/accounts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' show app, repositoryWith;

Finances data({required bool bankBalance}) => Finances.fromDocument({
      'accounts': [
        {'id': 'broker', 'name': 'Bróker ficticio', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 100000, 'bankIdentityKey': 'enable:broker'},
      ],
      'snapshots': [
        if (bankBalance)
          {
            'id': stableUuid('enable:broker|booked-balance'),
            'date': referenceSeconds(DateTime.now()),
            'balanceMinor': 100000,
            'sourceRaw': 'bankAPI',
            'accountID': 'broker',
          },
      ],
      'transactions': <dynamic>[],
    });

void main() {
  testWidgets('a linked account without the bank\'s balance can be adjusted by hand; with it, it cannot', (tester) async {
    await tester.pumpWidget(app(AccountDetailScreen(repository: repositoryWith(data(bankBalance: false)), accountId: 'broker')));
    await tester.pumpAndSettle();
    expect(find.text('Actualizar saldo'), findsOneWidget);
    expect(find.textContaining('Este banco no envía el saldo'), findsOneWidget);

    await tester.pumpWidget(app(AccountDetailScreen(repository: repositoryWith(data(bankBalance: true)), accountId: 'broker')));
    await tester.pumpAndSettle();
    expect(find.text('Actualizar saldo'), findsNothing, reason: 'The bank reports it');
  });
}
