// Fictitious data only. What the person explains about saved movements (30 November 2026). Seen on a phone:
//  - «El movimiento de 4.377,96 es la compra de un ordenador» found the movement and then asked «¿Qué cambio?»;
//    answering «La categoría» proposed «Vivienda» and also renamed it «Ordenador». The interpreter only sees
//    categories as markers (their names are masked), so a category it picks on its own is a guess, and its concept
//    was written as the movement's new concept although only the category was asked;
//  - «Y el ingreso de 4.378 € es del préstamo asociado al ordenador» asked «¿De qué importe es el movimiento?»: the
//    amount came as the one to find the movement by, and only the amount to set was looked at.
// Each turn checks the state (the draft, what confirming saves, the document after applying it), not only words.
import 'package:doblon/assistant.dart';
import 'package:doblon/automation.dart';
import 'package:doblon/banking.dart' show referenceSeconds;
import 'package:doblon/edits.dart';
import 'package:doblon/finance.dart';
import 'package:doblon/installments.dart';
import 'package:doblon/models.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 30, 9);

Map<String, dynamic> _tx(String id, String text, int amount, String type, DateTime date, {String account = 'corriente', String? to, String? category}) => {
      'id': id,
      'date': referenceSeconds(date),
      'typeRaw': type,
      'amountMinor': amount,
      'descriptionText': text,
      'sourceAccountID': account,
      'destinationAccountID': to,
      'categoryID': category,
      'bankEntryKey': 'banco-$id',
    };

Map<String, dynamic> _cat(String id, String name, String kind) => {'id': id, 'name': name, 'kindRaw': kind};

/// A person with a computer bought with a loan (both on the 25th), a transfer to their investments, small expenses and
/// two loans recorded. [technology] false: no «Tecnología» category; [informatics]: two equally valid ones.
Map<String, dynamic> document({bool technology = true, bool informatics = false}) {
  final doc = <String, dynamic>{
    'formatVersion': 2,
    for (final key in ['cards', 'categoryRules', 'budgets', 'recurringBudgets', 'goals', 'importBatches', 'recurringMovements', 'reservedFunds', 'snapshots', 'installmentPlans'])
      key: <dynamic>[],
    'institutions': [
      {'id': 'b1', 'name': 'Banco Ficticio'}
    ],
    'accounts': [
      {'id': 'corriente', 'name': 'Cuenta diaria', 'typeRaw': 'checking', 'institutionID': 'b1', 'openingDate': referenceSeconds(DateTime(2026)), 'openingBalanceMinor': 900000},
      {'id': 'valores', 'name': 'Cartera ficticia', 'typeRaw': 'investment', 'institutionID': 'b1', 'openingDate': referenceSeconds(DateTime(2026))},
    ],
    'categories': [
      _cat('compras', 'Compras', 'expense'),
      if (technology) _cat('tecnologia', 'Tecnología', 'expense'),
      if (informatics) _cat('informatica', 'Informática', 'expense'),
      _cat('vivienda', 'Vivienda', 'expense'),
      _cat('ocio', 'Ocio', 'expense'),
      _cat('mascotas', 'Mascotas', 'expense'),
      _cat('educacion', 'Educación', 'expense'),
      _cat('muebles', 'Muebles y decoración', 'expense'),
      _cat('ropa', 'Ropa', 'expense'),
      _cat('otros', 'Otros ingresos', 'income'),
    ],
    'transactions': [
      _tx('pc', 'Movimiento bancario', 437796, 'expense', DateTime(2026, 11, 25)),
      _tx('prestamo', 'Movimiento bancario', 437800, 'income', DateTime(2026, 11, 25)),
      _tx('traspaso', 'Aportación', 15000, 'transfer', DateTime(2026, 11, 28), to: 'valores'),
      _tx('super', 'Alimentacion Xu', 630, 'expense', DateTime(2026, 11, 29)),
      _tx('vet', 'Clinica Patitas', 8990, 'expense', DateTime(2026, 10, 3), category: 'ocio'),
      _tx('chaqueta', 'Tienda Norte', 12000, 'expense', DateTime(2026, 10, 4), category: 'ocio'),
      _tx('sofa', 'Muebles Sur', 45000, 'expense', DateTime(2026, 10, 5), category: 'ocio'),
      _tx('matricula', 'Centro Uno', 30000, 'expense', DateTime(2026, 10, 6), category: 'ocio'),
      _tx('portatil', 'Electro Este', 99900, 'expense', DateTime(2026, 10, 7), category: 'ocio'),
    ],
  };
  for (final (id, name) in [('plan-pc', 'Préstamo ordenador'), ('plan-coche', 'Préstamo coche')]) {
    final plan = InstallmentPlan(
        id: id, name: name, kind: InstallmentKind.loan, totalMinor: 480000, schedule: buildSchedule(480000, 24, DateTime(2026, 12, 5))!, accountId: 'corriente');
    applyOperation(doc, savePlanOperation(plan: plan, create: true, data: Finances.fromDocument(doc), now: now));
  }
  return doc;
}

