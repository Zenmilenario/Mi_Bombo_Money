// Fictitious data only. One classification for the whole app (1 December 2026). Before, each place decided a category
// its own way: the download (the person's rule, history and recurring payments), the proposals of the form, the
// movement's detail, «Aplicar las propuestas», the CSV import and the chat (model, then brands), and only the chat
// also used the meaning of the concept. This file fixes, with the same data, what every path returns, so the
// unification changes only what it means to change: the meaning of the concept is now the last proposal everywhere,
// and nothing that was applied or proposed before changes.
import 'package:doblon/assistant.dart';
import 'package:doblon/auto_category.dart';
import 'package:doblon/banking.dart' show referenceSeconds;
import 'package:doblon/finance.dart';
import 'package:doblon/learning.dart';
import 'package:doblon/models.dart';
import 'package:doblon/screens/transaction_detail.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' show app, repositoryWith;

final now = DateTime(2026, 12, 1, 9);

Map<String, dynamic> _tx(String id, int day, String text, int amount, {String? category, String type = 'expense', bool bank = true}) => {
      'id': id,
      'date': referenceSeconds(DateTime(2026, 11, day)),
      'typeRaw': type,
      'amountMinor': amount,
      'descriptionText': text,
      'sourceAccountID': 'cuenta',
      'categoryID': category,
      'bankEntryKey': bank ? 'enable-entry:s:a:$id' : null,
    };

/// A person with a rule, a history, a recurring receipt and movements the model, a brand or the meaning may classify.
Map<String, dynamic> document() => {
      'formatVersion': 2,
      for (final key in ['cards', 'budgets', 'recurringBudgets', 'goals', 'importBatches', 'recurringMovements', 'reservedFunds', 'snapshots', 'installmentPlans', 'institutions'])
        key: <dynamic>[],
      'categoryRules': [
        {'id': 'r1', 'phrase': 'gimnasio luna', 'transactionTypeRaw': 'expense', 'isActive': true, 'categoryID': 'deporte', 'updatedAt': 0},
      ],
      'categories': [
        for (final (id, name, kind) in [
          ('super', 'Supermercado', 'expense'),
          ('rest', 'Restaurantes', 'expense'),
          ('deporte', 'Deporte', 'expense'),
          ('educacion', 'Educación', 'expense'),
          ('mascotas', 'Mascotas', 'expense'),
          ('ropa', 'Ropa', 'expense'),
          ('tecnologia', 'Tecnología', 'expense'),
          ('ocio', 'Ocio', 'expense'),
          ('sueldo', 'Nómina', 'income'),
        ])
          {'id': id, 'name': name, 'kindRaw': kind},
      ],
      'accounts': [
        {'id': 'cuenta', 'name': 'Cuenta ficticia', 'typeRaw': 'checking', 'openingDate': 0, 'openingBalanceMinor': 500000, 'bankIdentityKey': 'enable:a'},
      ],
      'transactions': [
        // History: the same concept twice, always «Restaurantes».
        _tx('h1', 2, 'BAR PLAZA FICTICIA', 1200, category: 'rest'),
        _tx('h2', 9, 'BAR PLAZA FICTICIA', 1500, category: 'rest'),
        // A recurring receipt decided once (its reference changes every month).
        _tx('c1', 3, 'ADEUDO // N 2026306001 ACADEMIA INVENTADA SL', 9000, category: 'educacion'),
        // Without category: what each path does with them.
        _tx('n1', 20, 'GIMNASIO LUNA CUOTA', 3000),
        _tx('n2', 21, 'BAR PLAZA FICTICIA', 1800),
        _tx('n3', 28, 'ADEUDO // N 2026335009 ACADEMIA INVENTADA SL', 9000),
        _tx('n4', 22, 'COMPRA MERCADONA 1234', 4500),
        _tx('n5', 23, 'Fruteria La Huerta Ficticia', 840),
        _tx('n6', 24, 'Veterinario Patas Inventado', 3500),
        _tx('n7', 25, 'Pago Ficticio XJ-77', 1200),
      ],
    };

/// Concepts asked to the proposal (form, detail, review, CSV import, chat).
const texts = [
  ('COMPRA MERCADONA 1234', TransactionType.expense),
  ('Fruteria La Huerta Ficticia', TransactionType.expense),
  ('Veterinario Patas Inventado', TransactionType.expense),
  ('Zapatillas de correr', TransactionType.expense),
  ('Pago Ficticio XJ-77', TransactionType.expense),
  ('Abono nómina noviembre', TransactionType.income),
];

