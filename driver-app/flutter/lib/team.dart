import 'dart:async';

import 'package:flutter/widgets.dart';

import 'catalog.dart';
import 'data.dart';
import 'theme.dart';

enum CallPhase { incoming, outgoing, active }

class CallState {
  CallState(this.orderId, this.phase);

  final String orderId;
  CallPhase phase;
  int seconds = 0;
  bool muted = false;
  bool speaker = false;

  String get clock => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// Everything the app knows and can do: the logged-in rider, the orders, the
/// chats and a running call. All data is sample data kept in memory.
///
/// Each method marked "stand-in" is where the real app talks to the shop's
/// server (orders, chat, live location) or to the phone (calls, maps).
class TeamModel extends ChangeNotifier {
  static const String storeChat = 'store';

  static const List<String> quickReplies = [
    'I’m on my way.',
    'I’m downstairs.',
    'I can’t find the entrance. Where should I go?',
    'Running about 10 minutes late, sorry.',
  ];

  bool loggedIn = false;
  String staffId = 'RK-1042';

  /// Receives new orders.
  bool online = true;

  /// Customers may call through the app.
  bool calls = true;

  /// Shares the live location with the customer while driving.
  bool share = true;

  OrderGroup filter = OrderGroup.fresh;
  List<Order> orders = sampleOrders();
  Map<String, List<ChatMessage>> chats = sampleChats();
  Map<String, int> unread = <String, int>{'BQ-2049': 1, storeChat: 1};

  CallState? call;

  /// Short confirmation shown at the top of the screen for a moment.
  String? toast;

  String? _openChat;
  int _nextOrderNumber = 2052;
  Timer? _toastTimer;
  Timer? _callTimer;
  final List<Timer> _replyTimers = <Timer>[];

  // ---- account ----

  /// Returns an error text, or null when the login worked.
  /// Stand-in: the real app checks staff ID and password with the server.
  String? logIn(String id, String password) {
    if (id.trim().isEmpty || password.trim().isEmpty) {
      return 'Enter your staff ID and your password.';
    }
    staffId = id.trim();
    loggedIn = true;
    filter = OrderGroup.fresh;
    notifyListeners();
    return null;
  }

  void logOut() {
    loggedIn = false;
    notifyListeners();
  }

  void setOnline(bool value) {
    online = value;
    say(value ? 'You are online' : 'You are offline');
  }

  void setShare(bool value) {
    share = value;
    say(value ? 'Live location is shared' : 'Location sharing paused');
  }

  void setCalls(bool value) {
    calls = value;
    notifyListeners();
  }

  // ---- orders ----

  Order order(String id) => orders.firstWhere((o) => o.id == id, orElse: () => orders.first);

  List<Order> inGroup(OrderGroup group) => orders.where((o) => o.stage.group == group).toList();

  int count(OrderGroup group) => orders.where((o) => o.stage.group == group).length;

  /// The order that is being driven right now, if any.
  Order? get liveOrder {
    for (final o in orders) {
      if (o.stage == Stage.onWay) {
        return o;
      }
    }
    return null;
  }

  int get deliveredToday => orders.where((o) => o.stage == Stage.done).length;

  void setFilter(OrderGroup group) {
    filter = group;
    notifyListeners();
  }

  void _move(Order o, Stage stage) {
    o.stage = stage;
    if (stage.group != OrderGroup.fresh) {
      filter = stage.group;
    }
  }

  void confirm(Order o) {
    _move(o, Stage.packing);
    _add(o.id, ChatFrom.system, 'You confirmed the order. The customer was informed.');
    say('Order confirmed');
  }

  void decline(Order o, String reason) {
    o.stage = Stage.declined;
    filter = OrderGroup.fresh;
    _add(storeChat, ChatFrom.me, 'I can’t take #${o.id}: $reason.');
    say('Order passed back to the store');
  }

  void togglePacked(Order o, String productId) {
    if (!o.packed.remove(productId)) {
      o.packed.add(productId);
    }
    notifyListeners();
  }

