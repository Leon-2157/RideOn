import 'package:order_chat/order_chat.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import '../../constants/app_colors.dart';
import '../../services/driver_api_service.dart';
import '../../services/driver_call_manager.dart';
import '../../services/webrtc_call_service.dart';
import 'call_screen.dart';

/// Model pesan chat untuk ruang obrolan Driver & Pelanggan
class ChatMessage {
  final String? id;
  final String text;
  final String time;
  final bool isFromDriver;
  final bool isCallStatus;
  final String? callStatusText;
  final bool isRead;

  const ChatMessage({
    this.id,
    required this.text,
    required this.time,
    this.isFromDriver = false,
    this.isCallStatus = false,
    this.callStatusText,
    this.isRead = false,
  });

  ChatMessage copyWith({bool? isRead}) => ChatMessage(
        id: id,
        text: text,
        time: time,
        isFromDriver: isFromDriver,
        isCallStatus: isCallStatus,
        callStatusText: callStatusText,
        isRead: isRead ?? this.isRead,
      );

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    final role = (map['sender_role'] ?? '').toString().toUpperCase();
    final createdRaw = (map['created_at'] ?? '').toString();
    var timeLabel = '';
    final dt = DateTime.tryParse(createdRaw);
    if (dt != null) {
      final local = dt.toLocal();
      timeLabel =
          '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
    } else if (map['timestamp'] is int) {
      final local =
          DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int).toLocal();
      timeLabel =
          '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
    } else {
      timeLabel = 'Baru saja';
    }
    return ChatMessage(
      id: (map['id'] ?? '').toString().isNotEmpty ? map['id'].toString() : null,
      text: (map['message'] ?? map['text'] ?? '').toString(),
      time: timeLabel,
      isFromDriver: role == 'DRIVER',
      isRead: map['is_read'] == true || map['is_read'] == 1,
    );
  }
}

class ChatDetailScreen extends StatefulWidget {
  final String customerName;
  final String avatarInitials;
  final bool isOnline;
  final List<ChatMessage>? initialMessages;
  final String? orderId;

  final WebRtcCallService Function({ValueChanged<String>? onStatusChanged})
      createCallService;

  const ChatDetailScreen({
    super.key,
    this.customerName = 'Pelanggan',
    this.avatarInitials = 'PL',
    this.isOnline = true,
    this.initialMessages,
    this.orderId,
    this.createCallService = WebRtcCallService.new,
  });

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late List<ChatMessage> _messages;
  final Set<String> _seenMessageIds = {};

  StreamSubscription<DatabaseEvent>? _rtdbChatSub;
  StreamSubscription<DatabaseEvent>? _rtdbChatChangeSub;
  WebRtcCallService? _incomingCallWatcher;
  WebRtcCallService? _activeCallService;
  bool _hasIncomingCall = false;
  String _incomingCallerLabel = '';
  String _incomingCallerInitials = '';