void main() {
  final data = Finances.fromDocument(document());

  test('the download applies only the person\'s own evidence: rule, history, recurring payment (unchanged)', () {
    expect([for (final a in autoCategories(data)) (a.transactionId, a.categoryId, a.source)]..sort((a, b) => a.$1.compareTo(b.$1)), [
      ('n1', 'deporte', 'rule'),
      ('n2', 'rest', 'history'),
      ('n3', 'educacion', 'commitment'),
    ]);
  });

  test('one proposal for a concept: model, then brand, then what the concept means; nothing invented', () async {
    final learning = Learning();
    final got = [for (final (text, type) in texts) (await learning.categoryProposal(text, type, data))];
    // Before the unification only the first one had a proposal (the model); the others had none, although the chat
    // proposed them by their meaning. Now every place proposes the same; what had a proposal keeps it.
    expect([for (final p in got) (p?.categoryId, p?.source)], [
      ('super', 'model'), // unchanged
      ('super', 'meaning'), // new (was none)
      ('mascotas', 'meaning'), // new (was none)
      ('ropa', 'meaning'), // new (was none)
      (null, null), // unchanged: nothing says what it is
      ('sueldo', 'meaning'), // new (was none)
    ]);
  });

  test('the meaning respects what is not a purchase (as brands do); the metrics count it only once used', () async {
    expect(meaningProposal('BIZUM DE MERCADONA COMPAÑERO', TransactionType.expense, data), isNull);
    expect(meaningProposal('Transferencia a la frutería', TransactionType.expense, data), isNull);
    expect(meaningProposal('Abono nómina noviembre', TransactionType.income, data)?.categoryId, 'sueldo');
    final before = CategoryMetrics.of([
      {'accepted': {'model': 1, 'brand': 0}, 'corrected': {'model': 0, 'brand': 0}, 'manual': 0, 'categories': {}},
    ]).toCsv();
    expect(before, isNot(contains('Significado')), reason: 'The shared format is unchanged until the meaning is counted');
    final after = CategoryMetrics.of([
      {'accepted': {'model': 1, 'brand': 0, 'meaning': 2}, 'corrected': {'model': 0, 'brand': 0, 'meaning': 1}, 'manual': 0, 'categories': {}},
    ]).toCsv();
    expect(after, contains('Origen;Significado del concepto;2;1'));
  });

  test('the chat proposes exactly what the rest of the app proposes, after the person\'s own evidence', () async {
    final learning = Learning();
    final s = AssistantSession(
        newId: () => 'x',
        applyEvidence: (ids) async => [for (final a in autoCategories(data)) if (ids.contains(a.transactionId)) a],
        propose: (text, type) async {
          final p = await learning.categoryProposal(text, type, data);
          return p == null ? null : (p.categoryId, p.source);
        });
    final r = await s.say('Ponles categoría a los sin categoría', FinanceCalculator(data), now) as AssistantPreview;
    final items = {for (final i in r.items) i.transaction.id: (i.categoryId, i.source)};
    expect(items, {
      'n1': ('deporte', 'rule'),
      'n2': ('rest', 'history'),
      'n3': ('educacion', 'commitment'),
      'n4': ('super', 'model'),
      'n5': ('super', 'meaning'),
      'n6': ('mascotas', 'meaning'),
      'n7': (null, null),
    });
    // The same session without the learning (rules only, offline): the meaning still proposes.
    final offline = AssistantSession(newId: () => 'y');
    final o = await offline.say('Ponles categoría a los sin categoría', FinanceCalculator(data), now) as AssistantPreview;
    expect({for (final i in o.items) if (i.categoryId != null) i.transaction.id: i.source}, containsPair('n5', 'meaning'));
  });

  testWidgets("the movement's detail offers the same proposal, saying where it comes from", (tester) async {
    runTraining = <T>(T Function() work) async => work(); // the model trains here, not in another isolate
    final repo = repositoryWith(Finances.fromDocument(document()))..learning = Learning();
    await tester.pumpWidget(app(TransactionDetailScreen(repository: repo, transactionId: 'n6')));
    for (var i = 0; i < 20 && find.textContaining('Usar propuesta').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.text('Usar propuesta por el concepto: Mascotas'), findsOneWidget);
    await tester.pumpWidget(app(TransactionDetailScreen(repository: repo, transactionId: 'n7')));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.textContaining('Usar propuesta'), findsNothing, reason: 'Nothing says what it is: nothing is proposed');
  });
}
