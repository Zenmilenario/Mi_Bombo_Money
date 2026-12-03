// Fictitious data only. Incomes paid around the turn of the month (3 December 2026). Seen with real data: the
// forecast counted no income at all, only spending. The salary arrives on the last working day, some months on the
// 1st or 2nd of the next one (1/9, 2/10, 30/10, 30/11): measured from the 1st to the 30th, its days looked 29 apart,
// so it was taken as an irregular income and never counted. On the circle of the month they are 1 or 2 days apart.
import 'package:doblon/finance.dart';
import 'package:doblon/forecast.dart';
import 'package:doblon/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'forecast_test.dart' show base, d, move, u;

final now = DateTime(2026, 12, 3, 12);

ForecastPlan forecast(List<Transaction> transactions) =>
    buildForecast(FinanceCalculator(base(transactions: transactions)), now, const ForecastSettings(horizonDays: 60));

Transaction salary(String id, DateTime date, [int minor = 175830]) =>
    move(id, date, TransactionType.income, minor, description: '/TXT/H|TRANS INM/ EMPRESA FICTICIA SA');

void main() {
  test('days of the month as a circle', () {
    expect(monthDayGap(30, 1), 2);
    expect(monthDayGap(1, 30), 2);
    expect(monthDayGap(28, 2), 5);
    expect(monthDayGap(10, 20), 10);
    expect(usualMonthDay([1, 2, 30, 30]), (30, 3));
    expect(usualMonthDay([8, 8, 9, 10]).$1, 9, reason: 'Away from the turn of the month, the same as the median used before');
  });

  test('a salary of the last working day that some months arrives on the 1st or 2nd is expected, once a month', () {
    final p = forecast([salary('s9', d(9, 1)), salary('s10', d(10, 2)), salary('s10b', d(10, 30)), salary('s11', d(11, 30), 172756)]);
    final expected = p.events.where((e) => e.source.startsWith('pat:') && e.amountMinor > 0).toList();
    expect(expected.map((e) => e.day), [u(12, 30), u(1, 30, 2027)], reason: 'December and January, on its usual day');
    expect(expected.first.certainty, ForecastCertainty.estimated);
    expect(p.proposals.where((h) => h.isIncome).single.dayOfMonth, 30);
    expect(p.hasIncome, isTrue, reason: 'The forecast now has an income');
  });

  test('paid on the 1st of the next month: that one is not counted again, the next one is', () {
    final p = forecast([salary('s8', d(8, 29)), salary('s9', d(9, 30)), salary('s10', d(10, 31)), salary('s12', d(12, 1))]);
    final expected = p.events.where((e) => e.source.startsWith('pat:') && e.amountMinor > 0).map((e) => e.day).toList();
    expect(expected, [u(12, 31), u(1, 31, 2027)], reason: 'Its usual day; the one of 1/12 is November\'s, so December is still expected');
  });

  test('a salary in the middle of the month works as before; truly irregular incomes are still not assumed', () {
    final mid = forecast([for (final m in [8, 9, 10, 11]) salary('m$m', d(m, 15))]);
    expect(mid.events.where((e) => e.source.startsWith('pat:')).map((e) => e.day), [u(12, 15), u(1, 15, 2027)]);
    final scattered = forecast([salary('a', d(8, 5)), salary('b', d(9, 20)), salary('c', d(10, 12)), salary('e', d(11, 27))]);
    expect(scattered.events.where((e) => e.source.startsWith('pat:')), isEmpty, reason: 'No steady day: never assumed');
  });
}