  /// A product from the same shelf that is not on the order yet.
  Product? alternativeFor(Order o, String productId) {
    final product = Catalog.product(productId);
    for (final other in Catalog.products) {
      final onOrder = o.items.any((item) => item.productId == other.id);
      if (other.categoryId == product.categoryId && other.id != product.id && !onOrder) {
        return other;
      }
    }
    return null;
  }

  void replace(Order o, String productId, String replacementId) {
    o.unavailable[productId] = replacementId;
    final product = Catalog.product(productId);
    final replacement = Catalog.product(replacementId);
    _add(o.id, ChatFrom.me, '${product.name} is out of stock. I packed ${replacement.name} instead. Tell me if that is not okay.');
    say('Customer informed');
  }

  void remove(Order o, String productId) {
    o.unavailable[productId] = Order.removed;
    final product = Catalog.product(productId);
    _add(o.id, ChatFrom.me, '${product.name} is out of stock. I removed it and you get ${aed(product.price)} back.');
    say('Customer informed');
  }

  void markPacked(Order o) {
    _move(o, Stage.ready);
    say('Marked as packed');
  }

  /// Stand-in: the real app starts sending the phone's location here.
  void start(Order o) {
    _move(o, Stage.onWay);
    _add(o.id, ChatFrom.system, share ? 'You started the delivery. Live location is shared.' : 'You started the delivery.');
    notifyListeners();
  }

  void arrive(Order o) {
    _move(o, Stage.arrived);
    _add(o.id, ChatFrom.system, 'You arrived at the address.');
    notifyListeners();
  }

  void complete(Order o, String handover, String note) {
    o.handover = note.isEmpty ? handover : '$handover · $note';
    o.when = 'Delivered just now';
    _move(o, Stage.done);
    say('Delivery completed');
  }

  void unreachable(Order o) {
    o.problem = 'Customer not reachable';
    o.handover = 'Not delivered · returned to store';
    o.when = 'Returned to store';
    _add(storeChat, ChatFrom.me, '#${o.id}: customer not reachable. I’m bringing the order back.');
    _move(o, Stage.done);
    say('Sent to the store');
  }

  void reportProblem(Order o, String reason, String note) {
    o.problem = reason;
    _add(storeChat, ChatFrom.me, note.isEmpty ? '#${o.id}: $reason.' : '#${o.id}: $reason. $note');
    say('Sent to the store');
  }

  /// Returns false when there is nothing to send.
  bool sendFeedback(Order o, Iterable<String> tags, String note) {
    final parts = <String>[...tags, if (note.isNotEmpty) note];
    if (parts.isEmpty) {
      say('Pick a point or write a note first');
      return false;
    }
    o.feedback = parts.join(' · ');
    say('Feedback sent to the store');
    return true;
  }

  /// Prototype helper: a new order arrives.
  bool addSampleOrder() {
    if (!online) {
      say('You are offline. Go online to receive orders.');
      return false;
    }
    final id = 'BQ-$_nextOrderNumber';
    _nextOrderNumber += 1;
    orders.insert(
      0,
      Order(
        id: id,
        customer: 'Yusuf M.',
        area: 'Dubai Marina',
        address: 'Princess Tower, Apt 5106',
        when: 'Now · by 7:20 pm',
        distance: '1.1 km',
        stage: Stage.fresh,
        items: const [OrderItem('dates', 1), OrderItem('pistachios', 1), OrderItem('can', 4)],
      ),
    );
    filter = OrderGroup.fresh;
    say('New order #$id');
    return true;
  }

  // ---- chats ----

  List<ChatMessage> messages(String chatId) => chats[chatId] ?? const <ChatMessage>[];

  /// The store chat first, then every order that is active or has messages.
  List<String> get chatIds {
    return [
      storeChat,
      for (final o in orders)
        if (o.stage.group == OrderGroup.active || chats.containsKey(o.id)) o.id,
    ];
  }

