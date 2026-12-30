import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import '../screens/chat/call_screen.dart';
import '../services/webrtc_call_service.dart';

/// Displays a Gojek/Grab-style incoming voice call dialog for drivers.
Future<void> showDriverIncomingCallDialog(
  BuildContext context, {
  required String orderId,
  required String callerName,
  String callerRole = 'CUSTOMER',
}) async {
  if (!context.mounted || orderId.isEmpty) return;

  final normalizedRole = callerRole.trim().toUpperCase();
  final isStore = normalizedRole == 'STORE' || normalizedRole == 'MERCHANT';
  final fallbackName = isStore ? 'Mitra Toko RideOn' : 'Pelanggan RideOn';
  final resolvedName =
      callerName.trim().isNotEmpty ? callerName.trim() : fallbackName;

  final words = resolvedName.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final initials = words.length >= 2
      ? '${words[0][0]}${words[1][0]}'.toUpperCase()
      : (resolvedName.isNotEmpty
          ? resolvedName
              .substring(0, resolvedName.length.clamp(1, 2))
              .toUpperCase()
          : (isStore ? 'TK' : 'PL'));

  final subtitle = isStore
      ? 'Mitra Toko sedang menghubungi Anda terkait pesanan aktif.'
      : 'Pelanggan sedang menghubungi Anda terkait pesanan aktif.';

  StreamSubscription<DatabaseEvent>? statusSub;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) {
      if (Firebase.apps.isNotEmpty && statusSub == null) {
        try {
          statusSub = FirebaseDatabase.instance
              .ref('calls/$orderId/status')
              .onValue
              .listen((event) {
            final st = (event.snapshot.value ?? '').toString().toUpperCase();
            if ((st == 'ENDED' || st == 'REJECTED') && dialogCtx.mounted) {
              Navigator.of(dialogCtx).pop();
            }
          });
        } catch (_) {}
      }

      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        backgroundColor: const Color(0xFF17152B),
        title: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor:
                  isStore ? const Color(0xFF7C3AED) : const Color(0xFF6B48FC),
              child: isStore
                  ? const Icon(Icons.storefront_rounded,
                      color: Colors.white, size: 22)
                  : Text(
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
                  Text(
                    isStore ? 'Panggilan dari Toko' : 'Panggilan Masuk',
                    style: const TextStyle(
                      color: Color(0xFFC6BCFF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    resolvedName,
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
        content: Text(
          subtitle,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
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
              unawaited(WebRtcCallService().rejectCall(orderId: orderId));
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
                    customerName: resolvedName,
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
      );
    },
  ).whenComplete(() {
    unawaited(statusSub?.cancel());
  });
}
