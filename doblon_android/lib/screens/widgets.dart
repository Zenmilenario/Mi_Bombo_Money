import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../edits.dart';
import '../finance.dart';
import '../models.dart';
import '../presentation.dart';
import '../theme.dart';

/// Previous / next month, as on the iPhone.
class MonthSelector extends StatelessWidget {
  const MonthSelector({super.key, required this.month, required this.onMonth});
  final DateTime month;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    final label = DateFormat('MMMM yyyy', 'es').format(month);
    return Row(children: [
      IconButton(onPressed: () => onMonth(DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
      Expanded(
        child: Text('${label[0].toUpperCase()}${label.substring(1)}',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      ),
      IconButton(onPressed: isCurrent ? null : () => onMonth(DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
    ]);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      );
}

class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.label, required this.value, required this.color, this.icon});
  final String label;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 6)],
              Expanded(child: Text(label, style: Theme.of(context).textTheme.labelMedium, overflow: TextOverflow.ellipsis)),
            ]),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color)),
            ),
          ]),
        ),
      );
}

/// One movement in a list: title, account and category, signed amount.
class TransactionTile extends StatelessWidget {
  const TransactionTile({super.key, required this.transaction, required this.data});
  final Transaction transaction;
  final Finances data;

  @override
  Widget build(BuildContext context) {
    final pulso = Pulso.of(context);
    final t = transaction;
    final category = data.category(t.categoryId);
    final source = data.account(t.sourceAccountId);
    final destination = data.account(t.destinationAccountId);
    final signed = switch (t.type) {
      TransactionType.income || TransactionType.interest => t.amountMinor,
      TransactionType.expense || TransactionType.fee => -t.amountMinor,
      TransactionType.transfer => 0,
    };
    final color = signed > 0 ? pulso.income : (signed < 0 ? pulso.expense : pulso.savings);
    // A movement is in the currency of the account it comes from.
    final currency = source?.currencyCode ?? 'EUR';
    final accountText = t.type == TransactionType.transfer ? '${source?.name ?? 'Cuenta'} → ${destination?.name ?? 'Cuenta'}' : (source?.name ?? 'Cuenta');
    final amountText = t.type == TransactionType.transfer ? money(t.amountMinor, currency: currency) : money(signed, signed: true, currency: currency);
    final stateText = t.awaitsBank ? 'Pendiente del banco' : (t.type == TransactionType.transfer ? 'Transferencia' : (category?.name ?? 'Sin categoría'));
    // With very large text the right column does not fit beside the title: amount and state go under it.
    final large = MediaQuery.textScalerOf(context).scale(10) > 15;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      // The category's own icon, as on the iPhone; without category, the direction of the money.
      leading: RowGlyph(
        icon: category != null
            ? symbolIcon(category.systemImage)
            : (t.type == TransactionType.transfer ? Icons.swap_horiz : (signed > 0 ? Icons.south_west : Icons.north_east)),
        tint: category == null ? color : colorFromHex(category.colorHex),
      ),
      title: Text(listTitle(t.descriptionText, isBanking: t.isBanking),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Builder(builder: (context) {
        // Only what is pending is flagged; «Sin categoría» already shows on the right, without a warning colour.
        final issues = pendingIssues(t, category);
        final line = issues.isEmpty
            ? Text(accountText, maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis)
            : Text('$accountText · ${issues.first.title}', maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pulso.warning));
        if (!large) return line;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          line,
          Text(amountText, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          Text(stateText, style: TextStyle(color: t.awaitsBank ? pulso.warning : Theme.of(context).hintColor)),
        ]);
      }),
      trailing: large
          ? null
          : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(amountText, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
              Text(stateText, style: TextStyle(fontSize: 11, color: t.awaitsBank ? pulso.warning : Theme.of(context).hintColor)),
            ]),
    );
  }
}

/// A movement inside a chat answer: understood without opening it. Its kind in words (colour and icon only help),
/// the signed amount, the day, the account (origin → destination for a transfer), the category or «Sin categoría»
/// and whether the bank still has it pending. With large text the amount goes under the concept instead of squeezing it.
class ChatMovementRow extends StatelessWidget {
  const ChatMovementRow({super.key, required this.transaction, required this.data, this.onTap});
  final Transaction transaction;
  final Finances data;
  final VoidCallback? onTap;

  static String kindOf(Transaction t) => switch (t.type) {
        TransactionType.income => 'Ingreso',
        TransactionType.interest => 'Intereses',
        TransactionType.expense => 'Gasto',
        TransactionType.fee => 'Comisión',
        TransactionType.transfer => 'Transferencia',
      };

