import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backend.dart';
import '../../domain/models.dart';
import '../../state/providers.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Real-time chat for one booking. Only its customer and pro can read or write
/// (enforced by the security rules); new messages push to the other side.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(backendProvider).sendMessage(widget.bookingId, text);
      _input.clear();
    } on BackendException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final booking = ref.watch(bookingProvider(widget.bookingId)).value;
    final user = ref.watch(userProvider).value;
    final messages = ref.watch(messagesProvider(widget.bookingId)).value ?? const [];
    final now = ref.watch(clockProvider)().toUtc();
    if (booking == null || user == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final role = booking.customerId == user.id ? Role.customer : Role.pro;

    // Opening the chat (or receiving a message while it is open) marks it read.
    if (booking.unreadFor(role) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(backendProvider).markRead(booking, role));
    }
    final open = const {BookingStatus.requested, BookingStatus.accepted, BookingStatus.completed}.contains(booking.status);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(booking.otherPartyName(role), style: context.text.titleMedium),
            Text('${booking.serviceName}, ${dayOf(booking.start, booking.timeZone)}', style: context.text.bodySmall),
          ],
        ),
      ),
      body: Constrained(
        child: Column(
          children: [
            Expanded(
              child: messages.isEmpty
                  ? EmptyState(
                      icon: Icons.forum_outlined,
                      title: 'Say hello',
                      body: 'Share access details, parking or anything the ${role == Role.customer ? 'pro' : 'customer'} should know.',
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      itemCount: messages.length,
                      itemBuilder: (_, i) {
                        final m = messages[messages.length - 1 - i];
                        return _Bubble(message: m, mine: m.senderId == user.id, now: now);
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: context.scheme.surface,
                  border: Border(top: BorderSide(color: context.colors.border)),
                ),
                child: open
                    ? Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _input,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 2000,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(hintText: 'Message', counterText: ''),
                              onSubmitted: (_) => _send(),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton.filled(
                            onPressed: _sending ? null : _send,
                            tooltip: 'Send',
                            icon: const Icon(Icons.arrow_upward_rounded),
                          ),
                        ],
                      )
                    : Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'This booking is closed, so the chat is read-only.',
                          style: context.text.bodySmall,
                          textAlign: TextAlign.center,
                        ),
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
  const _Bubble({required this.message, required this.mine, required this.now});

  final ChatMessage message;
  final bool mine;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final bg = mine ? context.scheme.primary : context.scheme.surface;
    final fg = mine ? context.scheme.onPrimary : context.scheme.onSurface;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: bg,
          border: mine ? null : Border.all(color: context.colors.border),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(message.text, style: context.text.bodyMedium?.copyWith(color: fg)),
            const SizedBox(height: 2),
            Text(
              relative(message.sentAt, now),
              style: context.text.labelSmall?.copyWith(color: fg.withValues(alpha: 0.7), fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
