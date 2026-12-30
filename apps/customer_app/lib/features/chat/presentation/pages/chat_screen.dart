import 'package:order_chat/order_chat.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import '../modules/call/voice_call_overlay.dart';
import '../modules/conversation/chat_input_bar.dart';
import '../modules/conversation/conversation_header.dart';
import '../modules/conversation/message_bubble.dart';
import '../modules/conversation/quick_replies_bar.dart';
import '../modules/inbox/inbox_view.dart';

/// Halaman Chat strictly based on Figma nodes [44:4665], [44:9043], and [44:9139]:
/// - chat.png: Chat Inbox / Conversation list with driver card
/// - chat-1.png: Direct message conversation room with driver
/// - TELEPON.png & TELEPON angkat.png: Full-screen calling overlay
class ChatScreen extends StatefulWidget {
  final bool showBackButton;
  final bool initialShowDetail;
  final bool isCustomerService;
  final String? orderId;
  final String? driverId;
  final String? driverName;
  final String? driverAvatarUrl;
  final String? driverVehicleInfo;
  final String? orderStatus;
  final VoidCallback? onBack;
  final int refreshTick;

  const ChatScreen({
    super.key,
    this.showBackButton = false,
    this.initialShowDetail = true,
    this.isCustomerService = false,
    this.orderId,
    this.driverId,
    this.driverName,
    this.driverAvatarUrl,
    this.driverVehicleInfo,
    this.orderStatus,
    this.onBack,
    this.refreshTick = 0,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late bool _showDetail;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late List<Map<String, dynamic>> _messages;
  late List<String> _quickReplies;
  StreamSubscription<DatabaseEvent>? _rtdbChatSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverPresenceSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverLocationSub;
  StreamSubscription<DatabaseEvent>? _rtdbCallSub;
  bool _showingIncomingCall = false;
  bool _isWaitingAiReply = false;
  bool _isEscalatingTicket = false;

  // Live inbox & driver presence state
  List<CustomerOrder> _inboxDriverOrders = [];
  bool _isLoadingInbox = false;
  String? _resolvedDriverId;
  String? _resolvedDriverName;
  String? _resolvedDriverAvatarUrl;
  String? _resolvedDriverVehicleInfo;
  String? _resolvedOrderStatus;
  bool _presenceOnline = false;
  bool _locationOnline = false;

  bool get _isDriverOnline => _presenceOnline || _locationOnline;

  bool get _isOrderClosed {
    final st = (_resolvedOrderStatus ?? '').toUpperCase();
    return st == 'COMPLETED' || st == 'CANCELLED';
  }

  bool get _canCallDriver {
    if (CustomerApiService.enableLocalFallback) return true;
    return !widget.isCustomerService &&
        (widget.orderId ?? '').isNotEmpty &&
        !_isOrderClosed;
  }

  @override
  void initState() {
    super.initState();
    _showDetail = widget.initialShowDetail || widget.showBackButton;
    _resolvedDriverId = widget.driverId;
    _resolvedDriverName = widget.driverName;
    _resolvedDriverAvatarUrl = widget.driverAvatarUrl;
    _resolvedDriverVehicleInfo = widget.driverVehicleInfo;
    _resolvedOrderStatus = widget.orderStatus;

    if (widget.isCustomerService) {
      _messages = [
        {
          'sender': 'driver',
          'text':
              'Halo kak! Selamat datang di Layanan Pelanggan RideOn. Ada yang bisa kami bantu terkait pesanan atau akun kakak hari ini?',
          'time': 'Sekarang',
        },
      ];
      _quickReplies = [
        'Kendala Pesanan',
        'Bantuan Akun',
        'Metode Pembayaran',
        'Hubungi Tim Teknis',
      ];
    } else if (!CustomerApiService.enableLocalFallback) {
      _messages = [];
      _quickReplies = [
        'Sudah di titik jemput',
        'Mohon ditunggu sebentar',
        'Terima kasih kak',
      ];
      if (!_showDetail) {
        _loadLiveInboxOrders();
      } else if (widget.orderId != null && widget.orderId!.isNotEmpty) {
        _initLiveOrderChat(widget.orderId!);
      }
      if ((_resolvedDriverId ?? '').isNotEmpty) {
        _subscribeDriverPresence(_resolvedDriverId!);
      }
    } else {
      _presenceOnline = true;
      _messages = [
        {
          'sender': 'driver',
          'text':
              'Halo bu, saya sudah sampai di Pasar Sukaramai ya. Mulai carikan daging sapi.',
          'time': '10.11',
        },
        {
          'sender': 'driver',
          'text': 'Sekalian, cabai merahnya juga mau yang keriting atau biasa?',
          'time': '10.11',
        },
        {
          'sender': 'user',
          'text': 'Boleh mas, sekalian aja',
          'time': '10.11',
        },
        {
          'sender': 'driver',
          'text': 'Baik bukk',
          'time': '10.11',
        },
        {
          'sender': 'user',
          'text': 'Terima kasih banyak',
          'time': '10.11',
        },
        {
          'sender': 'driver',
          'text': 'Segera meluncur ya mas',
          'time': '10.11',
        },
        {
          'sender': 'driver',
          'text': 'Ditunggu ya buk',
          'time': '10.11',
        },
      ];
      _quickReplies = [
        'Boleh mas, sekalian aja',
        'Makasih ya mas',
        'Segera meluncur ya mas',
      ];
    }
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick &&
        !CustomerApiService.enableLocalFallback &&
        !_showDetail) {
      _loadLiveInboxOrders();
    }
  }

  final Set<String> _seenMessageIds = {};

  bool _isCallLogText(String text) {
    final t = text.trim();
    return t.startsWith('📞') ||
        t.startsWith('Panggilan suara') ||
        t.startsWith('Panggilan berakhir') ||
        t.startsWith('Panggilan tidak terjawab') ||
        t.startsWith('Panggilan ditolak');
  }

  Future<void> _loadLiveInboxOrders() async {
    final api = CustomerApiService();
    if (CustomerApiService.enableLocalFallback) return;
    if (!api.hasSession) {
      await api.getToken();
    }
    if (!api.hasSession) return;
    if (mounted) setState(() => _isLoadingInbox = true);
    try {
      final orders = await api.getMyOrders();
      if (!mounted) return;
      final withDriver =
          orders.where((o) => o.driverId.trim().isNotEmpty).toList();
      // Group by driver_id (WhatsApp/Gojek style: 1 card per driver, active/latest order wins)
      final Map<String, CustomerOrder> groupedByDriver = {};
      for (final o in withDriver) {
        final key = o.driverId.trim();
        final existing = groupedByDriver[key];
        if (existing == null) {
          groupedByDriver[key] = o;
          continue;
        }
        final oActive = o.status.toUpperCase() != 'COMPLETED' &&
            o.status.toUpperCase() != 'CANCELLED';
        final eActive = existing.status.toUpperCase() != 'COMPLETED' &&
            existing.status.toUpperCase() != 'CANCELLED';
        if (oActive && !eActive) {
          groupedByDriver[key] = o;
        } else if (oActive == eActive &&
            o.createdAt.compareTo(existing.createdAt) > 0) {
          groupedByDriver[key] = o;
        }
      }
      final deduped = groupedByDriver.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      setState(() {
        _inboxDriverOrders = deduped;
        _isLoadingInbox = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingInbox = false);
    }
  }

  void _subscribeDriverPresence(String driverId) {
    if (driverId.isEmpty || Firebase.apps.isEmpty) return;
    _rtdbDriverPresenceSub?.cancel();
    _rtdbDriverLocationSub?.cancel();
    _rtdbCallSub?.cancel();
    try {
      _rtdbDriverPresenceSub = FirebaseDatabase.instance
          .ref('driver_presence/$driverId')
          .onValue
          .listen((event) {
        if (!mounted) return;
        final val = event.snapshot.value;
        bool online = false;
        if (val is bool) {
          online = val;
        } else if (val is Map) {
          final m = Map<String, dynamic>.from(val);
          online = m['online'] == true ||
              m['is_online'] == true ||
              (m['status']?.toString().toUpperCase() == 'ONLINE');
        }
        setState(() => _presenceOnline = online);
      });

      _rtdbDriverLocationSub = FirebaseDatabase.instance
          .ref('driver_locations/$driverId')
          .onValue
          .listen((event) {
        if (!mounted) return;
        final val = event.snapshot.value;
        bool online = false;
        if (val is Map) {
          final m = Map<String, dynamic>.from(val);
          final updatedAt = m['updated_at'] ?? m['timestamp'];
          bool recent = true;
          if (updatedAt is int) {
            final ageMs =
                DateTime.now().millisecondsSinceEpoch - updatedAt;
            recent = ageMs.abs() < const Duration(minutes: 5).inMilliseconds;
          }
          final onlineFlag = m['is_online'] ?? m['online'];
          online =
              onlineFlag is bool ? onlineFlag : (m.containsKey('lat') && recent);
        }
        if (online != _locationOnline) {
          setState(() => _locationOnline = online);
        }
      });
    } catch (_) {}
  }

  String _formatTimestamp(String? createdAt, int? millis) {
    DateTime? dt = createdAt != null && createdAt.isNotEmpty
        ? DateTime.tryParse(createdAt)
        : null;
    if (dt == null && millis != null) {
      dt = DateTime.fromMillisecondsSinceEpoch(millis);
    }
    if (dt == null) return 'Sekarang';
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _initLiveOrderChat(String orderId) async {
    final api = CustomerApiService();
    if (api.hasSession) {
      try {
        if ((_resolvedDriverId ?? '').isEmpty ||
            (_resolvedDriverName ?? '').isEmpty) {
          final order = await api.getOrder(orderId);
          if (mounted) {
            setState(() {
              _resolvedDriverId = order.driverId;
              _resolvedDriverName = order.driverName;
              _resolvedDriverAvatarUrl = order.driverAvatarUrl;
              final parts = <String>[
                if (order.driverVehicleBrand.isNotEmpty)
                  order.driverVehicleBrand,
                if (order.driverPlate.isNotEmpty) order.driverPlate,
              ];
              _resolvedDriverVehicleInfo = parts.join(' • ');
              _resolvedOrderStatus = order.status;
            });
            if (order.driverId.isNotEmpty) {
              _subscribeDriverPresence(order.driverId);
            }
          }
        }
      } catch (_) {}

      try {
        final rows = await api.getOrderMessages(orderId);
        if (mounted) {
          setState(() {
            _messages = [];
            _seenMessageIds.clear();
            for (final m in rows) {
              if (m.id.isNotEmpty) _seenMessageIds.add(m.id);
              _messages.add(<String, dynamic>{
                'id': m.id,
                'sender': m.isFromCustomer ? 'user' : 'driver',
                'text': m.message,
                'time': _formatTimestamp(m.createdAt, null),
                'is_call': _isCallLogText(m.message),
                'is_read': m.isRead,
                'epoch_ms': DateTime.tryParse(m.createdAt)?.millisecondsSinceEpoch ?? 0,
              });
            }
          });
        }
      } catch (_) {}
    }

    if (Firebase.apps.isEmpty) return;
    _rtdbCallSub?.cancel();
    _rtdbCallSub = WebRtcCallService.listenIncomingCalls(
      orderId: orderId,
      localRole: 'CUSTOMER',
      onIncomingCall: (_) async {
        if (!mounted || _showingIncomingCall) return;
        _showingIncomingCall = true;
        try {
          await VoiceCallOverlay.showIncomingCallDialog(
            context,
            orderId: orderId,
            callerLabel: (_resolvedDriverName ?? '').isNotEmpty
                ? _resolvedDriverName!
                : 'Mitra Driver',
          );
        } finally {
          _showingIncomingCall = false;
        }
      },
    );
    try {
      _rtdbChatSub = FirebaseDatabase.instance
          .ref('order_chats/$orderId')
          .orderByChild('timestamp')
          .onValue
          .listen((event) {
        final raw = event.snapshot.value;
        if (raw is! Map || !mounted) return;
        final list = <Map<String, dynamic>>[];
        raw.forEach((_, v) {
          if (v is Map) list.add(Map<String, dynamic>.from(v));
        });
        list.sort((a, b) =>
            resolveOrderMsgEpochMs(a).compareTo(resolveOrderMsgEpochMs(b)));
        if (list.isNotEmpty) {
          bool changed = false;
          for (final m in list) {
            final msgId = (m['id'] ?? '').toString();
            final text = (m['message'] ?? m['text'] ?? '').toString();
            if (text.isEmpty) continue;
            final isRead = m['is_read'] == true || m['is_read'] == 1;
            if (msgId.isNotEmpty && _seenMessageIds.contains(msgId)) {
              if (isRead) {
                final idx = _messages.indexWhere((x) => x['id'] == msgId);
                if (idx != -1 && _messages[idx]['is_read'] != true) {
                  _messages[idx] = {..._messages[idx], 'is_read': true};
                  changed = true;
                }
              }
              continue;
            }

            final sender =
                (m['sender_role'] ?? '').toString().toUpperCase() == 'CUSTOMER'
                    ? 'user'
                    : 'driver';
            final timeStr = _formatTimestamp(
              m['created_at']?.toString(),
              m['timestamp'] is num ? (m['timestamp'] as num).toInt() : null,
            );
            final epochMs = resolveOrderMsgEpochMs(m);

            if (msgId.isNotEmpty) _seenMessageIds.add(msgId);

            // Match optimistic local message sent by current user
            if (sender == 'user') {
              final localIdx = _messages.lastIndexWhere(
                (existing) =>
                    (existing['id'] == null ||
                        existing['id'].toString().isEmpty) &&
                    existing['sender'] == 'user' &&
                    existing['text'] == text,
              );
              if (localIdx != -1) {
                _messages[localIdx] = {
                  'id': msgId,
                  'sender': 'user',
                  'text': text,
                  'time': timeStr,
                  'is_call': _isCallLogText(text),
                  'is_read': isRead,
                  'epoch_ms': epochMs,
                };
                changed = true;
                continue;
              }
            }

            _messages.add({
              'id': msgId,
              'sender': sender,
              'text': text,
              'time': timeStr,
              'is_call': _isCallLogText(text),
              'is_read': isRead,
              'epoch_ms': epochMs,
            });
            changed = true;
          }
          if (changed && mounted) {
            setState(() {});
          }
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _rtdbChatSub?.cancel();
    _rtdbDriverPresenceSub?.cancel();
    _rtdbDriverLocationSub?.cancel();
    _rtdbCallSub?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  int resolveOrderMsgEpochMs(Map<String, dynamic> m) {
    final ts = m['timestamp'];
    if (ts is num && ts > 0) return ts.toInt();
    final parsed = DateTime.tryParse((m['created_at'] ?? '').toString());
    return parsed?.millisecondsSinceEpoch ?? 0;
  }

  OrderChat? get _media {
    final id = widget.orderId;
    if (widget.isCustomerService || id == null || id.isEmpty) return null;
    final api = CustomerApiService();
    return OrderChat(id, api.resolveUrl, api.getToken, client: api.clientOverride);
  }

  void _attachmentSent(Map<String, dynamic> raw) {
    final id = raw['id'].toString();
    if (_seenMessageIds.add(id)) {
      setState(() => _messages.add({
        'id': id,
        'sender': 'user',
        'text': raw['message'],
        'time': _formatTimestamp(raw['created_at']?.toString(), null),
        'epoch_ms': resolveOrderMsgEpochMs(raw),
      }));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = customText ?? _messageController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _messages.add({
        'sender': 'user',
        'text': text,
        'time': 'Sekarang',
      });
      _messageController.clear();
    });

    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });

    if (!widget.isCustomerService &&
        widget.orderId != null &&
        widget.orderId!.isNotEmpty &&
        CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback) {
      CustomerApiService()
          .sendOrderMessage(orderId: widget.orderId!, message: text)
          .catchError((_) => OrderChatMessage(senderRole: 'CUSTOMER', message: text));
      return;
    }

    if (widget.isCustomerService &&
        CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback) {
      setState(() => _isWaitingAiReply = true);
      final api = CustomerApiService();
      try {
        final reply = await api.aiChat(
          sessionId: 'cs_${api.cachedUserId ?? 'guest'}',
          message: text,
        );
        if (!mounted) return;
        setState(() {
          _isWaitingAiReply = false;
          _messages.add({
            'sender': 'driver',
            'text': reply.isNotEmpty
                ? reply
                : 'Baik kak, permintaan sudah kami catat. Ada detail order lagi?',
            'time': 'Sekarang',
          });
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isWaitingAiReply = false;
          _messages.add({
            'sender': 'driver',
            'text':
                'Asisten AI sedang sibuk. Kakak bisa tekan "Eskalasi ke Admin CS" untuk membuat tiket bantuan.',
            'time': 'Sekarang',
          });
        });
      }
      if (mounted && _scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    }
  }

  Future<void> _escalateSupportTicket() async {
    if (_isEscalatingTicket) return;
    setState(() => _isEscalatingTicket = true);
    final lastUserMsg = _messages.lastWhere(
      (m) => m['sender'] == 'user',
      orElse: () => {'text': 'Butuh bantuan Customer Service melalui chat app'},
    )['text'].toString();
    try {
      await CustomerApiService().createSupportTicket(
        orderId: widget.orderId,
        subject: 'Bantuan CS In-App',
        bodyText: lastUserMsg,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tiket eskalasi ke Admin CS berhasil dibuat!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat tiket CS: $e')),
      );
    } finally {
      if (mounted) setState(() => _isEscalatingTicket = false);
    }
  }

  Future<void> _showCallModal() async {
    if (!_canCallDriver) return;
    final startedAt = DateTime.now();
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceCall',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (dialogContext, anim1, anim2) {
        return VoiceCallOverlay(
          orderId: widget.orderId,
          peerName: (_resolvedDriverName ?? '').isNotEmpty
              ? '${_resolvedDriverName!} (Driver)'
              : null,
          peerAvatarUrl: _resolvedDriverAvatarUrl,
        );
      },
    );
    if (!mounted) return;
    final elapsed = DateTime.now().difference(startedAt).inSeconds;
    final label = elapsed >= 5
        ? '📞 Panggilan suara (${(elapsed ~/ 60).toString().padLeft(2, '0')}:${(elapsed % 60).toString().padLeft(2, '0')})'
        : '📞 Panggilan berakhir';
    setState(() {
      _messages.add({
        'sender': 'user',
        'text': label,
        'time': _formatTimestamp(DateTime.now().toIso8601String(), null),
        'is_call': true,
      });
    });
    if ((widget.orderId ?? '').isNotEmpty &&
        CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback) {
      unawaited(
        CustomerApiService()
            .sendOrderMessage(orderId: widget.orderId!, message: label)
            .then((saved) {
              if (saved.id.isNotEmpty) _seenMessageIds.add(saved.id);
            })
            .catchError((_) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_showDetail) {
      return ChatInboxView(
        onBack: widget.onBack,
        driverOrders: _inboxDriverOrders,
        isLoading: _isLoadingInbox,
        onOpenOrderConversation: (order) {
          final vehicleParts = <String>[
            if (order.driverVehicleBrand.isNotEmpty) order.driverVehicleBrand,
            if (order.driverPlate.isNotEmpty) order.driverPlate,
          ];
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ChatScreen(
                showBackButton: true,
                initialShowDetail: true,
                orderId: order.id,
                driverId: order.driverId,
                driverName: order.driverName,
                driverAvatarUrl: order.driverAvatarUrl,
                driverVehicleInfo: vehicleParts.join(' • '),
                orderStatus: order.status,
              ),
            ),
          );
        },
        onCallOrderDriver: (order) {
          showGeneralDialog(
            context: context,
            barrierDismissible: true,
            barrierLabel: 'VoiceCall',
            barrierColor: Colors.black.withValues(alpha: 0.35),
            transitionDuration: const Duration(milliseconds: 300),
            pageBuilder: (dialogContext, anim1, anim2) {
              return VoiceCallOverlay(
                orderId: order.id,
                peerName: order.driverName.isNotEmpty
                    ? '${order.driverName} (Driver)'
                    : 'Mitra Driver RideOn',
                peerAvatarUrl: order.driverAvatarUrl.isNotEmpty
                    ? order.driverAvatarUrl
                    : null,
              );
            },
          );
        },
        onOpenConversation: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ChatScreen(
                showBackButton: true,
                initialShowDetail: true,
                orderId: widget.orderId,
              ),
            ),
          );
        },
        onOpenCustomerService: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ChatScreen(
                showBackButton: true,
                initialShowDetail: true,
                isCustomerService: true,
                orderId: widget.orderId,
              ),
            ),
          );
        },
      );
    }

    final String? driverSubtitle = widget.isCustomerService
        ? null
        : (CustomerApiService.enableLocalFallback
            ? null
            : (_isOrderClosed
                ? 'Pesanan Selesai'
                : (_isDriverOnline
                    ? ((_resolvedDriverVehicleInfo ?? '').isNotEmpty
                        ? 'Online • $_resolvedDriverVehicleInfo'
                        : 'Online')
                    : 'Offline')));

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          ConversationHeader(
            isCustomerService: widget.isCustomerService,
            customTitle: !widget.isCustomerService &&
                    (_resolvedDriverName ?? '').isNotEmpty
                ? '${_resolvedDriverName!} (Driver)'
                : null,
            customSubtitle: driverSubtitle,
            avatarUrl: _resolvedDriverAvatarUrl,
            isOnline: widget.isCustomerService ? true : _isDriverOnline,
            canCall: _canCallDriver,
            onBack: () {
              if (widget.showBackButton) {
                Navigator.of(context).pop();
              } else {
                setState(() {
                  _showDetail = false;
                });
                _loadLiveInboxOrders();
              }
            },
            onCall: _showCallModal,
          ),
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
              children: [
                // 'Hari Ini' Date Pill
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 4),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6B48FC),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Hari Ini',
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),

                // Messages list
                ..._messages.map((msg) => MessageBubble(msg: msg, chat: _media)),
                if (_isWaitingAiReply)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'CS AI sedang mengetik...',
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          if (widget.isCustomerService &&
              CustomerApiService().hasSession &&
              !CustomerApiService.enableLocalFallback)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  key: const ValueKey('btn_escalate_cs_ticket'),
                  onPressed:
                      _isEscalatingTicket ? null : _escalateSupportTicket,
                  avatar: const Icon(
                    Icons.support_agent_rounded,
                    size: 16,
                    color: Color(0xFF6B48FC),
                  ),
                  label: Text(
                    _isEscalatingTicket
                        ? 'Membuat Tiket...'
                        : 'Eskalasi ke Admin CS',
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
                ),
              ),
            ),

          // Quick replies
          QuickRepliesBar(
            quickReplies: _quickReplies,
            onSelectReply: _sendMessage,
          ),

          // Message input bar
          ChatInputBar(
            tools: _media == null ? null : ChatTools(chat: _media!, onSent: _attachmentSent),
            controller: _messageController,
            hintText: widget.isCustomerService
                ? 'Ketik pesan untuk Customer Service...'
                : 'Ketik pesan untuk driver...',
            onSend: _sendMessage,
          ),
        ],
      ),
    );
  }
}
