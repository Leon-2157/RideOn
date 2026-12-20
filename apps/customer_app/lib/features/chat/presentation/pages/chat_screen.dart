import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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
  final VoidCallback? onBack;
  final int refreshTick;

  const ChatScreen({
    super.key,
    this.showBackButton = false,
    this.initialShowDetail = true,
    this.isCustomerService = false,
    this.orderId,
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

  late final List<Map<String, dynamic>> _messages;
  late List<String> _quickReplies;
  bool _isWaitingAiReply = false;
  bool _isEscalatingTicket = false;
  bool _isLoadingQuickReplies = false;
  bool _hasIncomingCall = false;
  String? _incomingCallerRole;
  StreamSubscription<DatabaseEvent>? _rtdbChatSub;
  WebRtcCallService? _incomingRtc;

  bool get _isLiveOrderChat =>
      !widget.isCustomerService &&
      (widget.orderId ?? '').isNotEmpty &&
      CustomerApiService().hasSession &&
      !CustomerApiService.enableLocalFallback;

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

    if (_isLiveOrderChat) {
      _messages.clear();
      _loadOrderChat();
      _subscribeIncomingCalls();
    }
  }

  Future<void> _loadOrderChat() async {
    final oid = widget.orderId ?? '';
    if (oid.isEmpty) return;
    try {
      final rows = await CustomerApiService().getOrderMessages(oid);
      if (mounted && rows.isNotEmpty) {
        setState(() {
          _messages
            ..clear()
            ..addAll(rows.map((m) {
              final role = (m['sender_role'] ?? '').toString().toUpperCase();
              return {
                'sender': role == 'CUSTOMER' ? 'user' : 'driver',
                'text': (m['message'] ?? '').toString(),
                'time': _formatIsoTime((m['created_at'] ?? '').toString()),
              };
            }));
        });
      }
    } catch (_) {}

    if (Firebase.apps.isEmpty) return;
    _rtdbChatSub?.cancel();
    _rtdbChatSub = FirebaseDatabase.instance
        .ref('order_chats/$oid')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final list = <Map<String, dynamic>>[];
        for (final entry in raw.entries) {
          final v = entry.value;
          if (v is Map) {
            final role = (v['sender_role'] ?? '').toString().toUpperCase();
            list.add({
              'sender': role == 'CUSTOMER' ? 'user' : 'driver',
              'text': (v['message'] ?? '').toString(),
              'time': _formatIsoTime((v['created_at'] ?? '').toString()),
              '_ts': (v['created_at'] ?? '').toString(),
            });
          }
        }
        list.sort((a, b) => (a['_ts'] as String).compareTo(b['_ts'] as String));
        if (list.isNotEmpty) {
          setState(() {
            _messages
              ..clear()
              ..addAll(list);
          });
        }
      }
    }, onError: (_) {});
  }

  String _formatIsoTime(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return 'Sekarang';
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
  }

  void _subscribeIncomingCalls() {
    final oid = widget.orderId ?? '';
    if (oid.isEmpty || Firebase.apps.isEmpty) return;
    _incomingRtc = WebRtcCallService();
    _incomingRtc!.listenIncomingCalls(
      orderId: oid,
      selfRole: 'CUSTOMER',
      onIncomingCall: (callerRole) {
        if (!mounted) return;
        setState(() {
          _hasIncomingCall = true;
          _incomingCallerRole = callerRole;
        });
      },
      onCallEnded: () {
        if (!mounted) return;
        setState(() {
          _hasIncomingCall = false;
          _incomingCallerRole = null;
        });
      },
    );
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

  Future<void> _loadLiveInboxOrders() async {
    final api = CustomerApiService();
    if (!api.hasSession || CustomerApiService.enableLocalFallback) return;
    if (mounted) setState(() => _isLoadingInbox = true);
    try {
      final orders = await api.getMyOrders();
      if (!mounted) return;
      final withDriver =
          orders.where((o) => o.driverId.trim().isNotEmpty).toList();
      setState(() {
        _inboxDriverOrders = withDriver;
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
            _messages = rows
                .map((m) => <String, dynamic>{
                      'sender': m.isFromCustomer ? 'user' : 'driver',
                      'text': m.message,
                      'time': _formatTimestamp(m.createdAt, null),
                    })
                .toList();
          });
        }
      } catch (_) {}
    }

    if (Firebase.apps.isEmpty) return;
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
        int resolveOrderMsgEpochMs(Map<String, dynamic> m) {
          final ts = m['timestamp'];
          if (ts is num && ts > 0) return ts.toInt();
          final parsed = DateTime.tryParse((m['created_at'] ?? '').toString());
          return parsed?.millisecondsSinceEpoch ?? 0;
        }
        list.sort((a, b) =>
            resolveOrderMsgEpochMs(a).compareTo(resolveOrderMsgEpochMs(b)));
        if (list.isNotEmpty) {
          setState(() {
            _messages = list
                .map((m) => <String, dynamic>{
                      'sender': (m['sender_role'] ?? '').toString().toUpperCase() ==
                              'CUSTOMER'
                          ? 'user'
                          : 'driver',
                      'text': (m['message'] ?? m['text'] ?? '').toString(),
                      'time': _formatTimestamp(
                        m['created_at']?.toString(),
                        m['timestamp'] is num ? (m['timestamp'] as num).toInt() : null,
                      ),
                    })
                .toList();
          });
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _rtdbChatSub?.cancel();
    _incomingRtc?.endCall();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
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

    if (_isLiveOrderChat) {
      try {
        await CustomerApiService().sendOrderMessage(
          orderId: widget.orderId!,
          message: text,
        );
      } catch (_) {}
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

  Future<void> _fetchAiQuickReplies() async {
    if (_isLoadingQuickReplies) return;
    setState(() => _isLoadingQuickReplies = true);
    try {
      final api = CustomerApiService();
      final reply = await api.aiChat(
        sessionId: 'qr_${api.cachedUserId ?? 'guest'}',
        message:
            'Berikan 3 balasan singkat Bahasa Indonesia (pisahkan dengan |) untuk customer menjawab driver ojol/kurir.',
      );
      final parsed = reply
          .split('|')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s.length <= 45)
          .take(3)
          .toList();
      if (mounted && parsed.isNotEmpty) {
        setState(() => _quickReplies = parsed);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingQuickReplies = false);
    }
  }

  void _showCallModal({bool isIncoming = false}) {
    setState(() => _hasIncomingCall = false);
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceCall',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (dialogContext, anim1, anim2) {
        return VoiceCallOverlay(
          orderId: widget.orderId,
          isIncoming: isIncoming,
        );
      },
    );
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
          if (_hasIncomingCall && (widget.orderId ?? '').isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF17152B),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.phone_in_talk_rounded,
                      color: Color(0xFF22C55E), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Panggilan masuk dari ${_incomingCallerRole ?? 'Driver'}',
                      style: GoogleFonts.roboto(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await _incomingRtc?.rejectCall(orderId: widget.orderId!);
                      if (mounted) setState(() => _hasIncomingCall = false);
                    },
                    child: const Text('Tolak',
                        style: TextStyle(color: Colors.redAccent)),
                  ),
                  ElevatedButton(
                    onPressed: () => _showCallModal(isIncoming: true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF22C55E),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Terima'),
                  ),
                ],
              ),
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
                ..._messages.map((msg) => MessageBubble(msg: msg)),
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

          if (!widget.isCustomerService &&
              CustomerApiService().hasSession &&
              !CustomerApiService.enableLocalFallback)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('btn_ai_quick_replies'),
                  onPressed:
                      _isLoadingQuickReplies ? null : _fetchAiQuickReplies,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                  label: Text(
                    _isLoadingQuickReplies
                        ? 'Menyiapkan Saran...'
                        : 'Saran Balasan AI',
                    style: GoogleFonts.roboto(fontSize: 11),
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
