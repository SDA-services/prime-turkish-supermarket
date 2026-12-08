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
          label: 'Remove and Refund ${aed(product.price)}',
          kind: ActionKind.ghost,
          onTap: () {
            team.remove(order, productId);
            Navigator.of(sheetContext).pop();
          },
        ),
      ],
    );
  });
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
