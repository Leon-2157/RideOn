import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import '../screens/chat/call_screen.dart';

/// Displays a Gojek/Grab-style incoming voice call dialog for drivers.
Future<void> showDriverIncomingCallDialog(
  BuildContext context, {
  required String orderId,
  required String callerName,
}) async {
  if (!context.mounted || orderId.isEmpty) return;

  final words = callerName.trim().split(RegExp(r'\s+'));
  final initials = words.length >= 2
      ? '${words[0][0]}${words[1][0]}'.toUpperCase()
      : (callerName.trim().isNotEmpty
          ? callerName
              .trim()
              .substring(0, callerName.trim().length.clamp(1, 2))
              .toUpperCase()
          : 'PL');

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: const Color(0xFF17152B),
      title: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFF6B48FC),
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Panggilan Masuk',
                  style: TextStyle(
                    color: Color(0xFFC6BCFF),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  callerName.trim().isNotEmpty
                      ? callerName.trim()
                      : 'Pelanggan RideOn',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: const Text(
        'Pelanggan sedang menghubungi Anda terkait pesanan aktif.',
        style: TextStyle(color: Colors.white70, fontSize: 13),
      ),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actions: [
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFE53935),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            if (Firebase.apps.isNotEmpty) {
              FirebaseDatabase.instance
                  .ref('calls/$orderId/status')
                  .set('REJECTED')
                  .catchError((_) {});
            }
            Navigator.of(dialogCtx).pop();
          },
          icon: const Icon(Icons.call_end_rounded, size: 18),
          label: const Text('Tolak'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00C853),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            Navigator.of(dialogCtx).pop();
            if (!context.mounted) return;
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CallScreen(
                  customerName: callerName.trim().isNotEmpty
                      ? callerName.trim()
                      : 'Pelanggan RideOn',
                  avatarInitials: initials,
                  orderId: orderId,
                  isIncoming: true,
                ),
              ),
            );
          },
          icon: const Icon(Icons.call_rounded, size: 18),
          label: const Text('Terima'),
        ),
      ],
    ),
  );
}
