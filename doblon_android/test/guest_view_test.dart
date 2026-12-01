// Fictitious data only. The same actions for everyone, less text for a guest (1 December 2026): the administrator
// sees every effect of a chat card and the training card of each movement; a guest sees the first effect with the rest
// under «Ver detalle», and the identification card only in an account that has its investment account, without
// the training texts.
import 'package:doblon/learning.dart';
import 'package:doblon/models.dart';
import 'package:doblon/screens/assistant_screen.dart';
import 'package:doblon/screens/transaction_detail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_screens_test.dart' as screens show app, repository, settle, waitFor;
import 'own_transfers_test.dart' as own show phoneDocument;

/// The phone's case, with the investment account of the same bank as the current account of «Inversión».
Map<String, dynamic> document() {
  final doc = own.phoneDocument();
  (doc['institutions'] as List).add({'id': 'broker', 'name': 'Bróker Ficticio'});
  for (final a in (doc['accounts'] as List).cast<Map<String, dynamic>>()) {
    if (a['id'] == 'inversion') a['institutionID'] = 'broker';
  }
  (doc['accounts'] as List).add({'id': 'valores', 'name': 'Cuenta de valores', 'typeRaw': 'investment', 'openingDate': 0, 'institutionID': 'broker'});
  return doc;
}

void main() {
  for (final encrypted in [false, true]) {
    final who = encrypted ? 'guest' : 'administrator';
    testWidgets('$who: the chat card shows ${encrypted ? 'its first effect and the rest folded' : 'every effect'}; confirming is the same', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await screens.repository(tester, encrypted, document(), 'guestview');
      await tester.pumpWidget(screens.app(AssistantScreen(repository: repo, clock: () => DateTime(2026, 11, 30, 9)), Brightness.dark, 1));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'El de 28 de noviembre de 150 es una transferencia');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await screens.waitFor(tester, find.textContaining('Transferencia entre tus cuentas'));
      final patrimony = find.textContaining('Tu patrimonio no cambia');
      expect(find.textContaining('Los dos apuntes quedan como una sola transferencia'), findsOneWidget, reason: 'The main effect, always');
      if (encrypted) {
        expect(patrimony, findsNothing);
        await tester.ensureVisible(find.text('Ver detalle'));
        await tester.tap(find.text('Ver detalle'));
        await screens.settle(tester, 3);
        expect(patrimony, findsOneWidget, reason: 'Still there, one tap away');
      } else {
        expect(find.text('Ver detalle'), findsNothing);
        expect(patrimony, findsOneWidget);
      }
      final before = repo.finances!.transactions.length;
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await screens.waitFor(tester, find.text('Guardado'));
      expect(repo.finances!.transactions.length, before - 1, reason: 'The same action for everyone');
    });

    testWidgets('$who: the identification card ${encrypted ? 'only where it means something, without training texts' : 'with its training tools'}', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await screens.repository(tester, encrypted, document(), 'guestcard');
      repo.learning ??= Learning();
      String idOf(String account) =>
          repo.finances!.transactions.firstWhere((t) => t.sourceAccountId == account && t.type != TransactionType.transfer && t.isBanking).id;

      // A movement of the broker's current account (it has its investment account).
      await tester.pumpWidget(screens.app(TransactionDetailScreen(repository: repo, transactionId: idOf('inversion')), Brightness.light, 1));
      await screens.settle(tester, 10);
      if (encrypted) {
        expect(find.text('¿Qué es este movimiento?'), findsOneWidget);
        expect(find.text('Identificar operación'), findsOneWidget);
        expect(find.text('La IA aprende de lo que confirmas'), findsNothing);
        expect(find.text('Aplicar correcciones aprendidas'), findsNothing);
      } else {
        expect(find.text('Reconocimiento de inversión'), findsOneWidget);
        expect(find.text('Aplicar correcciones aprendidas'), findsOneWidget);
      }

      // A movement of an ordinary account: nothing to identify for a guest.
      await tester.pumpWidget(screens.app(TransactionDetailScreen(repository: repo, transactionId: idOf('nomina')), Brightness.light, 1));
      await screens.settle(tester, 10);
      expect(find.text('Identificar operación'), encrypted ? findsNothing : findsOneWidget);
    });
  }
}
