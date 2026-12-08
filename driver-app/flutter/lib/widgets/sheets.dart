import 'package:material_ui/material_ui.dart';

import '../data.dart';
import '../team.dart';
import '../theme.dart';
import 'controls.dart';

/// A product is not on the shelf: replace it or take it off the order.
Future<void> showMissingSheet(BuildContext context, Order order, String productId) {
  return showAppSheet<void>(context, (sheetContext) {
    final team = TeamScope.read(sheetContext);
    final product = order.items.firstWhere((item) => item.productId == productId, orElse: () => OrderItem(productId, 1)).product;
    final alternative = team.alternativeFor(order, productId);
    return SheetFrame(
      title: '${product.name} not available?',
      children: [
        const SizedBox(height: 4),
        Text('The customer gets a message either way.', style: body(15, color: AppColors.secondary)),
        const SizedBox(height: 14),
        if (alternative != null) ...[
          ActionButton(
            label: 'Replace with ${alternative.name}',
            onTap: () {
              team.replace(order, productId, alternative.id);
              Navigator.of(sheetContext).pop();
            },
          ),
          const SizedBox(height: 10),
        ],
        ActionButton(
          label: 'Less Is There',
          kind: ActionKind.ghost,
          onTap: () async {
            final item = order.items.firstWhere((i) => i.productId == productId, orElse: () => OrderItem(productId, 1));
            Navigator.of(sheetContext).pop();
            final amount = await showAppSheet<double>(context, (_) => _LessSheet(item: item));
            if (amount != null) {
              team.packLess(order, productId, amount);
            }
          },
        ),
        const SizedBox(height: 10),
        ActionButton(
          label: 'Remove from Order',
          kind: ActionKind.ghost,
          onTap: () {
            team.remove(order, productId);
            Navigator.of(sheetContext).pop();
          },
        ),
        const SizedBox(height: 6),
        Text('The customer pays only for what is packed.', style: body(13, color: AppColors.secondary)),
      ],
    );
  });
}

/// How much was packed when less than ordered was on the shelf (1.3 of 2 kg).
class _LessSheet extends StatefulWidget {
  const _LessSheet({required this.item});

  final OrderItem item;

  @override
  State<_LessSheet> createState() => _LessSheetState();
}

class _LessSheetState extends State<_LessSheet> {
  final TextEditingController _amount = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final value = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    final ordered = widget.item.quantity;
    if (value == null || value <= 0 || value >= ordered) {
      setState(() => _error = 'Enter an amount more than 0 and less than $ordered.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.item.product;
    return SheetFrame(
      title: 'How much did you pack?',
      children: [
        const SizedBox(height: 4),
        Text('${product.name}: ${widget.item.quantity} × ${product.unit} ordered.', style: body(15, color: AppColors.secondary)),
        const FieldLabel('Packed amount'),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: body(18),
          decoration: fieldDecoration('for example 1.3'),
          onSubmitted: (_) => _save(),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: body(14, color: AppColors.warn))),
        const SizedBox(height: 12),
        ActionButton(label: 'Save and Tell the Customer', onTap: _save),
      ],
    );
  }
}

/// Asks why the rider cannot take a new order. Returns the reason, or null.
Future<String?> showDeclineSheet(BuildContext context) {
  return showAppSheet<String>(context, (_) => const _DeclineSheet());
}

/// Asks what went wrong. Returns the reason and an optional note, or null.
Future<(String, String)?> showProblemSheet(BuildContext context) {
  return showAppSheet<(String, String)>(context, (_) => const _ProblemSheet());
}

class _DeclineSheet extends StatefulWidget {
  const _DeclineSheet();

  @override
  State<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends State<_DeclineSheet> {
  static const List<String> _reasons = ['On another delivery', 'My shift is ending', 'Vehicle problem', 'Other reason'];

  String? _reason;

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    return SheetFrame(
      title: 'Why can’t you take it?',
      children: [
        const SizedBox(height: 12),
        for (final option in _reasons)
          PickRow(label: option, selected: reason == option, onTap: () => setState(() => _reason = option)),
        const SizedBox(height: 4),
        ActionButton(
          label: 'Pass Order to the Store',
          onTap: reason == null ? null : () => Navigator.of(context).pop(reason),
        ),
      ],
    );
  }
}

class _ProblemSheet extends StatefulWidget {
  const _ProblemSheet();

  @override
  State<_ProblemSheet> createState() => _ProblemSheetState();
}

class _ProblemSheetState extends State<_ProblemSheet> {
  static const List<String> _reasons = [
    'Customer not reachable',
    'Address not found',
    'Running late',
    'Vehicle problem',
    'Something else',
  ];

  String? _reason;
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    return SheetFrame(
      title: 'Report a Problem',
      children: [
        const SizedBox(height: 12),
        for (final option in _reasons)
          PickRow(label: option, selected: reason == option, onTap: () => setState(() => _reason = option)),
        const FieldLabel('What happened? (optional)'),
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          style: body(16),
          decoration: fieldDecoration('A short note helps the store'),
        ),
        const SizedBox(height: 12),
        ActionButton(
          label: 'Send to the Store',
          onTap: reason == null ? null : () => Navigator.of(context).pop((reason, _note.text.trim())),
        ),
      ],
    );
  }
}
