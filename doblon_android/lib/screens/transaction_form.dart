import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../automation.dart';
import '../data.dart';
import '../finance.dart' show fundEntries, reservedBalances;
import '../edits.dart';
import '../investments.dart';
import '../presentation.dart' show money;
import '../learning.dart' show EditSnapshot;
import '../models.dart';
import '../theme.dart';
import 'learning.dart';
import 'widgets.dart' show Disclosure;
import 'navigation.dart';

/// Reads "12,50", "1.234,56" or "12.5" as cents. Null when it is not an amount.
int? parseAmount(String text) {
  var value = text.trim().replaceAll('€', '').replaceAll(' ', '');
  if (value.isEmpty) return null;
  if (value.contains(',') && value.contains('.')) {
    value = value.lastIndexOf(',') > value.lastIndexOf('.') ? value.replaceAll('.', '').replaceAll(',', '.') : value.replaceAll(',', '');
  } else {
    value = value.replaceAll(',', '.');
  }
  final number = double.tryParse(value);
  if (number == null || number.isNaN || number.isInfinite || number < 0) return null;
  return (number * 100).round();
}

/// New movement or edition of an existing one, with the iPhone's fields and checks.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({super.key, required this.repository, this.editing, this.prefill, this.newId});
  final FinanceRepository repository;
  final Transaction? editing;

  /// A new movement already filled in (Don Bigotes' «Corregir»): every field stays editable.
  final TransactionDraft? prefill;

  /// The id of the movement prepared in the chat: saved here or confirmed there, it is one movement, never two.
  final String? newId;
  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  late TransactionDraft draft;
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _notes = TextEditingController();
  final _reserved = TextEditingController();

  /// The fee of an investment order (written by the person: the bank does not send it apart), and the one it had.
  final _fee = TextEditingController();
  Transaction? _currentFee;
  String? _message;
  bool _saving = false;
  // A category the person picked is never replaced by a rule's suggestion.
  late bool _categoryChosen = (widget.editing?.categoryId ?? widget.prefill?.categoryId) != null;
  bool _remember = false;

  /// The bank facts before editing, so a correction can teach the models (Swift `captureEdit`).
  EditSnapshot? _before;

  /// The category the model proposes for the concept (only for a new movement).
  Category? _proposal;

  /// The last proposal shown, with its source, to count on saving whether it was used (`recordCategoryOutcome`).
  ({Category category, String source})? _shown;
  Timer? _debounce;

  Finances get data => widget.repository.finances!;

  @override
  void initState() {
    super.initState();
    final t = widget.editing;
    final accounts = data.accounts.where((a) => !a.isArchived).toList();
    // The account is never guessed: the only one there is, or the one of the last movement typed by hand.
    final lastTyped = data.transactions.where((m) => !m.isBanking && accounts.any((a) => a.id == m.sourceAccountId)).firstOrNull;
    draft = TransactionDraft(
      date: t?.date ?? DateTime.now(),
      type: t?.type ?? TransactionType.expense,
      amountMinor: t?.amountMinor ?? 0,
      description: t?.descriptionText ?? '',
      sourceAccountId: t?.sourceAccountId ?? (accounts.length == 1 ? accounts.first.id : lastTyped?.sourceAccountId),
      destinationAccountId: t?.destinationAccountId,
      categoryId: t?.categoryId,
      notes: t?.notes ?? '',
      isReconciled: t?.isReconciled ?? false,
      reservedFundId: t?.reservedFundId,
      reservedAmountMinor: t?.reservedAmountMinor,
    );
    final p = widget.prefill;
    if (t == null && p != null) {
      draft = TransactionDraft(
          date: p.date, type: p.type, amountMinor: p.amountMinor, description: p.description, sourceAccountId: p.sourceAccountId, categoryId: p.categoryId);
      _amount.text = (p.amountMinor / 100).toStringAsFixed(2).replaceAll('.', ',');
    }
    if (t?.reservedAmountMinor != null) _reserved.text = (t!.reservedAmountMinor! / 100).toStringAsFixed(2).replaceAll('.', ',');
    if (t != null) _amount.text = (t.amountMinor / 100).toStringAsFixed(2).replaceAll('.', ',');
    // An order with its fee is edited as one: the total that left the cash, and the fee.
    _currentFee = t == null || t.type != TransactionType.transfer ? null : linkedFee(data, t.id);
    if (_currentFee != null) {
      _amount.text = ((t!.amountMinor + _currentFee!.amountMinor) / 100).toStringAsFixed(2).replaceAll('.', ',');
      _fee.text = (_currentFee!.amountMinor / 100).toStringAsFixed(2).replaceAll('.', ',');
    }
    _description.text = draft.description;
    _notes.text = draft.notes;
    if (t != null) _before = widget.repository.learning?.captureEdit(t, data);
  }

  /// Swift `updateLearningSuggestion`: 350 ms after typing, without a rule or a category chosen by hand.
  void _propose() {
    _debounce?.cancel();
    if (widget.editing != null || draft.type == TransactionType.transfer || _categoryChosen || matchRule(_description.text, draft.type, data) != null) {
      if (_proposal != null) setState(() => _proposal = null);
      _shown = null;
      return;
    }
    final text = _description.text, type = draft.type;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final proposal = await proposeCategory(widget.repository, text, type);
      if (mounted && text == _description.text && type == draft.type) {
        setState(() => _proposal = proposal?.category);
        _shown = proposal;
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _amount.dispose();
    _description.dispose();
    _notes.dispose();
    _reserved.dispose();
    _fee.dispose();
    super.dispose();
  }

  /// A transfer from cash to an account of type Investment: an order, which can have a fee. The account type decides
  /// it, not the name of the category.
  bool get _investing =>
      draft.type == TransactionType.transfer &&
      data.account(draft.destinationAccountId)?.type == AccountType.investment &&
      data.account(draft.sourceAccountId)?.type != AccountType.investment;

  int get _feeMinor => _investing ? (_fee.text.trim().isEmpty ? 0 : (parseAmount(_fee.text) ?? -1)) : 0;

  Future<void> _save() async {
    // A second tap before the button is disabled on screen never saves twice.
    if (_saving) return;
    // Without a concept, the chosen category names it (it can be changed later); without either, it is asked for.
    final typed = _description.text.trim();
    final total = parseAmount(_amount.text) ?? 0, fee = _feeMinor;
    if (_investing) {
      final problem = validateSplit(totalMinor: total, feeMinor: fee);
      if (problem != null) {
        setState(() => _message = problem);
        return;
      }
    }
    draft
      ..amountMinor = total - fee
      ..description = typed.isEmpty ? (data.category(draft.categoryId)?.name ?? '') : _description.text
      ..notes = _notes.text
      ..reservedAmountMinor = draft.reservedFundId == null ? null : parseAmount(_reserved.text);
    final problem = draft.validate(data, editing: widget.editing);
    if (problem != null) {
      setState(() => _message = problem);
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await _store();
    } catch (_) {
      // The save failed: everything typed stays on the screen to try again.
      if (mounted) {
        setState(() {
          _saving = false;
          _message = 'No se ha podido guardar. Lo que has escrito sigue aquí: inténtalo de nuevo.';
        });
      }
      return;
    }
    // Saved. Closing is not part of the save: a problem closing never offers to save again.
    if (mounted) closeOwnScreen(context, true);
  }

  Future<void> _store() async {
    final now = DateTime.now();
    final id = widget.editing?.id ?? widget.newId ?? widget.repository.newId();
    final op = saveOperation(draft, data, now, editing: widget.editing, newId: id);
    final category = data.category(draft.categoryId);
    // A new movement categorised without a rule: count whether the proposal shown was used.
    if (widget.editing == null && category != null && draft.type != TransactionType.transfer && matchRule(draft.description, draft.type, data) == null) {
      await widget.repository.learning?.recordCategoryOutcome(proposedName: _shown?.category.name, source: _shown?.source, chosenName: category.name);
    }
    final rule = _remember && category != null ? rememberRule(draft.description, draft.type, category, data, now, widget.repository.newId()) : null;
    // The order and its fee are saved together: the fee is created, changed or removed, never added twice.
    final fee = feeOperations(
        transferId: id,
        currentFee: _currentFee,
        feeMinor: _feeMinor,
        sourceAccountId: draft.sourceAccountId,
        date: draft.date,
        orderDescription: draft.description,
        now: now);
    final ops = [op, ...fee, if (rule != null) rule];
    await widget.repository.apply(ops.length == 1 ? op : batchOperation(ops));
    // What the person decided teaches the models: the category chosen and, in a bank movement, the correction. The
    // movement is already saved: a learning file that cannot be written now never turns it into «not saved».
    try {
      await learnFromEdit(widget.repository, _before, id, categoryConfirmed: _categoryChosen && category != null);
    } on FileSystemException catch (_) {}
  }

  /// A new type keeps the money's direction: a credit (money that came into its account) turned into a transfer arrives
  /// in that account and asks where it came from, instead of leaving it (which silently counted the money twice the
  /// other way: −x where the bank says +x). Back to an income or expense, the account is where it was.
  void _changeType(TransactionType next) {
    final cameIn = draft.type.countsAsIncome;
    if (next == TransactionType.transfer && draft.type != TransactionType.transfer && cameIn) {
      draft
        ..destinationAccountId = draft.sourceAccountId
        ..sourceAccountId = null;
    } else if (draft.type == TransactionType.transfer && next != TransactionType.transfer && draft.sourceAccountId == null && draft.destinationAccountId != null) {
      draft
        ..sourceAccountId = draft.destinationAccountId
        ..destinationAccountId = null;
    }
    draft.type = next;
  }

  /// For a payment or a move, the reserves that have money in the chosen account (plus the one already used by this
  /// movement); for an income, every reserve it can be set aside for.
  List<Widget> _reserveFields() {
    final income = draft.type.countsAsIncome;
    final options = data.reservedFunds.where((fund) {
      if (fund.id == draft.reservedFundId || income) return fund.accountId != null || fund.id == draft.reservedFundId;
      if (fund.accountId == null || draft.sourceAccountId == null) return false;
      final entries = fundEntries(fund, data.transactions.where((t) => t.id != widget.editing?.id));
      return (reservedBalances(fund.accountId!, fund.amountMinor, entries, through: draft.date)?[draft.sourceAccountId] ?? 0) > 0;
    }).toList();
    if (options.isEmpty) return const [];
    return [
      DropdownButtonFormField<String?>(
        initialValue: draft.reservedFundId,
        isExpanded: true,
        decoration: InputDecoration(
            labelText: income ? 'Destinar a una reserva' : (draft.type == TransactionType.transfer ? 'Trasladar dinero reservado' : 'Pagar con dinero reservado'),
            border: const OutlineInputBorder()),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('No')),
          for (final f in options) DropdownMenuItem<String?>(value: f.id, child: Text(f.name)),
        ],
        onChanged: (v) => setState(() {
          draft.reservedFundId = v;
          if (v != null && _reserved.text.trim().isEmpty) _reserved.text = _amount.text;
        }),
      ),
      if (draft.reservedFundId != null) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _reserved,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(
              labelText: income
                  ? 'Parte que va a la reserva (€)'
                  : (draft.type == TransactionType.transfer ? 'Parte de la reserva que se traslada (€)' : 'Parte pagada con la reserva (€)'),
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 4),
        Text(
            income
                ? 'Esa parte no cuenta como ingreso del día a día. Si el ingreso es posterior a la reserva, la aumenta (por ejemplo, intereses que decides guardar en ella).'
                : (draft.type == TransactionType.transfer
                    ? 'La reserva acompaña al dinero hasta la cuenta de destino.'
                    : 'Esa parte no cuenta en tus presupuestos ni en el gasto del día a día; lo que supere la reserva, sí.'),
            style: Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height: 12),
    ];
  }

  /// The fee of an order and the split it gives: what is invested, the fee and the total that left the cash.
  List<Widget> _feeFields(BuildContext context) {
    final total = parseAmount(_amount.text) ?? 0, fee = _feeMinor;
    final problem = total > 0 ? validateSplit(totalMinor: total, feeMinor: fee) : null;
    final hint = Theme.of(context).hintColor;
    return [
      const SizedBox(height: 12),
      TextField(
        controller: _fee,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: const InputDecoration(
          labelText: 'Comisión de la orden (€, opcional)',
          helperText: 'El banco no la envía aparte: escríbela si la hubo. Se descuenta del efectivo, no se invierte.',
          helperMaxLines: 4,
          border: OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      if (total > 0)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            problem ?? 'Se invierten ${money(total - fee)}${fee > 0 ? ' · comisión ${money(fee)}' : ''} · salida total del efectivo ${money(total)}',
            style: TextStyle(fontSize: 12, color: problem == null ? hint : Pulso.of(context).expense),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pulso = Pulso.of(context);
    final accounts = data.accounts.where((a) => !a.isArchived).toList();
    final categories = data.categories.where((c) => categorySupports(c, draft.type)).toList();
    final isBanking = widget.editing?.isBanking ?? false;
    if (draft.categoryId != null && !categories.any((c) => c.id == draft.categoryId)) draft.categoryId = null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.editing == null ? 'Nuevo movimiento' : 'Editar movimiento', style: const TextStyle(fontWeight: FontWeight.w700))),
      body: accounts.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Primero necesitas una cuenta.', textAlign: TextAlign.center)))
          // While saving nothing underneath can be touched: no menu opens over a screen about to close.
          : AbsorbPointer(
              absorbing: _saving,
              child: ListView(padding: const EdgeInsets.all(16), children: [
              if (isBanking)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('Viene de tu banco: si cambias el importe, la fecha o la cuenta, tu versión se conserva en las próximas descargas.',
                      style: TextStyle(color: pulso.warning, fontSize: 13)),
                ),
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(value: TransactionType.expense, label: Text('Gasto')),
                  ButtonSegment(value: TransactionType.income, label: Text('Ingreso')),
                  ButtonSegment(value: TransactionType.transfer, label: Text('Traspaso')),
                ],
                selected: {
                  draft.type == TransactionType.fee
                      ? TransactionType.expense
                      : draft.type == TransactionType.interest
                          ? TransactionType.income
                          : draft.type
                },
                onSelectionChanged: (value) => setState(() => _changeType(value.first)),
              ),
              if (draft.type == TransactionType.transfer && draft.sourceAccountId == null && draft.destinationAccountId != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('El dinero entró en ${data.account(draft.destinationAccountId)?.name ?? 'esta cuenta'}: elige de qué cuenta salió.',
                      style: TextStyle(color: pulso.warning, fontSize: 13)),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                autofocus: widget.editing == null,
                decoration: InputDecoration(labelText: _investing ? 'Importe total cargado (€)' : 'Importe (€)', border: const OutlineInputBorder()),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                onChanged: (_) {
                  if (_investing) setState(() {});
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    labelText: 'Concepto',
                    helperText: draft.categoryId == null ? null : 'Si lo dejas vacío, se usa el nombre de la categoría.',
                    border: const OutlineInputBorder()),
                onChanged: (text) {
                  if (_categoryChosen) return;
                  final suggested = matchRule(text, draft.type, data);
                  if (suggested?.id != draft.categoryId) setState(() => draft.categoryId = suggested?.id);
                  _propose();
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                // Rebuilt when the type moves the account from one side to the other.
                key: ValueKey('desde-${draft.type.name}-${draft.sourceAccountId}'),
                initialValue: draft.sourceAccountId,
                isExpanded: true,
                decoration: InputDecoration(labelText: draft.type == TransactionType.transfer ? 'Desde' : 'Cuenta', border: const OutlineInputBorder()),
                items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis))],
                onChanged: (value) => setState(() => draft.sourceAccountId = value),
              ),
              if (draft.type == TransactionType.transfer) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('hacia-${draft.destinationAccountId}'),
                  initialValue: draft.destinationAccountId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Hacia', border: OutlineInputBorder()),
                  items: [
                    for (final a in accounts.where((a) => a.id != draft.sourceAccountId))
                      DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis))
                  ],
                  onChanged: (value) => setState(() => draft.destinationAccountId = value),
                ),
                if (_investing) ..._feeFields(context),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                // Rebuilt when a rule or the AI proposal changes the category.
                key: ValueKey('category-${draft.categoryId}'),
                initialValue: draft.categoryId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoría (opcional)', helperText: 'Puedes ponerla más tarde.', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Sin categoría')),
                  for (final c in categories)
                    DropdownMenuItem<String?>(
                        value: c.id,
                        child: Row(children: [
                          CircleAvatar(radius: 6, backgroundColor: colorFromHex(c.colorHex)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                        ])),
                ],
                onChanged: (value) => setState(() {
                  draft.categoryId = value;
                  _categoryChosen = true;
                  _proposal = null;
                }),
              ),
              if (draft.type == TransactionType.transfer &&
                  !_investing &&
                  draft.destinationAccountId != null &&
                  (data.category(draft.categoryId)?.name.toLowerCase().contains('invers') ?? false))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Si es una aportación a tu cartera, marca la cuenta de destino como «Inversión» en Cuentas: así cuenta como aportación del mes.',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              if (!_categoryChosen && _proposal != null && draft.categoryId == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      draft.categoryId = _proposal!.id;
                      _categoryChosen = true;
                      _proposal = null;
                    }),
                    icon: const Icon(Icons.auto_awesome),
                    label: Text('Sugerencia: ${_proposal!.name}'),
                  ),
                ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: const Text('Fecha'),
                trailing: Text(DateFormat("d 'de' MMMM yyyy", 'es').format(draft.date)),
                onTap: () async {
                  final picked = await showDatePicker(context: context, initialDate: draft.date, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (picked != null) {
                    setState(() => draft.date = DateTime(picked.year, picked.month, picked.day, draft.date.hour, draft.date.minute));
                  }
                },
              ),
              if (draft.categoryId != null && draft.type != TransactionType.transfer && _categoryChosen && _description.text.trim().length >= 3)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v ?? false),
                  title: Text('Recordar: «${_description.text.trim()}» será siempre de esta categoría'),
                ),
              // Less frequent details, folded: commission or interest, reserved money, notes and the bank check. Open when
              // editing a movement that already uses them.
              Disclosure(
                title: 'Más opciones',
                initiallyOpen: widget.editing != null &&
                    (draft.type == TransactionType.fee || draft.type == TransactionType.interest || draft.reservedFundId != null || draft.notes.isNotEmpty),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (draft.type == TransactionType.expense ||
                      draft.type == TransactionType.fee ||
                      draft.type == TransactionType.income ||
                      draft.type == TransactionType.interest)
                    Wrap(spacing: 8, children: [
                      if (draft.type == TransactionType.expense || draft.type == TransactionType.fee)
                        ChoiceChip(
                            label: const Text('Comisión'),
                            selected: draft.type == TransactionType.fee,
                            onSelected: (on) => setState(() => draft.type = on ? TransactionType.fee : TransactionType.expense)),
                      if (draft.type == TransactionType.income || draft.type == TransactionType.interest)
                        ChoiceChip(
                            label: const Text('Interés'),
                            selected: draft.type == TransactionType.interest,
                            onSelected: (on) => setState(() => draft.type = on ? TransactionType.interest : TransactionType.income)),
                    ]),
                  if (!draft.type.countsAsIncome || incomeReserves) ..._reserveFields(),
                  TextField(
                    controller: _notes,
                    maxLines: 3,
                    minLines: 1,
                    decoration: const InputDecoration(labelText: 'Notas (opcional)', border: OutlineInputBorder()),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Comprobado con el banco'),
                    value: draft.isReconciled,
                    onChanged: (value) => setState(() => draft.isReconciled = value),
                  ),
                ]),
              ),
              if (_message != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!, style: TextStyle(color: pulso.expense))),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFF0F766E)),
                child: Text(_saving ? 'Guardando…' : (widget.editing == null ? 'Guardar movimiento' : 'Guardar cambios')),
              ),
              if (widget.editing == null) ...[
                const SizedBox(height: 8),
                Text('Si se parece mucho a otro movimiento, quedará marcado como posible duplicado para que lo revises.',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ]),
            ),
    );
  }
}
