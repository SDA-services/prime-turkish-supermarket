import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'catalog.dart';
import 'data.dart';
import 'push.dart';
import 'server.dart';
import 'shop.dart';
import 'theme.dart';
import 'widgets/order_map.dart' show callNumber;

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
/// chats and a running call.
///
/// With a server address ([Server.enabled]) everything goes through the shop's
/// server: login, orders, packing, delivery steps, chat and the live location.
/// Without one the app runs with sample data kept in memory (prototype).
class TeamModel extends ChangeNotifier {
  /// True when the app talks to a real server.
  bool get live => Server.enabled;

  String? _token;
  String staffName = 'Rashid K.';
  String role = 'both';
  Timer? _poll;
  StreamSubscription<Position>? _positions;
  DateTime _lastPositionSent = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, int> _seen = <String, int>{};
  bool _busy = false;

  String get firstName => staffName.split(' ').first;
  String get initials => staffName.split(' ').where((w) => w.isNotEmpty).map((w) => w[0]).take(2).join().toUpperCase();
  String get roleLabel => switch (role) { 'rider' => 'Rider', 'packer' => 'Packer', _ => 'Rider and packer' };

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

  /// Logs in again with a saved login, if there is one. Call at app start.
  Future<void> restore() async {
    if (!live) {
      return;
    }
    final saved = Server.prefs?.getString('staff_token');
    if (saved == null) {
      return;
    }
    _token = saved;
    orders = <Order>[];
    chats = <String, List<ChatMessage>>{};
    unread = <String, int>{};
    try {
      final me = await Server.get('/v1/staff/me', token: saved);
      _applyProfile(me['staff'] as Map<String, dynamic>);
      loggedIn = true;
      notifyListeners();
      await _afterLogin();
    } on ServerException catch (error) {
      if (error.status == 401) {
        await Server.prefs?.remove('staff_token');
      }
      _token = null;
    }
  }

  /// Returns an error text, or null when the login worked.
  Future<String?> logIn(String id, String password) async {
    if (id.trim().isEmpty || password.trim().isEmpty) {
      return 'Enter your staff ID and your password.';
    }
    if (!live) {
      staffId = id.trim();
      loggedIn = true;
      filter = OrderGroup.fresh;
      notifyListeners();
      return null;
    }
    try {
      final result = await Server.post('/v1/staff/login', {'staffId': id.trim(), 'password': password});
      _token = result['token'] as String;
      await Server.prefs?.setString('staff_token', _token!);
      _applyProfile(result['staff'] as Map<String, dynamic>);
      orders = <Order>[];
      chats = <String, List<ChatMessage>>{};
      unread = <String, int>{};
      _seen.clear();
      loggedIn = true;
      filter = OrderGroup.fresh;
      notifyListeners();
      await _afterLogin();
      return null;
    } on ServerException catch (error) {
      return error.message;
    }
  }

  void _applyProfile(Map<String, dynamic> staff) {
    staffId = staff['staffId'] as String? ?? staffId;
    staffName = staff['name'] as String? ?? staffName;
    role = staff['role'] as String? ?? role;
    online = staff['online'] as bool? ?? online;
    share = staff['shareLocation'] as bool? ?? share;
    calls = staff['acceptCalls'] as bool? ?? calls;
  }

