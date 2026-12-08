import 'package:material_ui/material_ui.dart';

import '../catalog.dart';
import '../data.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/order_map.dart';
import '../widgets/product_image.dart';
import '../widgets/sheets.dart';
import 'chat_screen.dart';

/// One order from start to finish. The screen changes with the stage:
/// confirm, pack, start, drive, hand over, give feedback.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  static const List<String> _handoverOptions = ['Handed to customer', 'Left at the door', _notReachable];
  static const String _notReachable = 'Customer not reachable';
  static const List<String> _feedbackTags = [
    'All good',
    'Address hard to find',
    'Long wait at the door',
    'Customer was unhappy',
    'Bag or item damaged',
  ];

  String? _handover;
  final Set<String> _tags = <String>{};
  final TextEditingController _handoverNote = TextEditingController();
  final TextEditingController _feedbackNote = TextEditingController();

  @override
  void dispose() {
    _handoverNote.dispose();
    _feedbackNote.dispose();
    super.dispose();
  }

  void _back() => Navigator.of(context).pop();

  Future<void> _decline(TeamModel team, Order order) async {
    final reason = await showDeclineSheet(context);
    if (reason == null || !mounted) {
      return;
    }
    team.decline(order, reason);
    _back();
  }

  Future<void> _reportProblem(TeamModel team, Order order) async {
    final report = await showProblemSheet(context);
    if (report == null) {
      return;
    }
    team.reportProblem(order, report.$1, report.$2);
  }

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final order = team.order(widget.orderId);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _Header(order: order, onBack: _back),
          Expanded(
            child: ListView(
              // A new stage starts at the top again.
              key: ValueKey<Stage>(order.stage),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              children: _content(team, order),
            ),
          ),
          BottomBar(child: _actions(team, order)),
        ],
      ),
    );
  }

  // ---- what the screen shows per stage ----

  List<Widget> _content(TeamModel team, Order order) {
    final customer = _CustomerCard(order: order);
    final problem = _ProblemLink(onTap: () => _reportProblem(team, order));
    switch (order.stage) {
      case Stage.fresh:
        return [customer, _Items(order: order, checklist: false)];
      case Stage.packing:
        return [_Items(order: order, checklist: true), const SizedBox(height: 14), customer, problem];
      case Stage.ready:
        return [
          SectionCard(
            color: AppColors.brandSoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const AppIcon('check', size: 24, color: AppColors.brand),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${order.pieces} items packed', style: body(16, weight: FontWeight.w600)),
                      Text('Take the bag and start when you leave the store.', style: body(14, color: AppColors.secondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          customer,
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(height: 150, child: OrderMap(order: order)),
          ),
          problem,
        ];
      case Stage.onWay:
        return [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 190,
              child: Stack(
                children: [
                  Positioned.fill(child: OrderMap(order: order, showRoute: true)),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(14)),
                      child: Text(order.distance.isEmpty ? order.area : '${order.distance} from the store', style: body(13, weight: FontWeight.w600)),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Pressable(
                      // Opens Google Maps (or the phone's maps app) with the route.
                      onTap: () async {
                        if (!team.live) {
                          team.say('Opens the route in your maps app');
                          return;
                        }
                        if (!await openNavigation(order)) {
                          team.say('No maps app found on this phone');
                        }
                      },
                      label: 'Navigate',
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(22)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const AppIcon('nav', size: 18, color: AppColors.white),
                            const SizedBox(width: 6),
                            Text('Navigate', style: body(15, color: AppColors.white, weight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(10, 12, 14, 12),
            child: Row(
              children: [
                LiveDot(active: team.share),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        team.share ? 'Sharing live location' : 'Location sharing paused',
                        style: body(16, weight: FontWeight.w600),
                      ),
                      Text(
                        team.share ? '${order.firstName} sees you on the map until you deliver.' : 'The customer cannot see where you are.',
                        style: body(14, color: AppColors.secondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppSwitch(value: team.share, onChanged: team.setShare, label: 'Share live location'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          customer,
          problem,
        ];
      case Stage.arrived:
        return [
          customer,
          const SectionTitle('How did the handover go?'),
          for (final option in _handoverOptions)
            PickRow(
              label: option,
              selected: _handover == option,
              onTap: () => setState(() => _handover = option),
            ),
          const FieldLabel('Note for the store (optional)'),
          TextField(
            controller: _handoverNote,
            minLines: 2,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            style: body(16),
            decoration: fieldDecoration('e.g. left with the concierge'),
          ),
        ];
      case Stage.done:
        final feedback = order.feedback;
        return [
          SectionCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
                  child: const AppIcon('check', size: 28),
                ),
                const SizedBox(height: 10),
                Text(order.when, style: display(22), textAlign: TextAlign.center),
                const SizedBox(height: 2),
                Text(
                  '${order.handover ?? 'Delivered'} · ${order.customer}',
                  style: body(16, color: AppColors.secondary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          if (feedback != null) ...[
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const AppIcon('check', size: 22, color: AppColors.brand),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Feedback sent to the store', style: body(16, weight: FontWeight.w600)),
                        Text(feedback, style: body(14, color: AppColors.secondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SectionTitle('Anything to report?'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in _feedbackTags)
                  TagChip(
                    label: tag,
                    selected: _tags.contains(tag),
                    onTap: () => setState(() {
                      if (!_tags.remove(tag)) {
                        _tags.add(tag);
                      }
                    }),
                  ),
              ],
            ),
            const FieldLabel('Note (optional)'),
            TextField(
              controller: _feedbackNote,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              style: body(16),
              decoration: fieldDecoration('What should the store know?'),
            ),
            const SizedBox(height: 12),
            ActionButton(
              label: 'Send Feedback',
              kind: ActionKind.ghost,
              onTap: () {
                if (team.sendFeedback(order, _tags, _feedbackNote.text.trim())) {
                  _feedbackNote.clear();
                  setState(_tags.clear);
                }
              },
            ),
          ],
          _Items(order: order, checklist: false),
        ];
      case Stage.declined:
        return [
          SectionCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text('You passed this order on', style: body(17, weight: FontWeight.w600), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('The store assigns it to someone else.', style: body(16, color: AppColors.secondary), textAlign: TextAlign.center),
              ],
            ),
          ),
        ];
    }
  }

  // ---- the button at the bottom per stage ----

  Widget _actions(TeamModel team, Order order) {
    switch (order.stage) {
      case Stage.fresh:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ActionButton(label: 'Confirm Order', onTap: () => team.confirm(order)),
            Pressable(
              onTap: () => _decline(team, order),
              label: 'I can’t take this order',
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Text('I Can’t Take This Order', style: body(15, color: AppColors.secondary, weight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        );
      case Stage.packing:
        return _WithHint(
          hint: order.allHandled ? null : 'Tick every item first, or mark it as not available.',
          button: ActionButton(
            label: 'Packed, Ready to Go',
            icon: 'check',
            onTap: order.allHandled ? () => team.markPacked(order) : null,
          ),
        );
      case Stage.ready:
        return _WithHint(
          hint: team.share
              ? 'Your live location is shared with the customer while you drive.'
              : 'Location sharing is off. The customer will not see you on the map.',
          button: ActionButton(label: 'Start Delivery', icon: 'nav', onTap: () => team.start(order)),
        );
      case Stage.onWay:
        return ActionButton(
          label: 'I’ve Arrived',
          onTap: () {
            setState(() => _handover = null);
            team.arrive(order);
          },
        );
      case Stage.arrived:
        final handover = _handover;
        if (handover == _notReachable) {
          return ActionButton(
            label: 'Report and Return to Store',
            icon: 'alert',
            kind: ActionKind.warn,
            onTap: () => team.unreachable(order),
          );
        }
        return _WithHint(
          hint: handover == null ? 'Choose how the order was handed over.' : null,
          button: ActionButton(
            label: 'Complete Delivery',
            onTap: handover == null
                ? null
                : () {
                    team.complete(order, handover, _handoverNote.text.trim());
                    _handoverNote.clear();
                  },
          ),
        );
      case Stage.done:
      case Stage.declined:
        return ActionButton(label: 'Back to Orders', onTap: _back);
    }
  }
}

class _WithHint extends StatelessWidget {
  const _WithHint({required this.button, required this.hint});

  final Widget button;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final text = hint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button,
        if (text != null) ...[
          const SizedBox(height: 8),
          Text(text, style: body(14, color: AppColors.secondary), textAlign: TextAlign.center),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({required this.order, required this.onBack});

  final Order order;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final problem = order.problem;
    return HeroHeader(
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CircleButton(icon: 'chev_left', label: 'Back', onTap: onBack),
                  StatusChip(order.stage),
                ],
              ),
              Semantics(header: true, child: Text('#${order.id}', style: display(20, color: AppColors.white))),
            ],
          ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [Flexible(child: ProblemChip('$problem · store informed'))],
              ),
            ),
          if (order.stage != Stage.declined)
            Padding(padding: const EdgeInsets.only(top: 16), child: _Steps(current: order.stage.step)),
        ],
      ),
    );
  }
}

/// Four steps with a line between them: finished, current, still to come.
class _Steps extends StatelessWidget {
  const _Steps({required this.current});

  final int current;

  static const List<String> _names = ['Confirm', 'Pack', 'Deliver', 'Done'];
  static const Color _line = Color(0x4DFFFFFF);
  static const Color _none = Color(0x00FFFFFF);

  @override
  Widget build(BuildContext context) {
    final position = current >= _names.length ? 'all steps done' : 'step ${current + 1} of ${_names.length}, ${_names[current]}';
    return Semantics(
      label: 'Progress: $position',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _names.length; i++)
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: 22,
                    child: Row(
                      children: [
                        Expanded(child: Container(height: 3, color: i == 0 ? _none : (i - 1 < current ? AppColors.lime : _line))),
                        _dot(i),
                        Expanded(
                          child: Container(height: 3, color: i == _names.length - 1 ? _none : (i < current ? AppColors.lime : _line)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _names[i],
                    style: body(
                      12,
                      color: i <= current ? AppColors.white : AppColors.mint,
                      weight: i == current ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dot(int i) {
    if (i < current) {
      return Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
        child: const AppIcon('check', size: 13),
      );
    }
    final now = i == current;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF0A5A32),
        shape: BoxShape.circle,
        border: Border.all(color: now ? AppColors.lime : const Color(0xFF7FB596), width: 3),
      ),
      child: now
          ? Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.white, shape: BoxShape.circle))
          : null,
    );
  }
}

// ----------------------------------------------------------- order parts

/// Who the order is for, with chat and call buttons.
class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final unread = team.unread[order.id] ?? 0;
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(order.initials),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(order.customer, style: body(17, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(order.when, style: body(14, color: AppColors.secondary)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleButton(
                    icon: 'chat',
                    label: unread > 0 ? 'Chat with ${order.customer}, $unread unread' : 'Chat with ${order.customer}',
                    onTap: () => open<void>(context, ChatScreen(chatId: order.id)),
                    background: AppColors.brandSoft,
                    color: AppColors.brand,
                    iconSize: 20,
                  ),
                  if (unread > 0) Positioned(top: -4, right: -4, child: CountBadge(unread)),
                ],
              ),
              const SizedBox(width: 8),
              CircleButton(
                icon: 'phone',
                label: 'Call ${order.customer}',
                onTap: () => team.dial(order.id),
                background: AppColors.brandSoft,
                color: AppColors.brand,
                iconSize: 20,
              ),
            ],
          ),
          InfoLine(icon: 'pin', text: '${order.address}, ${order.area} · ${order.distance}', color: AppColors.ink),
          if (order.note.isNotEmpty) InfoLine(icon: 'tag', text: '“${order.note}”'),
        ],
      ),
    );
  }
}

