// Fictitious data only. The screens of what Don Bigotes shows (30 November 2026), as administrator and as an encrypted
// guest, light and dark, with the keyboard open and large text:
//  - movements in a chat answer were a title and an unsigned amount: an income, an expense and a transfer looked
//    alike until opened. Each row now says its kind in words, the signed amount, day, account (origin → destination),
//    category or «Sin categoría»;
//  - «Ver» on «Cargo previsto: …» only opened the Cuentas tab. It opens that due date of that periodic movement, with
//    its state and actions; opening it writes nothing.
import 'dart:io';

import 'package:doblon/automation.dart';
import 'package:doblon/banking.dart' show referenceSeconds;
import 'package:doblon/data.dart';
import 'package:doblon/edits.dart';
import 'package:doblon/finance.dart';
import 'package:doblon/models.dart' show TransactionType;
import 'package:doblon/presentation.dart';
import 'package:doblon/screens/assistant_screen.dart';
import 'package:doblon/screens/manage.dart';
import 'package:doblon/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_explained_test.dart' as explained;
import 'forecast_profiles_test.dart' as profiles show Cloud;
import 'own_transfers_test.dart' as own show phoneDocument;
import 'commitments_test.dart' as commitment show document;

final now = explained.now;

Map<String, dynamic> document() {
  final doc = explained.document();
  applyOperation(
      doc,
      upsertOperation(
          'recurringMovements',
          {
            'id': 'aportacion',
            'name': 'Aportación a cuenta de valores',
            'typeRaw': 'transfer',
            'amountMinor': 15000,
            'descriptionText': 'Aportación',
            'frequencyRaw': 'monthly',
            'interval': 1,
            'nextDueDate': referenceSeconds(DateTime(2026, 12, 2)),
            'isActive': true,
            'postsAutomatically': false,
            'sourceAccountID': 'corriente',
            'destinationAccountID': 'valores',
          },
          create: true));
  return doc;
}

Future<void> settle(WidgetTester tester, [int rounds = 20]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
    await settle(tester, 2);
  }
  await settle(tester, 5);
}

Future<FinanceRepository> repository(WidgetTester tester, bool encrypted, [Map<String, dynamic>? doc, String user = 'fictitious']) async {
  final cloud = profiles.Cloud(encrypted ? '$user-guest' : '$user-admin', encrypted: encrypted, document: doc ?? document());
  late FinanceRepository repo;
  await tester.runAsync(() async {
    await cloud.prepare();
    FlutterSecureStorage.setMockInitialValues(cloud.secureStorage);
    final dir = await Directory.systemTemp.createTemp('doblon-screens');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException catch (_) {}
    });
    final client = await cloud.client();
    addTearDown(client.dispose);
    repo = FinanceRepository(store: LocalStore(dir), cloudClient: client);
    addTearDown(repo.dispose);
    await repo.refresh();
  });
  expect(repo.isAdministrator, !encrypted);
  return repo;
}

Widget app(Widget home, Brightness brightness, double scale, {double keyboard = 0}) => MaterialApp(
      theme: doblonTheme(brightness),
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), viewInsets: EdgeInsets.only(bottom: keyboard)),
        child: child!,
      ),
      home: home,
    );