  Future<void> _afterLogin() async {
    try {
      Catalog.loadFrom(await Server.get('/v1/catalog'));
    } on ServerException {
      // Replacements then come from the sample catalogue.
    }
    if (!online) {
      await _patchMe({'online': true});
    }
    await refresh(announce: false);
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => refresh());
    unawaited(_updateLocation());
    _startPush();
  }

  StreamSubscription<Object>? _pushReceived;
  StreamSubscription<Object>? _pushOpened;

  /// New orders and messages arrive as push messages; the list is fetched at once.
  void _startPush() {
    final token = _token;
    if (token == null) {
      return;
    }
    unawaited(Push.enable((push) async {
      await Server.post('/v1/staff/push', {'token': push, 'platform': Push.platform}, token);
    }));
    _pushReceived ??= Push.received.listen((_) => unawaited(refresh()));
    _pushOpened ??= Push.opened.listen((_) => unawaited(refresh()));
  }

  void logOut() {
    if (live && _token != null) {
      final token = _token;
      unawaited(Server.post('/v1/staff/logout', {if (Push.token != null) 'pushToken': Push.token}, token).then((_) => null, onError: (_) => null));
      unawaited(Push.disable());
      unawaited(Server.prefs?.remove('staff_token'));
    }
    _token = null;
    _poll?.cancel();
    _stopLocation();
    loggedIn = false;
    notifyListeners();
  }

  void setOnline(bool value) {
    online = value;
    if (live) {
      unawaited(_patchMe({'online': value}));
      unawaited(_updateLocation());
    }
    say(value ? 'You are online' : 'You are offline');
  }

  void setShare(bool value) {
    share = value;
    if (live) {
      unawaited(_patchMe({'shareLocation': value}));
      unawaited(_updateLocation());
    }
    say(value ? 'Live location is shared' : 'Location sharing paused');
  }

  void setCalls(bool value) {
    calls = value;
    if (live) {
      unawaited(_patchMe({'acceptCalls': value}));
    }
    notifyListeners();
  }

  Future<void> _patchMe(Map<String, dynamic> changes) async {
    try {
      final result = await Server.patch('/v1/staff/me', changes, token: _token);
      _applyProfile(result['staff'] as Map<String, dynamic>);
      notifyListeners();
    } on ServerException catch (error) {
      _failed(error);
    }
  }

  // ---- server: orders, chats, location ----

  /// Loads the orders and the chats again. Runs every few seconds while logged in.
  Future<void> refresh({bool announce = true}) async {
    if (!live || _token == null || _busy) {
      return;
    }
    _busy = true;
    try {
      final result = await Server.get('/v1/staff/orders', token: _token);
      final fresh = <Order>[for (final raw in result['orders'] as List<dynamic>) Order.fromServer(raw as Map<String, dynamic>)];
      final known = orders.map((o) => o.id).toSet();
      final arrived = fresh.where((o) => o.stage == Stage.fresh && !known.contains(o.id)).toList();
      orders = fresh;
      for (final o in fresh) {
        _known[o.id] = o;
      }
      for (final chatId in chatIds) {
        await _loadChat(chatId);
      }
      if (announce && arrived.isNotEmpty && online) {
        say(arrived.length == 1 ? 'New order #${arrived.first.id}' : '${arrived.length} new orders');
      } else {
        notifyListeners();
      }
    } on ServerException catch (error) {
      if (error.status == 401) {
        logOut();
      }
    } finally {
      _busy = false;
    }
  }

  String _chatKey(String chatId) => chatId == storeChat ? storeChat : '${order(chatId).serverId}';

  Future<void> _loadChat(String chatId) async {
    if (chatId != storeChat && order(chatId).serverId == null) {
      return;
    }
    try {
      final result = await Server.get('/v1/staff/chats/${_chatKey(chatId)}', token: _token);
      _setMessages(chatId, result['messages'] as List<dynamic>);
    } on ServerException {
      // The chat stays as it was.
    }
  }

  void _setMessages(String chatId, List<dynamic> raw) {
    final list = <ChatMessage>[
      for (final m in raw)
        ChatMessage(
          switch ((m as Map<String, dynamic>)['from']) { 'staff' => ChatFrom.me, 'system' => ChatFrom.system, _ => ChatFrom.them },
          m['text'] as String? ?? '',
        ),
    ];
    chats[chatId] = list;
    final theirs = list.where((m) => m.from == ChatFrom.them).length;
    if (_openChat == chatId) {
      _seen[chatId] = theirs;
      unread.remove(chatId);
    } else {
      final seen = _seen[chatId];
      if (seen == null) {
        // First load: older messages count as read.
        _seen[chatId] = theirs;
      } else if (theirs > seen) {
        unread[chatId] = theirs - seen;
      }
    }
  }

  /// Runs a step on the server, puts the answer into the list and redraws.
  void _step(Order o, String path, {Map<String, dynamic>? body, String? done, void Function()? after}) {
    unawaited(() async {
      try {
        final result = await Server.post('/v1/staff/orders/${o.serverId}/$path', body, _token);
        final updated = result['order'];
        if (updated is Map<String, dynamic>) {
          final next = Order.fromServer(updated);
          final index = orders.indexWhere((x) => x.id == o.id);
          if (index >= 0) {
            orders[index] = next;
          }
          _known[next.id] = next;
          if (next.stage.group != OrderGroup.fresh) {
            filter = next.stage.group;
          }
        }
        after?.call();
        if (_chatOf(o) != null) {
          await _loadChat(o.id);
        }
        if (done != null) {
          say(done);
        } else {
          notifyListeners();
        }
      } on ServerException catch (error) {
        _failed(error);
        await refresh(announce: false);
      }
    }());
  }

  String? _chatOf(Order o) => o.serverId == null ? null : o.id;

  void _failed(ServerException error) => say(error.message);

  Future<void> _updateLocation() async {
    if (!live || !loggedIn || !online || !share) {
      _stopLocation();
      return;
    }
    if (_positions != null) {
      return;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        say('Switch on location to share your position');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        say('Allow location access to share your position');
        return;
      }
      _positions = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 20),
      ).listen(_sendPosition, onError: (Object _) {});
    } on Object {
      // No location on this device.
    }
  }

  void _sendPosition(Position position) {
    final now = DateTime.now();
    if (now.difference(_lastPositionSent) < const Duration(seconds: 10)) {
      return;
    }
    _lastPositionSent = now;
    unawaited(Server.post('/v1/staff/location', {'lat': position.latitude, 'lng': position.longitude}, _token).then((_) => null, onError: (_) => null));
  }

  void _stopLocation() {
    unawaited(_positions?.cancel());
    _positions = null;
  }

  // ---- orders ----

  /// Every order seen since login, so an open screen keeps its order even
  /// after it left the list (passed on, or finished yesterday).
  final Map<String, Order> _known = <String, Order>{};

  Order order(String id) => orders.firstWhere((o) => o.id == id, orElse: () => _known[id] ?? orders.first);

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
    if (live) {
      _step(o, 'confirm', done: 'Order confirmed');
      return;
    }
    _move(o, Stage.packing);
    _add(o.id, ChatFrom.system, 'You confirmed the order. The customer was informed.');
    say('Order confirmed');
  }

  void decline(Order o, String reason) {
    if (live) {
      unawaited(() async {
        try {
          await Server.post('/v1/staff/orders/${o.serverId}/decline', {'reason': reason}, _token);
          orders.removeWhere((x) => x.id == o.id);
          filter = OrderGroup.fresh;
          say('Order passed back to the store');
          await _loadChat(storeChat);
        } on ServerException catch (error) {
          _failed(error);
        }
      }());
      return;
    }
    o.stage = Stage.declined;
    filter = OrderGroup.fresh;
    _add(storeChat, ChatFrom.me, 'I can’t take #${o.id}: $reason.');
    say('Order passed back to the store');
  }

  void togglePacked(Order o, String productId) {
    o.packedAmounts.remove(productId);
    final nowPacked = !o.packed.remove(productId);
    if (nowPacked) {
      o.packed.add(productId);
    }
    notifyListeners();
    if (live) {
      _step(o, 'items/${Uri.encodeComponent(productId)}', body: {'action': nowPacked ? 'packed' : 'unpacked'});
    }
  }

  /// A product from the same shelf that is not on the order yet.
  Product? alternativeFor(Order o, String productId) {
    final product = Catalog.product(productId);
    for (final other in Catalog.products) {
      final onOrder = o.items.any((item) => item.productId == other.id);
      if (other.categoryId == product.categoryId && other.id != product.id && !onOrder && other.inStock) {
        return other;
      }
    }
    return null;
  }

  void replace(Order o, String productId, String replacementId) {
    if (live) {
      _step(o, 'items/${Uri.encodeComponent(productId)}', body: {'action': 'replace', 'replacementId': replacementId}, done: 'Customer informed');
      return;
    }
    o.unavailable[productId] = replacementId;
    final product = Catalog.product(productId);
    final replacement = Catalog.product(replacementId);
    _add(o.id, ChatFrom.me, '${product.name} is out of stock. I packed ${replacement.name} instead. Tell me if that is not okay.');
    say('Customer informed');
  }

  /// Less was on the shelf than ordered (1.3 of 2 kg). The customer is told
  /// and pays only what is packed: the card is charged when packing is done.
  void packLess(Order o, String productId, double amount) {
    if (live) {
      _step(o, 'items/${Uri.encodeComponent(productId)}', body: {'action': 'quantity', 'quantity': amount}, done: 'Customer informed');
      return;
    }
    final item = o.items.firstWhere((i) => i.productId == productId);
    o.packed.add(productId);
    o.packedAmounts[productId] = amount;
    _add(o.id, ChatFrom.me, '${item.product.name}: only ${amountText(amount)} instead of ${item.quantity} was there. You only pay for ${amountText(amount)}.');
    say('Customer informed');
  }

  void remove(Order o, String productId) {
    if (live) {
      _step(o, 'items/${Uri.encodeComponent(productId)}', body: {'action': 'remove'}, done: 'Customer informed');
      return;
    }
    o.unavailable[productId] = Order.removed;
    final product = Catalog.product(productId);
    _add(o.id, ChatFrom.me, '${product.name} is out of stock. I took it off your order; you are not charged for it.');
    say('Customer informed');
  }

  void markPacked(Order o) {
    if (live) {
      _step(o, 'packed', done: 'Marked as packed');
      return;
    }
    _move(o, Stage.ready);
    say('Marked as packed');
  }

  void start(Order o) {
    if (live) {
      _step(o, 'start', done: share ? 'Delivery started · location shared' : 'Delivery started');
      unawaited(_updateLocation());
      return;
    }
    _move(o, Stage.onWay);
    _add(o.id, ChatFrom.system, share ? 'You started the delivery. Live location is shared.' : 'You started the delivery.');
    notifyListeners();
  }

  void arrive(Order o) {
    if (live) {
      _step(o, 'arrive', done: 'Customer informed');
      return;
    }
    _move(o, Stage.arrived);
    _add(o.id, ChatFrom.system, 'You arrived at the address.');
    notifyListeners();
  }

  void complete(Order o, String handover, String note) {
    if (live) {
      _step(o, 'complete', body: {'handover': handover, if (note.isNotEmpty) 'note': note}, done: 'Delivery completed');
      return;
    }
    o.handover = note.isEmpty ? handover : '$handover · $note';
    o.when = 'Delivered just now';
    _move(o, Stage.done);
    say('Delivery completed');
  }

  void unreachable(Order o) {
    if (live) {
      _step(o, 'unreachable', done: 'Sent to the store');
      return;
    }
    o.problem = 'Customer not reachable';
    o.handover = 'Not delivered · returned to store';
    o.when = 'Returned to store';
    _add(storeChat, ChatFrom.me, '#${o.id}: customer not reachable. I’m bringing the order back.');
    _move(o, Stage.done);
    say('Sent to the store');
  }

  void reportProblem(Order o, String reason, String note) {
    if (live) {
      _step(o, 'problem', body: {'reason': reason, if (note.isNotEmpty) 'note': note}, done: 'Sent to the store');
      return;
    }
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
    if (live) {
      _step(o, 'feedback', body: {'tags': tags.toList(), if (note.isNotEmpty) 'note': note}, done: 'Feedback sent to the store');
      return true;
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

  String chatTitle(String chatId) => chatId == storeChat ? (live ? Shop.name : 'Aisha · Store Manager') : order(chatId).customer;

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
    if (live) {
      _seen[chatId] = messages(chatId).where((m) => m.from == ChatFrom.them).length;
      unawaited(_loadChat(chatId).then((_) => notifyListeners()));
    }
  }

  /// Called when the chat screen closes. Does not redraw anything.
  void leaveChat(String chatId) {
    if (_openChat == chatId) {
      _openChat = null;
    }
  }

  /// Sends a chat message. Without a server the other side answers after a
  /// moment so the chat can be tried out.
  void send(String chatId, String text) {
    final message = text.trim();
    if (message.isEmpty) {
      return;
    }
    _add(chatId, ChatFrom.me, message);
    notifyListeners();
    if (live) {
      unawaited(() async {
        try {
          final result = await Server.post('/v1/staff/chats/${_chatKey(chatId)}', {'text': message}, _token);
          _setMessages(chatId, result['messages'] as List<dynamic>);
          notifyListeners();
        } on ServerException catch (error) {
          _failed(error);
        }
      }());
      return;
    }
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

  /// With a server: a normal phone call to the customer or the store.
  /// Without one: the in-app call of the prototype.
  void dial(String orderId) {
    if (live) {
      final number = orderId == storeChat ? Shop.storePhone : order(orderId).phone;
      if (number.isEmpty) {
        say('No phone number for this chat');
        return;
      }
      unawaited(callNumber(number).then((opened) {
        if (!opened) {
          say('Calls are not possible on this device');
        }
      }));
      return;
    }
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
    _poll?.cancel();
    _stopLocation();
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
