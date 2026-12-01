// Where a Saveback belongs (1 December 2026). A broker's Saveback is a reward the broker itself pays into the person's
// investment plan: it never goes through their cash. The bank connection still reports it in the cash account, once
// as a credit (+x) and once as a cash debit moved to the investments (−x); either way the cash balance stopped
// matching the broker's. Once the person says a movement is the Saveback, it becomes an income (a reward) in the
// investment account of the same bank: counted once, as a reward, without touching the cash.
import 'assistant.dart' show hintedCategories;
import 'banking.dart' show referenceSeconds;
import 'edits.dart';
import 'models.dart';

/// The investment account of the same bank as [t]'s account (its plan), or the only investment account its own moves
/// to investments go to. Null when it cannot be told.
Account? savebackAccount(Transaction t, Finances data) {
  final source = data.account(t.sourceAccountId);
  if (source == null) return null;
  if (source.type == AccountType.investment) return source;
  bool fits(Account a) => !a.isArchived && a.type == AccountType.investment && a.id != source.id && a.currencyCode == source.currencyCode;
  final sameBank = source.institutionId == null ? const <Account>[] : data.accounts.where((a) => fits(a) && a.institutionId == source.institutionId).toList();
  if (sameBank.length == 1) return sameBank.single;
  final used = {
    for (final m in data.transactions)
      if (m.type == TransactionType.transfer && m.sourceAccountId == source.id)
        if (data.account(m.destinationAccountId) case final a? when fits(a)) a.id
  };
  return used.length == 1 ? data.account(used.single) : null;
}

/// The person's category for rewards, when it is clear («Recompensas y cashback»).
Category? rewardCategory(Finances data) {
  final (found, clear) = hintedCategories('saveback', data, (c) => !c.isArchived && categorySupports(c, TransactionType.income));
  return clear ? found.single : null;
}

/// The movement as the Saveback: an income in the investment account, with the rewards category. Null when it is
/// already that, or the account cannot be told. Its bank reference stays (a new download recognises it).
Operation? savebackOperation(Transaction t, Finances data, DateTime now) {
  final target = savebackAccount(t, data);
  if (target == null) return null;
  final reward = rewardCategory(data);
  final current = data.category(t.categoryId);
  final category = reward ?? (current != null && categorySupports(current, TransactionType.income) ? current : null);
  if (t.type == TransactionType.income && t.sourceAccountId == target.id && t.destinationAccountId == null && t.categoryId == category?.id) return null;
  return Operation('patch', {
    'id': t.id,
    'fields': {
      'typeRaw': TransactionType.income.name,
      'sourceAccountID': target.id,
      'destinationAccountID': null,
      'categoryID': category?.id,
      'fingerprint': fingerprint(
          date: t.date, source: target.id, destination: null, type: TransactionType.income, amountMinor: t.amountMinor, description: t.descriptionText),
      'updatedAt': referenceSeconds(now),
    }
  });
}