void main() {
  for (final encrypted in [false, true]) {
    for (final (brightness, scale, keyboard) in [(Brightness.dark, 1.0, 0.0), (Brightness.light, 1.0, 300.0), (Brightness.dark, 2.0, 300.0)]) {
      final who = encrypted ? 'guest' : 'administrator';
      testWidgets('$who, ${brightness.name}, text ×$scale${keyboard > 0 ? ', keyboard open' : ''}: each movement says its kind, sign, day, account and category',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final repo = await repository(tester, encrypted);
        await tester.pumpWidget(app(AssistantScreen(repository: repo, clock: () => now), brightness, scale, keyboard: keyboard));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'Dime los últimos cuatro movimientos sin categoría');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await waitFor(tester, find.textContaining('Ingreso', findRichText: true));
        expect(tester.takeException(), isNull, reason: 'Nothing overflows');
        String rich(String id) => find
            .byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains(id))
            .evaluate()
            .map((e) => (e.widget as Semantics).properties.label!)
            .join();
        expect(rich('Ingreso de ${money(437800, signed: true)}'), isNotEmpty);
        expect(rich('Gasto de ${money(-437796, signed: true)}'), isNotEmpty);
        expect(find.text(money(437800, signed: true)), findsOneWidget, reason: 'The income with its +');
        expect(find.text(money(-437796, signed: true)), findsOneWidget, reason: 'The expense with its −');
        expect(find.textContaining('Ingreso · 25 nov · Cuenta diaria', findRichText: true), findsOneWidget);
        expect(find.textContaining('Gasto · 25 nov · Cuenta diaria', findRichText: true), findsWidgets);
        expect(find.text('Sin categoría'), findsWidgets);
        // The last row is reached above the box to write, keyboard open or not.
        final last = find.textContaining('Alimentacion Xu');
        await tester.ensureVisible(last.first);
        await settle(tester, 3);
        final field = tester.getTopLeft(find.byType(TextField)).dy;
        expect(tester.getBottomLeft(last.first).dy, lessThanOrEqualTo(field));
        // A transfer says it is one, with origin and destination, and no category is asked of it.
        await tester.pumpWidget(app(AssistantScreen(key: const ValueKey('nueva'), repository: repo, clock: () => now), brightness, scale, keyboard: keyboard));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'Enséñame los movimientos de noviembre');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await waitFor(tester, find.textContaining('Transferencia · 28 nov · Cuenta diaria → Cartera ficticia', findRichText: true));
        expect(find.text(money(15000)), findsWidgets, reason: 'A transfer is not an expense: no sign');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('${encrypted ? 'guest' : 'administrator'}: «el de 28 de noviembre de 150 es una transferencia» shows both sides and joins them once', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await repository(tester, encrypted, own.phoneDocument(), 'transfers');
      int count() => repo.finances!.transactions.length;
      final before = count();
      final balance = repo.finances!.accounts.map((a) => FinanceCalculator(repo.finances!).balance(a)).toList();
      await tester.pumpWidget(app(AssistantScreen(repository: repo, clock: () => now), Brightness.dark, 1));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'El de 28 de noviembre de 150 es una transferencia');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await waitFor(tester, find.textContaining('Transferencia entre tus cuentas'));
      bool shows(String text) => find.byType(Text).evaluate().any((e) => ((e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText() ?? '').contains(text));
      expect(shows('Desde: Nómina + uso corriente'), isTrue);
      expect(shows('A: Inversión + rentabilidad'), isTrue);
      // A guest sees the main effect and the rest one tap away, under «Ver detalle».
      if (encrypted) {
        expect(shows('Ingresos de noviembre'), isFalse);
        await tester.ensureVisible(find.text('Ver detalle'));
        await tester.tap(find.text('Ver detalle'));
        await settle(tester, 3);
      }
      expect(shows('Ingresos de noviembre'), isTrue, reason: 'The effect before and after');
      expect(find.textContaining('¿De qué importe'), findsNothing);
      expect(count(), before, reason: 'Nothing changes before confirming');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await waitFor(tester, find.text('Guardado'));
      expect(count(), before - 1);
      expect(repo.finances!.transactions.where((t) => t.type == TransactionType.transfer && t.amountMinor == 15000), hasLength(1));
      expect(repo.finances!.accounts.map((a) => FinanceCalculator(repo.finances!).balance(a)).toList(), balance, reason: 'Each account keeps its −/+ 150 €');
    });

    testWidgets('${encrypted ? 'guest' : 'administrator'}: «el adeudo … sacarlo del dinero reservado» pays the saved receipt, never a new expense', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await repository(tester, encrypted, commitment.document(), 'reserve');
      final count = repo.finances!.transactions.length;
      final balance = FinanceCalculator(repo.finances!).balance(repo.finances!.account('domi')!);
      await tester.pumpWidget(app(AssistantScreen(repository: repo, clock: () => DateTime(2026, 12, 1, 9)), Brightness.light, 1));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'El adeudo de la academia hay que sacarlo del dinero reservado');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await waitFor(tester, find.textContaining('Pagar con la reserva'));
      expect(find.textContaining('¿De cuánto ha sido el gasto?'), findsNothing);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await waitFor(tester, find.text('Guardado'));
      final dic = repo.finances!.transactions.firstWhere((t) => t.id == 'dic');
      expect((dic.reservedFundId, dic.reservedAmountMinor), ('estudios', 97750));
      expect(repo.finances!.transactions.length, count, reason: 'No other expense');
      expect(FinanceCalculator(repo.finances!).balance(repo.finances!.account('domi')!), balance);
    });

    testWidgets('${encrypted ? 'guest' : 'administrator'}: «Ver» on a planned charge opens that due date; opening writes nothing, recording once does',
        (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = await repository(tester, encrypted);
      final note = companionNotes(repo.finances!, now).firstWhere((n) => n.id.startsWith('recurring:'));
      final parts = note.id.split(':');
      final due = DateTime.fromMillisecondsSinceEpoch(int.parse(parts[2]));
      final count = repo.finances!.transactions.length;
      await tester.pumpWidget(app(RecurringDueScreen(repository: repo, ruleId: parts[1], due: due, clock: () => now), Brightness.dark, 1.3));
      await settle(tester, 5);
      expect(tester.takeException(), isNull);
      for (final text in ['Aportación a cuenta de valores', 'Transferencia', 'Pendiente', 'Cuenta diaria', 'Cartera ficticia', money(15000)]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(find.textContaining('2 de diciembre'), findsOneWidget);
      expect(repo.finances!.transactions.length, count, reason: 'Opening it records nothing');

      // The transfer of the 28th could be it: offered to reconcile, never assumed.
      expect(find.text('¿Ya está en tus movimientos?'), findsOneWidget);
      expect(find.text('Es este'), findsOneWidget);
      await tester.ensureVisible(find.text('No está: registrarlo'));
      await tester.tap(find.text('No está: registrarlo'));
      await waitFor(tester, find.text('Ya registrado'));
      expect(repo.finances!.transactions.where((t) => t.recurringMovementId == 'aportacion').length, 1);
      expect(repo.finances!.transactions.length, count + 1);
      expect(find.text('No está: registrarlo'), findsNothing, reason: 'It cannot be recorded twice');
      expect(companionNotes(repo.finances!, now).where((n) => n.id.startsWith('recurring:')), isEmpty, reason: 'The notice is updated');

      await tester.pumpWidget(app(RecurringDueScreen(repository: repo, ruleId: 'borrada', due: due), Brightness.light, 1));
      await settle(tester, 3);
      expect(find.textContaining('ya no existe'), findsOneWidget);
    });
  }
}
