import 'package:material_ui/material_ui.dart';

import '../data.dart';
import '../shop.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets/controls.dart';
import 'chat_screen.dart';
import 'order_screen.dart';

/// The three tabs after login: Orders, Chats, Profile.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: _tab,
        children: [
          const _OrdersTab(),
          const _ChatsTab(),
          _ProfileTab(onShowOrders: () => setState(() => _tab = 0)),
        ],
      ),
      bottomNavigationBar: _TabBar(
        index: _tab,
        unread: team.unreadTotal,
        onSelect: (index) => setState(() => _tab = index),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.unread, required this.onSelect});

  final int index;
  final int unread;
  final ValueChanged<int> onSelect;

  static const List<(String, String)> _tabs = [('box', 'Orders'), ('chat', 'Chats'), ('user', 'Profile')];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: AppColors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: Pressable(
                    onTap: () => onSelect(i),
                    selected: i == index,
                    label: i == 1 && unread > 0 ? '${_tabs[i].$2}, $unread unread' : _tabs[i].$2,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 49),
                      child: Column(
                        // Without this the bar would grow to the full screen height.
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 56,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: i == index ? AppColors.brandSoft : const Color(0x00FFFFFF),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: AppIcon(_tabs[i].$1, size: 24, color: i == index ? AppColors.brand : AppColors.secondary),
                              ),
                              if (i == 1 && unread > 0) Positioned(top: -4, right: 6, child: CountBadge(unread)),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _tabs[i].$2,
                            style: body(11, color: i == index ? AppColors.brand : AppColors.secondary, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- orders

class _OrdersTab extends StatelessWidget {
  const _OrdersTab();

  static const Map<OrderGroup, (String, String)> _empty = {
    OrderGroup.fresh: ('No new orders', 'New orders show up here as soon as a customer has paid.'),
    OrderGroup.active: ('Nothing in progress', 'Confirm a new order to start packing.'),
    OrderGroup.done: ('No deliveries yet today', 'Finished orders are listed here.'),
  };

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final list = team.inGroup(team.filter);
    final live = team.liveOrder;
    final empty = _empty[team.filter]!;
    return Column(
      children: [
        HeroHeader(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(team.live ? Shop.name : '${Shop.name} · Shift until 10:00 pm', style: body(13, color: AppColors.mint)),
                        Semantics(header: true, child: Text('Hello, ${team.firstName}', style: display(28, color: AppColors.white))),
                      ],
                    ),
                  ),
                  Avatar(team.initials, fontSize: 16),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.only(left: 10, right: 6),
                decoration: BoxDecoration(color: const Color(0x24FFFFFF), borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    LiveDot(active: team.online),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        team.online ? 'Online · you receive new orders' : 'Offline · no new orders',
                        style: body(15, color: AppColors.white, weight: FontWeight.w600),
                      ),
                    ),
                    AppSwitch(value: team.online, onChanged: team.setOnline, label: 'Receive new orders'),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            children: [
              if (live != null) _LiveBanner(order: live, sharing: team.share),
              _GroupFilter(
                selected: team.filter,
                count: team.count,
                onSelect: team.setFilter,
              ),
              const SizedBox(height: 14),
              if (list.isEmpty)
                SectionCard(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  child: Column(
                    children: [
                      const AppIcon('box', size: 32, color: AppColors.brand),
                      const SizedBox(height: 8),
                      Text(empty.$1, style: body(17, weight: FontWeight.w600), textAlign: TextAlign.center),
                      const SizedBox(height: 4),
                      Text(empty.$2, style: body(15, color: AppColors.secondary), textAlign: TextAlign.center),
                    ],
                  ),
                )
              else
                for (final order in list) _OrderCard(order: order),
            ],
          ),
        ),
      ],
    );
  }
}

/// Reminder that the phone is sharing its location, with a way to the order.
class _LiveBanner extends StatelessWidget {
  const _LiveBanner({required this.order, required this.sharing});

  final Order order;
  final bool sharing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () => open<void>(context, OrderScreen(orderId: order.id)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              LiveDot(active: sharing),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${sharing ? 'Sharing live location' : 'Location sharing paused'} · #${order.id}',
                  style: body(15, color: AppColors.brand, weight: FontWeight.w600),
                ),
              ),
              const AppIcon('chev_right', size: 18, color: AppColors.brand),
            ],
          ),
        ),
      ),
    );
  }
}

/// New / Active / Done, each with its number of orders.
class _GroupFilter extends StatelessWidget {
  const _GroupFilter({required this.selected, required this.count, required this.onSelect});