/// The interpreter, answering what it is given; an answer may read the masked context (to use a marker it received).
class FakeModel {
  FakeModel(this.answers);
  final List<Object?> answers;
  final received = <Map<String, Object?>>[];
  Future<RemoteInterpretation> call(Map<String, Object?> context) async {
    received.add(context);
    var next = answers.isEmpty ? null : answers.removeAt(0);
    if (next is Map<String, Object?> Function(Map<String, Object?>)) next = next(context);
    return next == null ? (intent: null, error: 'network') : (intent: AssistantIntent.fromJson(next as Map<String, Object?>), error: null);
  }
}

/// The marker of a category the context carries (in the sentence or the history), as the interpreter receives it.
String marker(Map<String, Object?> context) =>
    RegExp(r'CATEGORIA_\d+').firstMatch('${context['sentence']} ${context['history']}')!.group(0)!;

/// The marker of the amount the sentence says (the movements on screen take the first ones).
String amountSaid(Map<String, Object?> context) => RegExp(r'N\d+').firstMatch('${context['sentence']}')!.group(0)!;

AssistantSession session([FakeModel? model]) {
  var n = 0;
  return AssistantSession(newId: () => 'nuevo-${++n}', remote: model?.call);
}

Map<String, dynamic> row(Map<String, dynamic> doc, String id) => (doc['transactions'] as List).cast<Map<String, dynamic>>().firstWhere((t) => t['id'] == id);

/// Confirms [p] and applies what it saves to [doc], as the phone does.
void confirmInto(AssistantSession s, AssistantPreview p, Map<String, dynamic> doc) {
  final op = s.confirm(p, Finances.fromDocument(doc));
  expect(op, isNotNull, reason: 'The current card confirms');
  applyOperation(doc, op!);
}