class _ProblemLink extends StatelessWidget {
  const _ProblemLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Pressable(
          onTap: onTap,
          label: 'Report a problem',
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon('alert', size: 18, color: AppColors.warn),
                const SizedBox(width: 6),
                Text('Report a Problem', style: body(15, color: AppColors.warn, weight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The products of the order. As a checklist while packing.
class _Items extends StatelessWidget {
  const _Items({required this.order, required this.checklist});

  final Order order;
  final bool checklist;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Items (${order.pieces})',
          detail: checklist ? '· ${order.handled} of ${order.items.length} products done' : null,
        ),
        SectionCard(
          padding: EdgeInsets.fromLTRB(checklist ? 4 : 14, 4, 14, 4),
          child: Column(
            children: [
              for (var i = 0; i < order.items.length; i++) ...[
                if (i > 0) Container(height: 1, color: AppColors.separator),
                _ItemRow(order: order, item: order.items[i], checklist: checklist),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Row(
            children: [
              Expanded(child: Text('Paid online, incl. delivery', style: body(15, color: AppColors.secondary))),
              Text(aed(order.total), style: body(15, weight: FontWeight.w700)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.order, required this.item, required this.checklist});

  final Order order;
  final OrderItem item;
  final bool checklist;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final Product product = item.product;
    final Product? swap = order.replacementFor(item.productId);
    final removed = order.isRemoved(item.productId);
    final gone = swap != null || removed;
    final packed = order.packed.contains(item.productId);
    final shown = swap ?? product;
    final less = order.packedAmounts[item.productId];

    final details = <String>[
      shown.unit,
      if (swap != null) 'replaces ${product.name}',
      if (removed) 'removed, customer informed',
      if (less != null) 'less packed, customer pays only this',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (checklist && gone)
            SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: AppIcon(swap != null ? 'check' : 'x', size: 20, color: swap != null ? AppColors.brand : AppColors.warn),
              ),
            ),
          if (checklist && !gone)
            _CheckBox(
              checked: packed,
              label: '${product.name} packed',
              onTap: () => team.togglePacked(order, item.productId),
            ),
          ProductImage(shown),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  less != null ? '${amountText(less)} of ${item.quantity} × ${shown.name}' : '${item.quantity} × ${shown.name}',
                  style: body(16, color: removed ? AppColors.secondary : AppColors.ink, weight: FontWeight.w600).copyWith(
                    decoration: removed ? TextDecoration.lineThrough : TextDecoration.none,
                  ),
                ),
                Text(details, style: body(13, color: AppColors.secondary)),
              ],
            ),
          ),
          if (checklist && !gone && !packed)
            Pressable(
              onTap: () => showMissingSheet(context, order, item.productId),
              label: '${product.name} is not available',
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text('Missing', style: body(15, color: AppColors.warn, weight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.checked, required this.label, required this.onTap});

  final bool checked;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: checked,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: checked ? AppColors.brand : AppColors.white,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: checked ? AppColors.brand : AppColors.muted, width: 2),
              ),
              child: checked ? const AppIcon('check', size: 18, color: AppColors.white) : null,
            ),
          ),
        ),
      ),
    );
  }
}