  @override
  Widget build(BuildContext context) {
    final pulso = Pulso.of(context);
    final hint = Theme.of(context).hintColor;
    final t = transaction;
    final category = data.category(t.categoryId);
    final source = data.account(t.sourceAccountId), destination = data.account(t.destinationAccountId);
    final transfer = t.type == TransactionType.transfer;
    final incoming = t.type.countsAsIncome;
    final color = transfer ? pulso.savings : (incoming ? pulso.income : pulso.expense);
    final currency = source?.currencyCode ?? 'EUR';
    final amount = transfer ? money(t.amountMinor, currency: currency) : money(incoming ? t.amountMinor : -t.amountMinor, signed: true, currency: currency);
    final where = transfer ? '${source?.name ?? 'Cuenta'} → ${destination?.name ?? 'Cuenta'}' : (source?.name ?? 'Cuenta');
    final title = Text(listTitle(t.descriptionText, isBanking: t.isBanking), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600));
    final amountText = Text(amount, style: TextStyle(fontWeight: FontWeight.w700, color: color));
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final meta = TextStyle(fontSize: 12, color: hint);
    return Semantics(
      button: onTap != null,
      label: '${kindOf(t)} de $amount, ${listTitle(t.descriptionText, isBanking: t.isBanking)}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Pulso.compactRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RowGlyph(
              icon: transfer ? Icons.swap_horiz : (incoming ? Icons.south_west : Icons.north_east),
              tint: color,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (large) ...[title, amountText] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: title), const SizedBox(width: 8), amountText]),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: kindOf(t), style: TextStyle(fontWeight: FontWeight.w600, color: color)),
                    TextSpan(text: ' · ${DateFormat('d MMM', 'es').format(t.date)} · $where'),
                  ]),
                  style: meta,
                ),
                if (!transfer || t.awaitsBank)
                  Text(
                    [
                      if (!transfer) category?.name ?? 'Sin categoría',
                      if (t.awaitsBank) 'Pendiente del banco',
                    ].join(' · '),
                    style: meta.copyWith(color: t.awaitsBank ? pulso.warning : hint),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// An icon on a soft square of its colour (Swift `RowGlyph`).
class RowGlyph extends StatelessWidget {
  const RowGlyph({super.key, required this.icon, required this.tint});
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(Pulso.compactRadius)),
        child: Icon(icon, size: 19, color: tint),
      );
}

class BudgetBar extends StatelessWidget {
  const BudgetBar({super.key, required this.item});
  final BudgetProgress item;

  @override
  Widget build(BuildContext context) {
    final pulso = Pulso.of(context);
    final color = item.spentMinor > item.limitMinor ? pulso.expense : (item.fraction >= 0.85 ? pulso.warning : pulso.income);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(item.category.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(item.limitMinor > 0 ? '${money(item.spentMinor)} de ${money(item.limitMinor)}' : money(item.spentMinor),
              style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: item.limitMinor > 0 ? item.fraction.clamp(0, 1).toDouble() : 0,
            minHeight: 8,
            color: color,
            backgroundColor: pulso.tertiary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          item.limitMinor <= 0
              ? 'Sin presupuesto'
              : item.availableMinor >= 0
                  ? 'Quedan ${money(item.availableMinor)}${item.carriedInMinor > 0 ? ' · incluye ${money(item.carriedInMinor)} del mes anterior' : ''}'
                  : 'Superado en ${money(-item.availableMinor)}',
          style: TextStyle(fontSize: 12, color: color),
        ),
      ]),
    );
  }
}

/// Coins falling into a drum («bombo»), drawn as on the iPhone's sign-in screen (Swift `BomboIllustration`).
class BomboIllustration extends StatelessWidget {
  const BomboIllustration({super.key, this.height = 240});
  final double height;

  @override
  Widget build(BuildContext context) {
    final pulso = Pulso.of(context);
    return Semantics(
      label: 'Ilustración: monedas que caen dentro de un bombo',
      child: CustomPaint(size: Size(double.infinity, height), painter: _BomboPainter(pulso.accent, pulso.warning, pulso.page)),
    );
  }
}

class _BomboPainter extends CustomPainter {
  _BomboPainter(this.accent, this.coin, this.page);
  final Color accent, coin, page;

