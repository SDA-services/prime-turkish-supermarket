import 'package:material_ui/material_ui.dart';

import '../data.dart';
import '../shop.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets/controls.dart';

/// Chat with a customer (one per order) or with the store.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _draft = TextEditingController();
  TeamModel? _team;

  @override
  void initState() {
    super.initState();
    // Marking the chat as read redraws other screens, so it waits for the
    // first frame of this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final team = TeamScope.read(context);
        _team = team;
        team.enterChat(widget.chatId);
      }
    });
  }

  @override
  void dispose() {
    _team?.leaveChat(widget.chatId);
    _draft.dispose();
    super.dispose();
  }

  void _send(TeamModel team) {
    team.send(widget.chatId, _draft.text);
    _draft.clear();
  }

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final store = widget.chatId == TeamModel.storeChat;
    final messages = team.messages(widget.chatId);
    final subtitle = store
        ? Shop.name
        : 'Order #${widget.chatId} · ${team.order(widget.chatId).stage.label}';
    return Scaffold(
      backgroundColor: AppColors.background,
      body: DarkStatusIcons(
        child: Column(
          children: [
            Container(
              decoration: const BoxDecoration(
                color: AppColors.white,
                border: Border(bottom: BorderSide(color: AppColors.separator)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    children: [
                      CircleButton(
                        icon: 'chev_left',
                        label: 'Back',
                        onTap: () => Navigator.of(context).pop(),
                        background: AppColors.background,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                team.chatTitle(widget.chatId),
                                style: body(17, weight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(subtitle, style: body(13, color: AppColors.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      if (!store) ...[
                        const SizedBox(width: 12),
                        CircleButton(
                          icon: 'phone',
                          label: 'Call ${team.chatTitle(widget.chatId)}',
                          onTap: () => team.dial(widget.chatId),
                          background: AppColors.brandSoft,
                          color: AppColors.brand,
                          iconSize: 20,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: messages.isEmpty
                  ? Center(child: Text('No messages yet. Say hello.', style: body(13, color: AppColors.secondary)))
                  : ListView.builder(
                      // Newest message at the bottom, and the list stays there.
                      reverse: true,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      itemCount: messages.length,
                      itemBuilder: (context, index) => _Bubble(message: messages[messages.length - 1 - index]),
                    ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: AppColors.white,
                border: Border(top: BorderSide(color: AppColors.separator)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!store)
                      SizedBox(
                        height: 50,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                          itemCount: TeamModel.quickReplies.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final reply = TeamModel.quickReplies[index];
                            return TagChip(label: reply, onTap: () => team.send(widget.chatId, reply));
                          },
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _draft,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(team),
                              style: body(16),
                              decoration: fieldDecoration('Write a message', radius: 25),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CircleButton(
                            icon: 'send',
                            label: 'Send',
                            onTap: () => _send(team),
                            background: AppColors.brand,
                            color: AppColors.white,
                            iconSize: 20,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.from == ChatFrom.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        child: Text(message.text, style: body(13, color: AppColors.secondary), textAlign: TextAlign.center),
      );
    }
    final mine = message.from == ChatFrom.me;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Semantics(
        label: mine ? 'You' : 'Them',
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.74),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(color: mine ? AppColors.brand : AppColors.white, borderRadius: BorderRadius.circular(18)),
          child: Text(message.text, style: body(16, color: mine ? AppColors.white : AppColors.ink)),
        ),
      ),
    );
  }
}