  final OrderGroup selected;
  final int Function(OrderGroup group) count;
  final ValueChanged<OrderGroup> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final group in OrderGroup.values)
            Expanded(
              child: Pressable(
                onTap: () => onSelect(group),
                selected: group == selected,
                label: '${group.label}, ${count(group)} orders',
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: group == selected ? AppColors.white : const Color(0x00FFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: group == selected
                        ? const [BoxShadow(color: Color(0x24000000), blurRadius: 3, offset: Offset(0, 1))]
                        : null,
                  ),
                  child: Text('${group.label} (${count(group)})', style: body(15, weight: FontWeight.w600), maxLines: 1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final problem = order.problem;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () => open<void>(context, OrderScreen(orderId: order.id)),
        child: SectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('#${order.id}', style: display(18)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusChip(order.stage),
                        if (problem != null) ProblemChip(problem),
                      ],
                    ),
                  ),
                ],
              ),
              InfoLine(icon: 'user', text: '${order.customer} · ${order.area}', color: AppColors.ink, strong: true),
              InfoLine(icon: 'clock', text: order.when),
              InfoLine(icon: 'basket', text: '${order.pieces} items · ${aed(order.total)} · ${order.distance}'),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- chats

class _ChatsTab extends StatelessWidget {
  const _ChatsTab();

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final ids = team.chatIds;
    return DarkStatusIcons(
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          children: [
            Semantics(header: true, child: Text('Chats', style: display(34))),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  for (var i = 0; i < ids.length; i++) ...[
                    if (i > 0) Container(height: 1, color: AppColors.separator),
                    _ChatRow(chatId: ids[i]),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'A chat with a customer opens with the order and closes one hour after delivery.',
              style: body(14, color: AppColors.secondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.chatId});

  final String chatId;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final store = chatId == TeamModel.storeChat;
    final messages = team.messages(chatId);
    final last = messages.isEmpty ? 'No messages yet' : messages.last.text;
    final unread = team.unread[chatId] ?? 0;
    return Pressable(
      onTap: () => open<void>(context, ChatScreen(chatId: chatId)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Row(
          children: [
            if (store)
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.brandSoft, shape: BoxShape.circle),
                child: const AppIcon('shop', size: 22, color: AppColors.brand),
              )
            else
              Avatar(team.order(chatId).initials),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(team.chatTitle(chatId), style: body(16, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    store ? last : '#$chatId · $last',
                    style: body(14, color: AppColors.secondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (unread > 0) CountBadge(unread) else const AppIcon('chev_right', size: 18, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- profile

class _ProfileTab extends StatelessWidget {
  const _ProfileTab({required this.onShowOrders});

  /// Switches to the orders tab, used after the sample order was added.
  final VoidCallback onShowOrders;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    return DarkStatusIcons(
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          children: [
            Semantics(header: true, child: Text('Profile', style: display(34))),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Avatar(team.initials, size: 56, fontSize: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(team.staffName, style: body(18, weight: FontWeight.w600)),
                        Text('${team.roleLabel} · ${Shop.name}', style: body(15, color: AppColors.secondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _Figure(value: '${team.deliveredToday}', caption: 'deliveries today')),
                const SizedBox(width: 12),
                Expanded(child: _Figure(value: '${team.count(OrderGroup.active)}', caption: 'orders in progress')),
              ],
            ),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  _Setting(
                    icon: 'bell',
                    title: 'Receive new orders',
                    detail: team.online ? 'You are online' : 'You are offline',
                    value: team.online,
                    onChanged: team.setOnline,
                  ),
                  Container(height: 1, color: AppColors.separator),
                  _Setting(
                    icon: 'pin',
                    title: 'Share location while driving',
                    detail: team.share ? 'Customers follow their order live' : 'Customers cannot see where you are',
                    value: team.share,
                    onChanged: team.setShare,
                  ),
                  Container(height: 1, color: AppColors.separator),
                  _Setting(
                    icon: 'phone',
                    title: 'Calls from customers',
                    detail: team.calls ? 'Through the app, your number stays hidden' : 'Customers can only write to you',
                    value: team.calls,
                    onChanged: team.setCalls,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Staff ID', style: body(16, color: AppColors.secondary))),
                      Text(team.staffId, style: body(16, weight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your account is managed by the store owner in the dashboard. Ask them to change your name, phone number or password.',
                    style: body(14, color: AppColors.secondary),
                  ),
                  const SizedBox(height: 12),
                  ActionButton(label: 'Log Out', icon: 'logout', kind: ActionKind.ghost, onTap: team.logOut),
                ],
              ),
            ),
            if (!team.live) const SizedBox(height: 12),
            if (!team.live) SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Prototype: try what happens when', style: body(15, weight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  ActionButton(
                    label: 'A new order comes in',
                    icon: 'bell',
                    kind: ActionKind.ghost,
                    height: 48,
                    onTap: () {
                      if (team.addSampleOrder()) {
                        onShowOrders();
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  ActionButton(
                    label: 'A customer calls you',
                    icon: 'phone',
                    kind: ActionKind.ghost,
                    height: 48,
                    onTap: team.receiveSampleCall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.caption});

  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: display(28), maxLines: 1),
          Text(caption, style: body(14, color: AppColors.secondary)),
        ],
      ),
    );
  }
}

class _Setting extends StatelessWidget {
  const _Setting({required this.icon, required this.title, required this.detail, required this.value, required this.onChanged});

  final String icon;
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Row(
        children: [
          AppIcon(icon, size: 24, color: AppColors.brand),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: body(16, weight: FontWeight.w600)),
                  Text(detail, style: body(13, color: AppColors.secondary)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppSwitch(value: value, onChanged: onChanged, label: title),
        ],
      ),
    );
  }
}