  String _callStatus = 'Menghubungi...';
  bool _isInCall = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  int _callDurationSeconds = 0;
  Timer? _callTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialMessages != null) {
      _messages = List.from(widget.initialMessages!);
    } else if (widget.orderId != null && widget.orderId!.isNotEmpty) {
      _messages = [];
    } else {
      _messages = [
        const ChatMessage(
          text: 'Hi bang, saya sudah sesuai titik penjemputan',
          time: '10.11',
          isFromDriver: false,
        ),
      ];
    }

    if (widget.orderId != null && widget.orderId!.isNotEmpty) {
      unawaited(_initLiveChatAndCalls(widget.orderId!));
    }
  }

  Future<void> _initLiveChatAndCalls(String orderId) async {
    if (!DriverApiService().hasSession) {
      await DriverApiService().restoreSession();
    }
    if (DriverApiService().hasSession) {
      try {
        final serverMsgs = await DriverApiService().getOrderMessages(orderId);
        if (mounted && serverMsgs.isNotEmpty) {
          setState(() {
            _messages = [];
            _seenMessageIds.clear();
            for (final raw in serverMsgs) {
              _appendRemoteMessage(raw);
            }
          });
          _scrollToBottom();
        }
      } catch (e) {
        debugPrint('[ChatDetailScreen] getOrderMessages error: $e');
      }
    }

    if (Firebase.apps.isNotEmpty) {
      try {
        _rtdbChatSub = FirebaseDatabase.instance
            .ref('order_chats/$orderId')
            .onChildAdded
            .listen((event) {
          final val = event.snapshot.value;
          if (val is Map && mounted) {
            setState(() {
              _appendRemoteMessage(Map<String, dynamic>.from(val));
            });
          }
        });
        _rtdbChatChangeSub = FirebaseDatabase.instance
            .ref('order_chats/$orderId')
            .onChildChanged
            .listen((event) {
          final val = event.snapshot.value;
          if (val is Map && mounted) {
            setState(() {
              _appendRemoteMessage(Map<String, dynamic>.from(val));
            });
          }
        });
      } catch (_) {}

      _incomingCallWatcher = WebRtcCallService();
      String? incomingRole;
      String? incomingName;
      _incomingCallWatcher!.listenIncomingCalls(
        orderId: orderId,
        selfRole: 'DRIVER',
        onIncomingCallData: (data) {
          incomingRole = (data['caller_role'] ?? '').toString().toUpperCase();
          incomingName = (data['caller_name'] ?? '').toString().trim();
        },
        onIncomingCall: (callerRole) {
          if (mounted) {
            final role = (incomingRole ?? callerRole).toUpperCase();
            final resolved = DriverCallManager.resolveCallerName(
              callerRole: role,
              rawCallerName: incomingName,
              customerName: widget.customerName,
            );
            setState(() {
              _hasIncomingCall = true;
              _incomingCallerLabel = resolved;
              _incomingCallerInitials =
                  DriverCallManager.computeInitials(resolved, callerRole: role);
            });
          }
        },
        onCallEnded: () {
          if (mounted) {
            setState(() => _hasIncomingCall = false);
          }
        },
      );
    }
  }

  void _appendRemoteMessage(Map<String, dynamic> raw) {
    final msgId = (raw['id'] ?? '').toString();
    final isRead = raw['is_read'] == true || raw['is_read'] == 1;
    if (msgId.isNotEmpty && _seenMessageIds.contains(msgId)) {
      if (isRead) {
        final idx = _messages.indexWhere((m) => m.id == msgId);
        if (idx != -1 && !_messages[idx].isRead) {
          _messages[idx] = _messages[idx].copyWith(isRead: true);
        }
      }
      return;
    }
    if (msgId.isNotEmpty) _seenMessageIds.add(msgId);

    final text = (raw['message'] ?? raw['message_text'] ?? '').toString();
    if (text.isEmpty) return;

    final role = (raw['sender_role'] ?? '').toString().toUpperCase();
    final createdAt = (raw['created_at'] ?? '').toString();
    final timeStr = _formatIsoTime(createdAt);

    if (role == 'DRIVER') {
      final localIdx = _messages.lastIndexWhere(
        (m) => m.id == null && m.isFromDriver && m.text == text,
      );
      if (localIdx != -1) {
        _messages[localIdx] = ChatMessage(
          id: msgId.isNotEmpty ? msgId : null,
          text: text,
          time: timeStr,
          isFromDriver: true,
          isRead: isRead,
        );
        return;
      }
    }

    final isCall = text.trim().startsWith('📞') ||
        text.trim().startsWith('Panggilan suara') ||
        text.trim().startsWith('Panggilan berakhir') ||
        text.trim().startsWith('Panggilan tidak terjawab') ||
        text.trim().startsWith('Panggilan ditolak');

    _messages.add(
      ChatMessage(
        id: msgId.isNotEmpty ? msgId : null,
        text: text,
        time: timeStr,
        isFromDriver: role == 'DRIVER',
        isCallStatus: isCall,
        callStatusText: isCall ? text.replaceFirst('📞', '').trim() : null,
        isRead: isRead,
      ),
    );
  }

  String _formatIsoTime(String iso) {
    final parsed = DateTime.tryParse(iso)?.toLocal();
    final dt = parsed ?? DateTime.now();
    return '${dt.hour.toString().padLeft(2, '0')}.${dt.minute.toString().padLeft(2, '0')}';
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _rtdbChatSub?.cancel();
    _rtdbChatChangeSub?.cancel();
    unawaited(_incomingCallWatcher?.stopListeningIncomingCalls());
    unawaited(_activeCallService?.endCall());
    _messageController.dispose();
    _scrollController.dispose();
    _callTimer?.cancel();
    super.dispose();
  }

  OrderChat? get _media {
    final id = widget.orderId;
    if (id == null || id.isEmpty) return null;
    final api = DriverApiService();
    return OrderChat(id, api.resolveUrl, api.getToken, client: api.clientOverride);
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}';

    setState(() {
      _messages.add(
        ChatMessage(
          text: text,
          time: timeStr,
          isFromDriver: true,
        ),
      );
      _messageController.clear();
    });
    _scrollToBottom();

    final orderId = widget.orderId;
    if (orderId != null && orderId.isNotEmpty && DriverApiService().hasSession) {
      unawaited(
        DriverApiService().sendOrderMessage(orderId, text).then((saved) {
          final id = (saved['id'] ?? '').toString();
          if (id.isNotEmpty) _seenMessageIds.add(id);
        }).catchError((_) {}),
      );
    }

    // Auto-scroll ke pesan terbaru
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _startCall() {
    if (_isInCall) return;
    final orderId = widget.orderId ?? '';
    setState(() {
      _isInCall = true;
      _callStatus = orderId.isEmpty ? 'Tidak ada pesanan aktif' : 'Menghubungi...';
      _callDurationSeconds = 0;
      _isMuted = false;
      _isSpeakerOn = false;
    });
    if (orderId.isEmpty) return;

    late final WebRtcCallService service;
    service = widget.createCallService(onStatusChanged: (status) {
      if (!mounted || _activeCallService != service) return;
      if (status == 'ENDED' || status == 'REJECTED') {
        _endCall();
      } else if (status == 'UNAVAILABLE' || status == 'LOCAL_ONLY') {
        setState(() => _callStatus = 'Panggilan tidak tersedia');
      } else if (status == 'CONNECTED' && _callTimer == null) {
        // CONNECTED is emitted after applying the recipient's SDP answer.
        setState(() {
          _callTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
            setState(() => _callDurationSeconds = timer.tick);
          });
        });
      }
    });
    _activeCallService = service;
    unawaited(service.startCall(orderId: orderId, callerRole: 'DRIVER'));
  }

  void _endCall() {
    final elapsed = _callDurationSeconds;
    _callTimer?.cancel();
    _callTimer = null;
    unawaited(_activeCallService?.endCall());
    _activeCallService = null;
    final label = elapsed >= 5
        ? '📞 Panggilan suara (${_formatDuration(elapsed)})'
        : '📞 Panggilan berakhir';
    setState(() {
      _isInCall = false;
      _messages.add(
        ChatMessage(
          text: label,
          time: _formatIsoTime(''),
          isFromDriver: true,
          isCallStatus: true,
          callStatusText: label.replaceFirst('📞', '').trim(),
        ),
      );
    });
    final orderId = widget.orderId;
    if (orderId != null && orderId.isNotEmpty && DriverApiService().hasSession) {
      unawaited(
        DriverApiService().sendOrderMessage(orderId, label).then((saved) {
          final id = (saved['id'] ?? '').toString();
          if (id.isNotEmpty) _seenMessageIds.add(id);
        }).catchError((_) {}),
      );
    }
  }

  String _formatDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // 1. Konten Utama Chat
          Column(
            children: [
              _buildHeader(context),
              if (_hasIncomingCall && widget.orderId != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF17152B),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.call_received_rounded, color: Color(0xFF00D26A)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Panggilan suara masuk dari ${_incomingCallerLabel.isNotEmpty ? _incomingCallerLabel : widget.customerName}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          setState(() => _hasIncomingCall = false);
                          await WebRtcCallService().rejectCall(orderId: widget.orderId!);
                        },
                        child: const Text('Tolak', style: TextStyle(color: Colors.redAccent)),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00A859)),
                        onPressed: () {
                          final callerName = _incomingCallerLabel.isNotEmpty
                              ? _incomingCallerLabel
                              : widget.customerName;
                          final callerInitials = _incomingCallerInitials.isNotEmpty
                              ? _incomingCallerInitials
                              : widget.avatarInitials;
                          setState(() => _hasIncomingCall = false);
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => CallScreen(
                                customerName: callerName,
                                avatarInitials: callerInitials,
                                orderId: widget.orderId,
                                isIncoming: true,
                              ),
                            ),
                          );
                        },
                        child: const Text('Terima', style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _buildMessagesList(),
              ),
              _buildInputBar(),
            ],
          ),

          // 2. Fullscreen Call Overlay sesuai Figma (telpon berlangsung.png)
          if (_isInCall)
            Positioned.fill(
              child: _buildCallOverlay(),
            ),
        ],
      ),
    );
  }

  /// Header Bar Atas sesuai Figma (chat.png)
  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 8,
        left: 16,
        right: 16,
        bottom: 12,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF9D84FC),
            Color(0xFFC7B7FC),
          ],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Row(
        children: [
          // Tombol Kembali
          InkWell(
            onTap: () => Navigator.of(context).pop(),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.arrow_back,
                color: AppColors.dark,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Avatar dengan Online Badge
          Stack(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFF6B48FC),
                child: Text(
                  widget.avatarInitials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              if (widget.isOnline)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0xFF00D26A),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),

          // Nama & Status
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.customerName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.dark,
                  ),
                ),
                Text(
                  widget.isOnline ? 'Online' : 'Offline',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF4A3E8A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // Tombol Telepon Hijau
          InkWell(
            onTap: _startCall,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F8F0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.phone_rounded,
                color: Color(0xFF00A859),
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Daftar Pesan Chat
  Widget _buildMessagesList() {
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        // Pill Tanggal "Hari Ini"
        Center(
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF6B48FC),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'Hari Ini',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),

        // Iterasi Gelembung Pesan
        ..._messages.map((msg) => _buildMessageBubble(msg)),
      ],
    );
  }

  /// Gelembung Pesan Tunggal Sesuai Figma
  Widget _buildMessageBubble(ChatMessage msg) {
    if (msg.isCallStatus) {
      // Bubble Notifikasi Telepon (chat-2.png & chat-4.png)
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF7C5CEE),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.phone_missed_rounded,
                color: Color(0xFFFF4D4F),
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                msg.callStatusText ?? 'Panggilan berakhir',
                style: const TextStyle(
                  color: Colors.white,
                  fontStyle: FontStyle.italic,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 14),
              Text(
                msg.time,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final bool isDriver = msg.isFromDriver;
    final alignment = isDriver ? Alignment.centerRight : Alignment.centerLeft;
    final bubbleColor = isDriver
        ? const Color(0xFF7C5CEE)
        : const Color(0xFF1E1A34);

    final isAttachment =
        _media != null && msg.id != null && AttachmentBubble.matches(msg.text);
    final isPhotoBubble = isAttachment && AttachmentBubble.isPhoto(msg.text);
    final metaFooter = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          msg.time,
          style: TextStyle(
            color: Colors.white.withValues(alpha: isPhotoBubble ? 0.95 : 0.7),
            fontSize: 11,
          ),
        ),
        if (isDriver) ...[
          const SizedBox(width: 4),
          Icon(
            msg.isRead ? Icons.done_all_rounded : Icons.done_rounded,
            size: 14,
            color: msg.isRead
                ? const Color(0xFF7DD3FC)
                : Colors.white.withValues(alpha: isPhotoBubble ? 0.9 : 0.7),
          ),
        ],
      ],
    );

    return Align(
      alignment: alignment,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: isPhotoBubble
            ? const EdgeInsets.all(4)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.76,
        ),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isDriver ? 16 : 4),
            bottomRight: Radius.circular(isDriver ? 4 : 16),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: isPhotoBubble
            ? AttachmentBubble(
                key: ValueKey(msg.id),
                chat: _media!,
                messageId: msg.id!,
                text: msg.text,
                color: Colors.white,
                footer: metaFooter,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (isAttachment)
                    AttachmentBubble(
                      key: ValueKey(msg.id),
                      chat: _media!,
                      messageId: msg.id!,
                      text: msg.text,
                      color: Colors.white,
                    )
                  else
                    Text(
                      msg.text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                  const SizedBox(height: 4),
                  metaFooter,
                ],
              ),
      ),
    );
  }

  /// Input Bar Bawah (Ketik pesan untuk driver... & Tombol Send)
  Widget _buildInputBar() {
    return Container(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 10,
        bottom: MediaQuery.of(context).padding.bottom + 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.white,
        border: Border(
          top: BorderSide(
            color: Colors.grey.withValues(alpha: 0.15),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          if (_media != null)
            ChatTools(chat: _media!, onSent: (raw) {
              setState(() => _appendRemoteMessage(raw));
              _scrollToBottom();
            }),
          // Input Teks Berbentuk Pill
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F8FB),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: const Color(0xFFD6E2EE),
                  width: 1,
                ),
              ),
              child: TextField(
                controller: _messageController,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                decoration: const InputDecoration(
                  hintText: 'Ketik pesan untuk pelanggan...',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF8C9BAE),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Tombol Kirim Ungu
          InkWell(
            onTap: _sendMessage,
            borderRadius: BorderRadius.circular(24),
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Color(0xFF6B48FC),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.send_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Overlay Panggilan Telepon Berlangsung (telpon berlangsung.png)
  Widget _buildCallOverlay() {
    return Container(
      color: const Color(0xFF1E1A34).withValues(alpha: 0.95),
      child: SafeArea(
        child: Column(
          children: [
            // Top Bar Panggilan (tanpa tombol back di sudut atas saat telepon berlangsung)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: const Color(0xFF6B48FC),
                    child: Text(
                      widget.avatarInitials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.customerName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _callTimer == null
                              ? _callStatus
                              : _formatDuration(_callDurationSeconds),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const Spacer(),

            // Avatar Besar Tengah dengan Border Putih
            Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: CircleAvatar(
                backgroundColor: const Color(0xFF6B48FC),
                child: Text(
                  widget.avatarInitials,
                  style: const TextStyle(
                    fontSize: 54,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const Spacer(),

            // Dock Kontrol Telepon Bawah
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.2),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Speaker Button
                  InkWell(
                    onTap: () {
                      setState(() {
                        _isSpeakerOn = !_isSpeakerOn;
                      });
                      unawaited(_activeCallService?.toggleSpeaker(_isSpeakerOn));
                    },
                    borderRadius: BorderRadius.circular(28),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isSpeakerOn
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.25),
                      ),
                      child: Icon(
                        _isSpeakerOn
                            ? Icons.volume_up_rounded
                            : Icons.volume_down_rounded,
                        color: _isSpeakerOn ? AppColors.dark : Colors.white,
                        size: 26,
                      ),
                    ),
                  ),

                  // Mute Mic Button
                  InkWell(
                    onTap: () {
                      setState(() {
                        _isMuted = !_isMuted;
                      });
                      unawaited(_activeCallService?.toggleMute(_isMuted));
                    },
                    borderRadius: BorderRadius.circular(28),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isMuted
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.25),
                      ),
                      child: Icon(
                        _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        color: _isMuted ? AppColors.dark : Colors.white,
                        size: 26,
                      ),
                    ),
                  ),

                  // End Call Red Button
                  InkWell(
                    onTap: _endCall,
                    borderRadius: BorderRadius.circular(28),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFEB4335),
                      ),
                      child: const Icon(
                        Icons.call_end_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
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
