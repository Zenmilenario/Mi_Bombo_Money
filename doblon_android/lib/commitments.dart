// Commitments the person pays again and again (1 December 2026): a receipt from the same payee in the same account,
// with the category and the reserve the person already chose for the previous one. Seen on a phone: the monthly
// receipt of a university stayed without category and without its reserve although the previous one had both. Its
// bank text carries a new reference number every month, so the history (grouped by the exact concept, at least
// twice) never recognised it, and nothing reused the reserve.
//
// This is not machine learning and nothing is stored apart: the person's own movements are the evidence (they are
// synced, survive a restart and reach every device), and the latest decision wins, so a later correction is followed.
// What is compared is the payee's words without references, dates or amounts, the account and the type; the amount
// may vary a little. A commitment can be turned off (kept in the shared learning, `Learning.commitmentOff`).
import 'banking.dart' show sha256Hex;
import 'edits.dart' show normalizeText;
import 'finance.dart' show fundEntries, reservedBalances;
import 'models.dart';

/// Bank words that say how something was paid, not to whom.
const _noise = {
  'adeudo', 'cargo', 'pago', 'pagos', 'recibo', 'recibos', 'directo', 'sepa', 'transferencia', 'transferencias', 'realizada', 'recibida',
  'compra', 'compras', 'tarjeta', 'con', 'del', 'las', 'los', 'por', 'para', 'otros', 'otras', 'servicios', 'varios', 'movimiento', 'bancario',
  'domiciliacion', 'domiciliado', 'cuota', 'abono', 'txt', 'trans', 'inm', 'su', 'sus', 'de', 'la', 'el', 'en', 'sa', 'sl', 'slu', 'sau',
};

/// The words that name who is paid: without references (anything with a digit), dates, amounts or bank wording.
/// «ADEUDO … // N 2026335000436816 UNIVERSIDAD EUROPEA DE MADRID, S.A.» → {universidad, europea, madrid}.
Set<String> payeeWords(String text) =>
    {for (final w in normalizeText(text).split(' ')) if (w.length >= 3 && !RegExp(r'\d').hasMatch(w) && !_noise.contains(w)) w};

/// The same payee told in two texts: most of their words in common (at least two, or the only one each has).
bool samePayee(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return false;
  final common = a.intersection(b).length;
  final needed = (a.length == 1 || b.length == 1) ? 1 : 2;
  return common >= needed && common * 10 >= a.union(b).length * 6;
}

class Commitment {
  Commitment(this.accountId, this.type, this.words, this.history);
  final String accountId;
  final TransactionType type;
  final Set<String> words;

  /// The movements the person decided (a category or a reserve), newest first.
  final List<Transaction> history;

  Transaction get latest => history.first;

  /// Stable while the payee, the account and the type do not change; hashed, so no concept reaches the cloud.
  String get key => sha256Hex('commitment|$accountId|${type.name}|${(words.toList()..sort()).join(' ')}');
  String get title => (words.toList()..sort()).join(' ');
}

bool _decided(Transaction t) =>
    (t.type == TransactionType.expense || t.type == TransactionType.income) && (t.categoryId != null || t.reservedFundId != null) && t.sourceAccountId != null;

/// The person's commitments: the decided movements grouped by account, type and payee.
List<Commitment> commitments(Finances data) {
  final groups = <Commitment>[];
  final decided = data.transactions.where(_decided).toList()..sort((a, b) => b.date.compareTo(a.date));
  for (final t in decided) {
    final words = payeeWords(t.descriptionText);
    if (words.isEmpty) continue;
    final group = groups.where((g) => g.accountId == t.sourceAccountId && g.type == t.type && samePayee(g.words, words)).firstOrNull;
    if (group == null) {
      groups.add(Commitment(t.sourceAccountId!, t.type, words, [t]));
    } else {
      group.history.add(t);
    }
  }
  return groups;
}

/// What the person's pattern gives a new movement of the same commitment.
class CommitmentMatch {
  CommitmentMatch({
    required this.transaction,
    required this.commitment,
    required this.categoryId,
    required this.fund,
    required this.reserveNeeded,
    required this.reserveAvailable,
    required this.amountClose,
  });
  final Transaction transaction;
  final Commitment commitment;

  /// The category to give it (null: it has one, or the pattern has none).
  final String? categoryId;

  /// The reserve the pattern used (null: none, or the movement already has one).
  final ReservedFund? fund;

  /// What the pattern covered with the reserve, for this movement; what that reserve has in its account that day.
  final int reserveNeeded, reserveAvailable;

  /// The amount is the usual one (within 10 %, or 1 €).
  final bool amountClose;

  bool get reserveCovered => fund != null && reserveNeeded > 0 && reserveAvailable >= reserveNeeded;

  /// What is missing in the paying account for the usual coverage.
  int get reserveShort => fund == null ? 0 : (reserveNeeded - reserveAvailable).clamp(0, reserveNeeded);

  /// Applied without asking: the only commitment it fits, the usual amount, and something to apply.
  bool get unequivocal => amountClose && (categoryId != null || reserveCovered);
}

/// The commitment a movement belongs to, and what its pattern gives it. Null when it fits none, or more than one.
CommitmentMatch? commitmentFor(Transaction t, Finances data, {List<Commitment>? known, Set<String> disabled = const {}}) {
  if (t.type != TransactionType.expense && t.type != TransactionType.income || t.sourceAccountId == null) return null;
  if (t.categoryId != null && t.reservedFundId != null) return null;
  final words = payeeWords(t.descriptionText);
  if (words.isEmpty) return null;
  // Only the payments before this one count (this one may already be in the group, once given its category).
  final fits = [
    for (final c in known ?? commitments(data))
      if (c.accountId == t.sourceAccountId && c.type == t.type && samePayee(c.words, words))
        if ([for (final h in c.history) if (h.id != t.id && h.date.isBefore(t.date)) h] case final prior when prior.isNotEmpty) Commitment(c.accountId, c.type, c.words, prior)
  ];
  if (fits.length != 1 || disabled.contains(fits.single.key)) return null;
  final c = fits.single, last = c.latest;
  final category = data.category(last.categoryId);
  final categoryId = t.categoryId == null && category != null && !category.isArchived ? category.id : null;
  final fund = t.reservedFundId == null ? data.reservedFunds.where((f) => f.id == last.reservedFundId).firstOrNull : null;
  var needed = 0, available = 0;
  if (fund != null && fund.accountId != null) {
    // The share the pattern covered: all of it when the last one was covered whole, otherwise the same amount.
    final share = last.reservedAmountMinor ?? 0;
    needed = share >= last.amountMinor ? t.amountMinor : (share < t.amountMinor ? share : t.amountMinor);
    // Only the reserve's money that is in the paying account that day (moved there by real transfers).
    final entries = fundEntries(fund, data.transactions.where((x) => x.id != t.id));
    available = reservedBalances(fund.accountId!, fund.amountMinor, entries, through: t.date)?[t.sourceAccountId] ?? 0;
  }
  final close = (t.amountMinor - last.amountMinor).abs() <= (last.amountMinor ~/ 10 > 100 ? last.amountMinor ~/ 10 : 100);
  return CommitmentMatch(
      transaction: t, commitment: c, categoryId: categoryId, fund: fund, reserveNeeded: needed, reserveAvailable: available < 0 ? 0 : available, amountClose: close);
}
