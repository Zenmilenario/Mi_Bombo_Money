import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../commitments.dart';
import '../data.dart';
import '../presentation.dart' show listTitle, money;
import 'transaction_detail.dart';

/// The payments the app recognises as the same commitment (`commitments.dart`): what it applies to a new one (the
/// category and the reserve of the person's last decision), on how many decisions it rests, and a switch to turn
/// it off on every device. To change what it applies, change the last payment: the latest decision always wins.
class CommitmentsScreen extends StatefulWidget {
  const CommitmentsScreen({super.key, required this.repository});
  final FinanceRepository repository;

  @override
  State<CommitmentsScreen> createState() => _CommitmentsScreenState();
}

class _CommitmentsScreenState extends State<CommitmentsScreen> {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.repository,
        builder: (context, _) {
          final data = widget.repository.finances;
          final learning = widget.repository.learning;
          final off = learning?.commitmentsOff ?? const <String>{};
          final hint = Theme.of(context).hintColor;
          final list = data == null ? const <Commitment>[] : (commitments(data).where((c) => c.history.length >= 2 || c.latest.reservedFundId != null).toList()
            ..sort((a, b) => b.latest.date.compareTo(a.latest.date)));
          return Scaffold(
            appBar: AppBar(title: const Text('Pagos que se repiten', style: TextStyle(fontWeight: FontWeight.w700))),
            body: data == null
                ? const Center(child: Text('Abre tus finanzas para verlos.'))
                : ListView(padding: const EdgeInsets.all(16), children: [
                    Text(
                        widget.repository.isAdministrator
                            ? 'Cuando llega un pago nuevo del mismo comercio, en la misma cuenta y por un importe parecido, le pongo la categoría '
                                'y la reserva que elegiste la última vez. La reserva solo si tiene el dinero en la cuenta que paga. '
                                'Es una regla sobre tus propias decisiones, no un modelo: si corriges el último pago, uso tu corrección.'
                            : 'Un recibo igual que otro anterior recibe su misma categoría y reserva.',
                        style: TextStyle(color: hint)),
                    const SizedBox(height: 12),
                    if (list.isEmpty) const Text('Todavía no hay ninguno.'),
                    for (final c in list)
                      Card(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          SwitchListTile(
                            title: Text(listTitle(c.latest.descriptionText, isBanking: c.latest.isBanking), maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text([
                              data.account(c.accountId)?.name ?? '',
                              data.category(c.latest.categoryId)?.name ?? 'Sin categoría',
                              if (data.reservedFunds.where((f) => f.id == c.latest.reservedFundId).firstOrNull case final f?) 'reserva «${f.name}»',
                              '${c.history.length} ${c.history.length == 1 ? 'pago decidido' : 'pagos decididos'}',
                            ].join(' · ')),
                            value: !off.contains(c.key),
                            onChanged: learning == null
                                ? null
                                : (on) async {
                                    await learning.setCommitment(c.key, enabled: on);
                                    if (mounted) setState(() {});
                                  },
                          ),
                          ListTile(
                            dense: true,
                            title: Text('Último: ${DateFormat('d MMM y', 'es').format(c.latest.date)} · ${money(c.latest.amountMinor)}'),
                            subtitle: const Text('Ábrelo para cambiar su categoría o su reserva.'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => TransactionDetailScreen(repository: widget.repository, transactionId: c.latest.id))),
                          ),
                        ]),
                      ),
                  ]),
          );
        },
      );
}