  @override
  void paint(Canvas canvas, Size size) {
    final s = [size.width / 324, size.height / 290].reduce((a, b) => a < b ? a : b);
    final dx = (size.width - 324 * s) / 2 - 70 * s, dy = (size.height - 290 * s) / 2;
    Rect rect(double x, double y, double w, double h) => Rect.fromLTWH(dx + x * s, dy + y * s, w * s, h * s);
    Offset point(double x, double y) => Offset(dx + x * s, dy + y * s);
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * s
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect(104, 32, 256, 256), Paint()..color = accent.withValues(alpha: 0.07));
    canvas.drawOval(rect(140, 68, 184, 184), Paint()..color = accent.withValues(alpha: 0.07));
    canvas.drawOval(rect(136, 214, 192, 44), stroke(accent, 3));
    canvas.drawLine(point(136, 168), point(136, 236), stroke(accent, 3));
    canvas.drawLine(point(328, 168), point(328, 236), stroke(accent, 3));
    for (final (x1, x2) in const [(150.0, 182.0), (216.0, 248.0), (282.0, 314.0)]) {
      canvas.drawLine(point(x1, 178), point(x2, 228), stroke(accent.withValues(alpha: 0.45), 2));
      canvas.drawLine(point(x2, 178), point(x1, 228), stroke(accent.withValues(alpha: 0.45), 2));
    }
    canvas.drawOval(rect(136, 146, 192, 44), Paint()..color = page);
    canvas.drawOval(rect(136, 146, 192, 44), stroke(accent, 3));
    canvas.drawOval(rect(160, 154, 144, 28), stroke(accent.withValues(alpha: 0.5), 1.5));
    for (final (x, y, r) in const [(216.0, 118.0, 17.0), (198.0, 40.0, 12.0)]) {
      canvas.drawOval(rect(x - r, y - r, r * 2, r * 2), Paint()..color = coin.withValues(alpha: 0.22));
      canvas.drawOval(rect(x - r, y - r, r * 2, r * 2), stroke(coin, 3));
    }
    canvas.drawOval(rect(261, 55, 14, 30), Paint()..color = coin.withValues(alpha: 0.22));
    canvas.drawOval(rect(261, 55, 14, 30), stroke(coin, 3));
    final euro =
        TextPainter(text: TextSpan(text: '€', style: TextStyle(color: coin, fontSize: 17 * s, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)
          ..layout();
    euro.paint(canvas, point(216, 119) - Offset(euro.width / 2, euro.height / 2));
  }

  @override
  bool shouldRepaint(_BomboPainter old) => old.accent != accent || old.coin != coin || old.page != page;
}

/// A title that opens and closes the detail below it, read as a button with its state by the screen reader.
class Disclosure extends StatefulWidget {
  const Disclosure({super.key, required this.title, required this.child, this.initiallyOpen = false});
  final String title;
  final Widget child;
  final bool initiallyOpen;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  late bool open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final accent = Pulso.of(context).accent;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        button: true,
        expanded: open,
        excludeSemantics: true,
        label: widget.title,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => open = !open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(children: [
              Flexible(child: Text(widget.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: accent))),
              AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 180), child: Icon(Icons.expand_more, color: accent)),
            ]),
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: open ? widget.child : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// A few labelled figures side by side when each one fits whole at the person's text size, measured, not guessed;
/// otherwise one under another, label at the left and figure at the right. Figures are never shrunk or cut.
class LabelValues extends StatelessWidget {
  const LabelValues({super.key, required this.items, required this.labelStyle, required this.valueStyle, this.gap = 12});
  final List<(String, String, Color?)> items;
  final TextStyle labelStyle;
  final TextStyle valueStyle;
  final double gap;

  static double width(String text, TextStyle style, TextScaler scaler) =>
      (TextPainter(text: TextSpan(text: text, style: style), textScaler: scaler, maxLines: 1, textDirection: TextDirection.ltr)..layout()).width;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Measured in the font the texts are drawn with.
    final base = DefaultTextStyle.of(context).style;
    final labelStyle = base.merge(this.labelStyle), valueStyle = base.merge(this.valueStyle);
    return LayoutBuilder(builder: (context, constraints) {
      final each = (constraints.maxWidth - gap * (items.length - 1)) / items.length;
      final fits = items.every((i) => width(i.$1, labelStyle, scaler) <= each && width(i.$2, valueStyle, scaler) <= each);
      if (fits) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (n, (label, value, color)) in items.indexed) ...[
            if (n > 0) SizedBox(width: gap),
            Expanded(
              child: MergeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: labelStyle, maxLines: 1, softWrap: false),
                  Text(value, style: valueStyle.copyWith(color: color), maxLines: 1, softWrap: false),
                ]),
              ),
            ),
          ],
        ]);
      }
      return Column(children: [
        for (final (label, value, color) in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: MergeSemantics(
              // Label and figure on one line when they fit; otherwise the figure goes below, whole. Only a figure wider
              // than the whole screen is scaled down, never cut.
              child: SizedBox(
                width: double.infinity,
                child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
                  Text(label, style: labelStyle),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: valueStyle.copyWith(color: color))),
                  ),
                ]),
              ),
            ),
          ),
      ]);
    });
  }
}
