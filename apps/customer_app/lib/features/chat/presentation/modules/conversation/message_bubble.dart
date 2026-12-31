import 'package:order_chat/order_chat.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';

class MessageBubble extends StatelessWidget {
  final Map<String, dynamic> msg;

  final OrderChat? chat;

  const MessageBubble({
    this.chat,
    super.key,
    required this.msg,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = msg['sender'] == 'user';
    final text = (msg['text'] ?? '').toString();
    final isCall = msg['is_call'] == true ||
        text.trim().startsWith('📞') ||
        text.trim().startsWith('Panggilan suara') ||
        text.trim().startsWith('Panggilan berakhir') ||
        text.trim().startsWith('Panggilan tidak terjawab') ||
        text.trim().startsWith('Panggilan ditolak');

    if (isCall) {
      final cleanText = text.replaceFirst('📞', '').trim();
      final isMissed = cleanText.toLowerCase().contains('tidak terjawab') ||
          cleanText.toLowerCase().contains('ditolak');
      return Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12.0),
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
          decoration: BoxDecoration(
            color: isUser ? const Color(0xFF6B48FC) : const Color(0xFFF3F0FF),
            borderRadius: BorderRadius.circular(16),
            border: isUser
                ? null
                : Border.all(
                    color: const Color(0xFFE2DCFE),
                    width: 1,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isMissed
                    ? Icons.phone_missed_rounded
                    : Icons.call_rounded,
                size: 16,
                color: isMissed
                    ? const Color(0xFFEF4444)
                    : (isUser ? Colors.white : const Color(0xFF16A34A)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  cleanText.isNotEmpty ? cleanText : 'Panggilan suara',
                  style: GoogleFonts.roboto(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w600,
                    color: isUser ? Colors.white : const Color(0xFF17152B),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                (msg['time'] ?? '').toString(),
                style: GoogleFonts.roboto(
                  fontSize: 9.5,
                  color: isUser
                      ? Colors.white.withValues(alpha: 0.75)
                      : const Color(0xFF6B48FC).withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isAttachment =
        chat != null && msg['id'] != null && AttachmentBubble.matches(text);
    final isPhotoBubble = isAttachment && AttachmentBubble.isPhoto(text);
    final metaFooter = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          (msg['time'] ?? '').toString(),
          style: GoogleFonts.roboto(
            fontSize: 9.5,
            color: (isUser || isPhotoBubble)
                ? Colors.white.withValues(alpha: isPhotoBubble ? 0.95 : 0.75)
                : const Color(0xFF6B48FC).withValues(alpha: 0.75),
          ),
        ),
        if (isUser) ...[
          const SizedBox(width: 4),
          Icon(
            (msg['is_read'] == true)
                ? Icons.done_all_rounded
                : Icons.done_rounded,
            size: 13.5,
            color: (msg['is_read'] == true)
                ? const Color(0xFF7DD3FC)
                : Colors.white.withValues(alpha: isPhotoBubble ? 0.9 : 0.72),
          ),
        ],
      ],
    );

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12.0),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        padding: isPhotoBubble
            ? const EdgeInsets.all(4.0)
            : const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
        decoration: BoxDecoration(
          color: isUser ? const Color(0xFF6B48FC) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isUser ? 16 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 16),
          ),
          border: isUser
              ? null
              : Border.all(
                  color: AppColors.divider.withValues(alpha: 0.8),
                  width: 1,
                ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: isPhotoBubble
            ? AttachmentBubble(
                key: ValueKey(msg['id']),
                chat: chat!,
                messageId: msg['id'].toString(),
                text: text,
                color: isUser ? Colors.white : const Color(0xFF17152B),
                footer: metaFooter,
              )
            : Column(
                crossAxisAlignment:
                    isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (isAttachment)
                    AttachmentBubble(
                      key: ValueKey(msg['id']),
                      chat: chat!,
                      messageId: msg['id'].toString(),
                      text: text,
                      color: isUser ? Colors.white : const Color(0xFF17152B),
                    )
                  else
                    Text(
                      text,
                      style: GoogleFonts.roboto(
                        fontSize: 13,
                        color: isUser ? Colors.white : const Color(0xFF17152B),
                        height: 1.35,
                      ),
                    ),
                  const SizedBox(height: 4),
                  metaFooter,
                ],
              ),
      ),
    );
  }
}