void main() {
  test('four movements without category: an income, an expense and a transfer, each one with its own kind', () async {
    final doc = document();
    final calc = FinanceCalculator(Finances.fromDocument(doc));
    final r = await session().say('Dime los últimos cuatro movimientos sin categoría', calc, now) as AssistantResult;
    expect(r.transactions.map((t) => t.id).toSet(), containsAll({'pc', 'prestamo', 'super'}));
    expect(r.transactions.map((t) => t.type).toSet(), containsAll({TransactionType.income, TransactionType.expense}));
  });

  group('the category from what the person explains', () {
    // «La compra de un ordenador» says «compra» (the person has «Compras») and is a computer («Tecnología»): both
    // fit, so it asks between those two; «un ordenador nuevo» is only technology.
    for (final (wording, answer, asks) in [
      ('El movimiento de 4377,96 es la compra de un ordenador', <String, Object?>{'kind': 'editMovement', 'findAmount': 'N1'}, true),
      ('El movimiento de 4377,96 es la compra de un ordenador', <String, Object?>{'kind': 'describeExisting', 'amount': 'N1', 'role': 'category', 'concept': 'compra de un ordenador'}, true),
      ('Lo de 4.377,96 € fue un ordenador nuevo', <String, Object?>{'kind': 'editMovement', 'findAmount': 'N1', 'concept': 'ordenador nuevo'}, false),
    ]) {
      test('interpreter («$wording», read as ${answer['kind']}): a compatible category is proposed, only the category changes', () async {
        final doc = document();
        final s = session(FakeModel([answer]));
        final calc = FinanceCalculator(Finances.fromDocument(doc));
        var r = await s.say(wording, calc, now);
        if (asks) r = await chooseBetween(s, r, calc, {'Tecnología', 'Compras'}, 'tecnologia');
        final p = r as AssistantPreview;
        expect(p.targetId, 'pc', reason: 'The expense of 4.377,96 €, never the income of 4.378 €');
        expect(p.lines.map((l) => l.$1), isNot(contains('Concepto')), reason: 'Renaming was not asked');
        confirmInto(s, p, doc);
        expect(row(doc, 'pc')['categoryID'], 'tecnologia');
        expect(row(doc, 'pc')['descriptionText'], 'Movimiento bancario', reason: 'The bank text is kept');
        expect(row(doc, 'prestamo')['categoryID'], isNull, reason: 'The other movement is untouched');
      });
    }

    test('rules (interpreter off): the same sentence proposes the same category and keeps the bank text', () async {
      final doc = document();
      final s = session();
      final calc = FinanceCalculator(Finances.fromDocument(doc));
      final p = await chooseBetween(s, await s.say('El movimiento de 4377,96 es la compra de un ordenador', calc, now), calc, {'Tecnología', 'Compras'}, 'tecnologia');
      confirmInto(s, p, doc);
      expect((row(doc, 'pc')['categoryID'], row(doc, 'pc')['descriptionText']), ('tecnologia', 'Movimiento bancario'));
    });

    test('the conversation of the phone: «¿qué cambio?» → «La categoría»; a guessed marker is refused and the concept is not touched', () async {
      final doc = document();
      final model = FakeModel([
        {'kind': 'listMovements', 'uncategorized': true, 'limit': 4},
        (Map<String, Object?> context) => {'kind': 'editMovement', 'findAmount': amountSaid(context)},
        // What happened: a category it was never told about (it came in the context) and the explanation as concept.
        (Map<String, Object?> context) => {'kind': 'editMovement', 'category': marker(context), 'concept': 'Ordenador'},
      ]);
      final s = session(model);
      var calc = FinanceCalculator(Finances.fromDocument(doc));
      await s.say('Dime los últimos cuatro movimientos sin categoría, que los de vivienda ya los tengo', calc, now);
      final q = await s.say('Quiero cambiar el movimiento de 4377,96', calc, now) as AssistantQuestion;
      expect(q.text, contains('¿Qué cambio'));
      final p = await chooseBetween(s, await s.say('La categoría, es la compra de un ordenador', calc, now), calc, {'Tecnología', 'Compras'}, 'tecnologia');
      expect(line(p, 'Categoría'), 'Sin categoría → Tecnología', reason: 'Not «Vivienda»: the interpreter cannot know what that marker is');
      expect(p.lines.map((l) => l.$1), isNot(contains('Concepto')));
      confirmInto(s, p, doc);
      calc = FinanceCalculator(Finances.fromDocument(doc));
      expect((row(doc, 'pc')['categoryID'], row(doc, 'pc')['descriptionText']), ('tecnologia', 'Movimiento bancario'));
    });

    test('«La categoría» answered without the interpreter and without an explanation: the category is asked, nothing else changes', () async {
      final doc = document();
      final s = session(FakeModel([
        {'kind': 'editMovement', 'findAmount': 'N1'},
        null, // offline: the rules answer
      ]));
      final calc = FinanceCalculator(Finances.fromDocument(doc));
      final q = await s.say('Quiero cambiar el movimiento de 4377,96', calc, now) as AssistantQuestion;
      expect(q.text, contains('¿Qué cambio'));
      final which = await s.say('La categoría', calc, now) as AssistantQuestion;
      expect(which.text, '¿En qué categoría lo pongo?');
      expect(which.options.map((o) => o.$2), contains('tecnologia'));
      final p = await s.choose('tecnologia', calc, now) as AssistantPreview;
      expect(p.lines.map((l) => l.$1), ['Categoría']);
      confirmInto(s, p, doc);
      expect((row(doc, 'pc')['categoryID'], row(doc, 'pc')['descriptionText']), ('tecnologia', 'Movimiento bancario'));
    });

    test('without a technology category it is Compras; with two equally valid ones it asks only between them', () async {
      final shopping = document(technology: false);
      final p = await session().say('El movimiento de 4377,96 es la compra de un ordenador', FinanceCalculator(Finances.fromDocument(shopping)), now) as AssistantPreview;
      expect(line(p, 'Categoría'), 'Sin categoría → Compras');

      final two = document(informatics: true);
      final s = session();
      final q = await s.say('El movimiento de 4377,96 es un ordenador', FinanceCalculator(Finances.fromDocument(two)), now) as AssistantQuestion;
      expect(q.options.map((o) => o.$1).toSet(), {'Tecnología', 'Informática'}, reason: 'A short question among the valid ones, nothing forced');
      final chosen = await s.choose('informatica', FinanceCalculator(Finances.fromDocument(two)), now) as AssistantPreview;
      confirmInto(s, chosen, two);
      expect(row(two, 'pc')['categoryID'], 'informatica');
    });

    // Concepts and wordings not used while writing the change: the mechanism, not a sentence.
    for (final (sentence, id, category) in [
      ('El cargo de 89,90 € era el veterinario del gato', 'vet', 'mascotas'),
      ('El gasto de 120 € es una chaqueta de invierno', 'chaqueta', 'ropa'),
      ('El cargo de 450 € fue un sofá para el salón', 'sofa', 'muebles'),
      ('El movimiento de 300 € es la matrícula del curso de inglés', 'matricula', 'educacion'),
      ('El gasto de 999 € es un portátil', 'portatil', 'tecnologia'),
    ]) {
      test('«$sentence» → its category, the concept kept', () async {
        final doc = document();
        final s = session();
        final p = await s.say(sentence, FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
        expect(p.targetId, id);
        confirmInto(s, p, doc);
        expect(row(doc, id)['categoryID'], category);
        expect(row(doc, id)['descriptionText'], isNot(contains(RegExp('veterinario|chaqueta|sofá|matrícula|portátil'))));
      });
    }

    test('renaming is done only when asked, together with the category named', () async {
      final doc = document();
      final s = session(FakeModel([
        (Map<String, Object?> context) => {'kind': 'editMovement', 'findAmount': 'N1', 'concept': 'Ordenador', 'category': marker(context)},
      ]));
      final p = await s.say('Al movimiento de 4377,96 llámalo Ordenador y ponle Compras', FinanceCalculator(Finances.fromDocument(doc)), now) as AssistantPreview;
      confirmInto(s, p, doc);
      expect((row(doc, 'pc')['categoryID'], row(doc, 'pc')['descriptionText']), ('compras', 'Ordenador'));
    });
  });

  group('the loan income said with its amount', () {
    Future<void> linked(AssistantSession s, Map<String, dynamic> doc, String sentence) async {
      final before = ((doc['transactions'] as List).length, (doc['installmentPlans'] as List).length);
      var calc = FinanceCalculator(Finances.fromDocument(doc));
      var r = await s.say(sentence, calc, now);
      expect(r, isNot(isA<AssistantQuestion>().having((q) => q.text, 'text', contains('importe'))), reason: 'The amount was said');
      if (r is AssistantQuestion) {
        expect(r.text, contains('categoría'), reason: 'Only the category of the borrowed money is asked');
        r = await s.choose('loancat:none', calc, now);
      }
      final p = r as AssistantPreview;
      expect(p.targetId, 'prestamo', reason: 'The income of 4.378 €, not the expense of 4.377,96 €');
      expect(line(p, 'Préstamo'), 'Préstamo ordenador', reason: 'The loan named, not the other one');
      confirmInto(s, p, doc);
      expect(row(doc, 'prestamo')['externalID'], '${loanReceivedMarker}plan-pc');
      expect(row(doc, 'prestamo')['amountMinor'], 437800);
      expect(((doc['transactions'] as List).length, (doc['installmentPlans'] as List).length), before, reason: 'No new income, no new plan');
      final data = Finances.fromDocument(doc);
      expect(data.transactions.where((t) => t.installmentPlanId != null), isEmpty, reason: 'Not recorded as an instalment paid back');
      calc = FinanceCalculator(data);
      final again = await s.say(sentence, calc, now);
      expect(again, isA<AssistantMessage>().having((m) => m.text, 'text', contains('ya es el dinero de «Préstamo ordenador»')));
    }

    for (final answer in [
      <String, Object?>{'kind': 'describeExisting', 'findAmount': 'N1', 'role': 'loanReceived'},
      <String, Object?>{'kind': 'describeExisting', 'amount': 'N1'},
      <String, Object?>{'kind': 'editMovement', 'findAmount': 'N1'},
    ]) {
      test('interpreter (${answer.keys.join(', ')}): the income is found by its amount and linked to the loan named', () async {
        final doc = document();
        // The movements on screen take the first amount markers: the answer uses the one of the sentence.
        Map<String, Object?> read(Map<String, Object?> context) => {
              for (final e in answer.entries) e.key: e.value == 'N1' ? amountSaid(context) : e.value,
            };
        final model = FakeModel([
          {'kind': 'listMovements', 'uncategorized': true},
          read,
          read,
        ]);
        final s = session(model);
        await s.say('Dime los movimientos sin categoría', FinanceCalculator(Finances.fromDocument(doc)), now);
        await linked(s, doc, 'Y el ingreso de 4378 € es del préstamo asociado al ordenador');
      });
    }

    test('rules: the same, without the interpreter', () async {
      final doc = document();
      await linked(session(), doc, 'Y el ingreso de 4.378 € es del préstamo asociado al ordenador');
    });

    test('a loan that already has its money is said, and nothing is linked twice', () async {
      final doc = document();
      applyOperation(doc, Operation('patch', {
        'id': 'super',
        'fields': {'externalID': '${loanReceivedMarker}plan-pc'}
      }));
      final r = await session().say('El ingreso de 4378 € es del préstamo del ordenador', FinanceCalculator(Finances.fromDocument(doc)), now);
      expect(r, isA<AssistantMessage>().having((m) => m.text, 'text', contains('ya tiene vinculado su dinero')));
      expect(row(doc, 'prestamo')['externalID'], isNull);
    });
  });

  group('the notice of a periodic charge', () {
    Map<String, dynamic> withRule() {
      final doc = document();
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

    CompanionNote? note(Map<String, dynamic> doc) => companionNotes(Finances.fromDocument(doc), now).where((n) => n.id.startsWith('recurring:')).firstOrNull;

    test('it names the rule and the due date it is about; recording it once, here, removes the notice', () {
      final doc = withRule();
      final n = note(doc)!;
      final parts = n.id.split(':');
      expect(parts[1], 'aportacion');
      final due = DateTime.fromMillisecondsSinceEpoch(int.parse(parts[2]));
      expect((due.month, due.day), (12, 2));
      var data = Finances.fromDocument(doc);
      final rule = data.recurringMovements.single;
      final state = occurrenceState(data, rule, due);
      expect((state.pending, state.recorded), (true, null));
      final count = (doc['transactions'] as List).length;
      applyOperation(doc, recordOccurrenceOperation(rule, due, now));
      applyOperation(doc, recordOccurrenceOperation(rule, due, now));
      expect((doc['transactions'] as List).length, count + 1, reason: 'Recorded twice, kept once');
      data = Finances.fromDocument(doc);
      expect(occurrenceState(data, rule, due).recorded!.id, occurrenceId('aportacion', due));
      expect(data.recurringMovements.single.nextDueDate.month, 1, reason: 'It waits for the next one');
      expect(note(doc), isNull);
    });

    test('a movement already there is reconciled, not recorded again; skipping records nothing', () {
      final doc = withRule();
      (doc['transactions'] as List).add(_tx('ya', 'Aportación', 15000, 'transfer', DateTime(2026, 12, 1), to: 'valores'));
      var data = Finances.fromDocument(doc);
      final rule = data.recurringMovements.single;
      final due = rule.nextDueDate;
      final state = occurrenceState(data, rule, due);
      expect(state.candidates.map((t) => t.id), contains('ya'), reason: 'Same accounts, amount and kind, a day before');
      final count = (doc['transactions'] as List).length;
      applyOperation(doc, linkOccurrenceOperation(rule, state.candidates.firstWhere((t) => t.id == 'ya'), due, now));
      data = Finances.fromDocument(doc);
      expect((doc['transactions'] as List).length, count);
      expect(occurrenceState(data, rule, due).recorded!.id, 'ya');

      final other = withRule();
      final r = Finances.fromDocument(other).recurringMovements.single;
      applyOperation(other, skipOccurrenceOperation(r, r.nextDueDate, now)!);
      final after = Finances.fromDocument(other);
      expect(after.transactions.where((t) => t.recurringMovementId != null), isEmpty);
      expect(occurrenceState(after, after.recurringMovements.single, r.nextDueDate).pending, isFalse);
    });
  });
}

/// The short question between the categories that fit equally, answered with [id].
Future<AssistantPreview> chooseBetween(AssistantSession s, AssistantReply r, FinanceCalculator calc, Set<String> between, String id) async {
  expect(r, isA<AssistantQuestion>());
  expect((r as AssistantQuestion).options.map((o) => o.$1).toSet(), between, reason: 'Only the equally valid ones');
  return await s.choose(id, calc, now) as AssistantPreview;
}

String line(AssistantReply r, String label) => (r as AssistantPreview).lines.firstWhere((l) => l.$1 == label).$2;