  String chatTitle(String chatId) => chatId == storeChat ? 'Aisha · Store Manager' : order(chatId).customer;

  int get unreadTotal => unread.values.fold<int>(0, (sum, n) => sum + n);

  void _add(String chatId, ChatFrom from, String text) {
    chats.putIfAbsent(chatId, () => <ChatMessage>[]).add(ChatMessage(from, text));
  }

  /// Called when a chat screen opens: messages count as read from now on.
  void enterChat(String chatId) {
    _openChat = chatId;
    if (unread.remove(chatId) != null) {
      notifyListeners();
    }
  }

  /// Called when the chat screen closes. Does not redraw anything.
  void leaveChat(String chatId) {
    if (_openChat == chatId) {
      _openChat = null;
    }
  }

  /// Stand-in: the real app sends the message to the server. Here the other
  /// side answers after a moment so the chat can be tried out.
  void send(String chatId, String text) {
    final message = text.trim();
    if (message.isEmpty) {
      return;
    }
    _add(chatId, ChatFrom.me, message);
    notifyListeners();
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 1400), () {
      _replyTimers.remove(timer);
      _add(chatId, ChatFrom.them, chatId == storeChat ? 'Got it, thanks.' : 'Okay, thank you!');
      if (_openChat != chatId) {
        unread[chatId] = (unread[chatId] ?? 0) + 1;
      }
      notifyListeners();
    });
    _replyTimers.add(timer);
  }

  // ---- calls ----

  /// Stand-in: the real app starts an in-app call, so that neither side sees
  /// the other's phone number.
  void dial(String orderId) {
    _startCall(orderId, CallPhase.outgoing);
    _callTimer = Timer(const Duration(milliseconds: 1800), () {
      if (call != null) {
        answer();
      }
    });
  }

  /// Prototype helper: a customer calls.
  bool receiveSampleCall() {
    if (!calls) {
      say('Calls from customers are switched off');
      return false;
    }
    final from = liveOrder ?? orders.firstWhere((o) => o.stage.group == OrderGroup.active, orElse: () => orders.first);
    _startCall(from.id, CallPhase.incoming);
    return true;
  }

  void _startCall(String orderId, CallPhase phase) {
    _callTimer?.cancel();
    call = CallState(orderId, phase);
    notifyListeners();
  }

  void answer() {
    final current = call;
    if (current == null) {
      return;
    }
    _callTimer?.cancel();
    current.phase = CallPhase.active;
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      current.seconds += 1;
      notifyListeners();
    });
    notifyListeners();
  }

  void toggleMute() {
    final current = call;
    if (current != null) {
      current.muted = !current.muted;
      notifyListeners();
    }
  }

  void toggleSpeaker() {
    final current = call;
    if (current != null) {
      current.speaker = !current.speaker;
      notifyListeners();
    }
  }

  void hangUp() {
    final current = call;
    if (current == null) {
      return;
    }
    _callTimer?.cancel();
    call = null;
    say(current.phase == CallPhase.incoming ? 'Call declined' : 'Call ended');
  }

  // ---- confirmations ----

  /// Shows a short confirmation and redraws the screens.
  void say(String text) {
    toast = text;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _callTimer?.cancel();
    for (final timer in _replyTimers) {
      timer.cancel();
    }
    super.dispose();
  }
}

/// Makes the [TeamModel] available to every screen.
class TeamScope extends InheritedNotifier<TeamModel> {
  const TeamScope({super.key, required TeamModel team, required super.child}) : super(notifier: team);

  /// For `build` methods: the widget is redrawn whenever something changes.
  static TeamModel of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<TeamScope>();
    assert(scope != null, 'TeamScope is missing above this widget');
    return scope!.notifier!;
  }

  /// For button handlers: reads the model without subscribing to changes.
  static TeamModel read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<TeamScope>();
    assert(scope != null, 'TeamScope is missing above this widget');
    return scope!.notifier!;
  }
}
