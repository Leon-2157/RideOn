import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';

import '../modules/call/voice_call_overlay.dart';
import '../modules/conversation/chat_input_bar.dart';
import '../modules/conversation/chat_tracking.dart';
import '../modules/conversation/conversation_header.dart';
import '../modules/conversation/message_bubble.dart';
import '../modules/conversation/quick_replies_bar.dart';
import '../modules/conversation/support_ticket_history.dart';
import '../modules/inbox/inbox_view.dart';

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

class _OutgoingMessage {
  final String text;
  bool waiting = false;

  _OutgoingMessage(this.text);
}

class _ChatScreenState extends State<ChatScreen> {
  static const _pollInterval = Duration(seconds: 4);
  static final _random = Random.secure();
  final _api = CustomerApiService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _confirmed = <String, OrderChatMessage>{};
  final _outgoing = <String, _OutgoingMessage>{};
  final _supportMessages = <Map<String, dynamic>>[];
  List<CustomerOrder> _inbox = [];
  late bool _showDetail;
  int _scope = 0;
  int _inboxRequest = 0;
  bool _loadingInbox = false;
  bool _loadingMessages = false;
  bool _loadingTracking = false;
  bool _accessDenied = false;
  bool _serverCanSend = false;
  String? _chatNotice;
  Timer? _pollTimer;
  Timer? _presenceTimer;
  int _version = 0;
  String? _driverId;
  String? _orderStatus;
  ChatPresence _presence = ChatPresence.unknown;
  DateTime? _presenceDeadline;
  DateTime? _lastServerTime;
  bool _waitingForAi = false;
  bool _creatingTicket = false;
  String? _aiNotice;
  String? _ticketNotice;
  String? _lastQuestion;
  Future<List<Map<String, dynamic>>?>? _tickets;

  bool get _preview =>
      !widget.isCustomerService &&
      CustomerApiService.enableLocalFallback &&
      (widget.orderId ?? '').isEmpty;
  bool get _trackableOrder => const {
    'DRIVER_ASSIGNED',
    'DRIVER_AT_PICKUP',
    'IN_TRANSIT',
  }.contains(_orderStatus);
  bool get _closed => const {
    'CANCELLED',
    'COMPLETED',
    'TALANGAN_CLAIMED',
  }.contains(_orderStatus);
  bool get _canSend =>
      _api.hasSession &&
      !_accessDenied &&
      _serverCanSend &&
      (_trackableOrder || _orderStatus == 'DELIVERED');
  bool get _canAskAi => _api.hasSession && !_waitingForAi;
  bool get _canCall =>
      _api.hasSession &&
      !_accessDenied &&
      _trackableOrder &&
      (_driverId ?? '').isNotEmpty &&
      _effectivePresence == ChatPresence.online;

  ChatPresence get _effectivePresence =>
      _presenceDeadline?.isAfter(DateTime.now()) == true &&
          _trackableOrder &&
          !_accessDenied
      ? _presence
      : ChatPresence.unknown;

  bool get _verifiedPeer =>
      (_driverId ?? '').isNotEmpty &&
      _driverId == widget.driverId &&
      !_accessDenied;

  @override
  void initState() {
    super.initState();
    _showDetail = widget.initialShowDetail || widget.showBackButton;
    _api.sessionChanges.addListener(_onSessionChange);
    _start();
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId ||
        oldWidget.driverId != widget.driverId ||
        oldWidget.isCustomerService != widget.isCustomerService ||
        oldWidget.initialShowDetail != widget.initialShowDetail ||
        oldWidget.showBackButton != widget.showBackButton) {
      _showDetail = widget.initialShowDetail || widget.showBackButton;
      _resetScope();
      _start();
    } else if (oldWidget.refreshTick != widget.refreshTick) {
      if (_showDetail) {
        _poll();
      } else {
        unawaited(_loadInbox());
      }
    }
  }

  bool _current(int scope) => mounted && scope == _scope;

  void _onSessionChange() {
    if (!mounted) return;
    setState(_resetScope);
    _start();
  }

  void _resetScope() {
    _scope++;
    _pollTimer?.cancel();
    _loadingMessages = false;
    _loadingTracking = false;
    _loadingInbox = false;
    _inbox = [];
    _version = 0;
    _driverId = null;
    _orderStatus = null;
    _chatNotice = null;
    _accessDenied = false;
    _clearThread();
    _supportMessages.clear();
    _waitingForAi = false;
    _creatingTicket = false;
    _lastQuestion = null;
    _aiNotice = null;
    _ticketNotice = null;
    _tickets = null;
  }

  void _clearThread() {
    _serverCanSend = false;
    _confirmed.clear();
    _outgoing.clear();
    _input.clear();
    _lastServerTime = null;
    _clearPresence();
  }

  void _clearPresence() {
    _presenceTimer?.cancel();
    _presenceDeadline = null;
    _presence = ChatPresence.unknown;
  }

  void _start() {
    if (!_api.hasSession || _preview) return;
    if (!_showDetail) {
      unawaited(_loadInbox());
    } else if (!widget.isCustomerService && (widget.orderId ?? '').isNotEmpty) {
      _poll();
      _pollTimer = Timer.periodic(_pollInterval, (_) => _poll());
    }
  }

  Future<void> _loadInbox() async {
    if (!_api.hasSession || CustomerApiService.enableLocalFallback) return;
    final scope = _scope;
    final request = ++_inboxRequest;
    setState(() => _loadingInbox = true);
    try {
      final orders = await _api.getMyOrders();
      if (_current(scope) && request == _inboxRequest) {
        setState(
          () => _inbox = orders.where((o) => o.driverId.isNotEmpty).toList(),
        );
      }
    } catch (_) {
      // Do not reuse another account's order list on failure.
    } finally {
      if (_current(scope) && request == _inboxRequest) {
        setState(() => _loadingInbox = false);
      }
    }
  }

  void _poll() {
    final id = widget.orderId;
    if (!_showDetail ||
        widget.isCustomerService ||
        id == null ||
        id.isEmpty ||
        !_api.hasSession) {
      return;
    }
    if (!_loadingMessages) unawaited(_loadMessages(id, _scope));
    if (!_loadingTracking && !_closed) unawaited(_loadTracking(id, _scope));
  }

  // Both REST reads can observe a reassignment. Neither may roll back a newer
  // assignment/status seen by the other, even if an older request finishes last.
  bool _acceptThread(String driverId, int version, String status) {
    if (version < _version ||
        (version == _version &&
            _driverId != null &&
            (_driverId != driverId || _orderStatus != status))) {
      return false;
    }
    if (_driverId != driverId) _clearThread();
    _driverId = driverId;
    _version = version;
    _orderStatus = status;
    if (!_trackableOrder) _clearPresence();
    return true;
  }

  Future<void> _loadMessages(String orderId, int scope) async {
    _loadingMessages = true;
    try {
      final history = await _api.getOrderChat(orderId);
      if (!_current(scope)) return;
      final previousCount = _confirmed.length;
      setState(() {
        if (!_acceptThread(history.driverId, history.version, history.status)) {
          return;
        }
        _serverCanSend = history.canSend;
        _accessDenied = false;
        _chatNotice = null;
        for (final saved in history.messages) {
          _confirm(saved);
        }
      });
      if (_confirmed.length != previousCount) _scrollToBottom();
    } catch (error) {
      if (!_current(scope)) return;
      setState(() {
        if (error is CustomerApiException &&
            const {401, 403, 404}.contains(error.statusCode)) {
          _accessDenied = true;
          _clearThread();
          _chatNotice = 'Chat pesanan tidak dapat diakses.';
        } else {
          _chatNotice = 'Gagal memuat chat. Akan dicoba lagi.';
        }
      });
    } finally {
      if (_current(scope)) _loadingMessages = false;
    }
  }

  Future<void> _loadTracking(String orderId, int scope) async {
    _loadingTracking = true;
    final started = Stopwatch()..start();
    try {
      final raw = await _api.getOrderTracking(orderId);
      if (!_current(scope)) return;
      final tracking = ChatTracking.fromMap(raw);
      if (tracking.orderId != orderId ||
          tracking.customerId != _api.cachedUserId) {
        return;
      }
      setState(() {
        if (!_acceptThread(
          tracking.driverId,
          tracking.version,
          tracking.status,
        )) {
          return;
        }
        if (!_trackableOrder || tracking.driverId.isEmpty || _accessDenied) {
          return;
        }
        final time = tracking.serverTime;
        final last = _lastServerTime;
        if (time != null && last != null && !time.isAfter(last)) return;
        _lastServerTime = time ?? last;
        _clearPresence();
        final remaining = tracking.remaining(started.elapsed);
        if (remaining <= Duration.zero) return;
        _presence = tracking.presence;
        _presenceDeadline = DateTime.now().add(remaining);
        _presenceTimer = Timer(remaining, () {
          if (_current(scope)) setState(_clearPresence);
        });
      });
    } catch (error) {
      if (_current(scope) &&
          error is CustomerApiException &&
          const {401, 403, 404}.contains(error.statusCode)) {
        setState(_clearPresence);
      }
    } finally {
      if (_current(scope)) _loadingTracking = false;
    }
  }

  void _confirm(OrderChatMessage saved) {
    _confirmed[saved.id] = saved;
    if (saved.isFromCustomer &&
        saved.senderId == _api.cachedUserId &&
        _outgoing[saved.clientMessageId]?.text == saved.message) {
      _outgoing.remove(saved.clientMessageId);
    }
  }

  Future<void> _submit([String? suggestion]) async {
    final text = (suggestion ?? _input.text).trim();
    if (text.isEmpty || text.runes.length > 2000) return;
    if (widget.isCustomerService) {
      if (_canAskAi) await _askAi(text);
      return;
    }
    if (!_canSend) return;
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _outgoing[id] = _OutgoingMessage(text);
    _input.clear();
    unawaited(_deliver(id));
    _scrollToBottom();
  }

  Future<void> _deliver(String id) async {
    final pending = _outgoing[id];
    final driverId = _driverId;
    if (!_canSend || pending == null || pending.waiting || driverId == null) {
      return;
    }
    final scope = _scope;
    setState(() => pending.waiting = true);
    bool stillPending() => _current(scope) && identical(_outgoing[id], pending);
    try {
      final saved = await _api.sendOrderMessage(
        orderId: widget.orderId!,
        driverId: driverId,
        clientMessageId: id,
        message: pending.text,
      );
      if (stillPending()) setState(() => _confirm(saved));
    } catch (error) {
      if (!stillPending()) return;
      if (error is CustomerApiException &&
          const {401, 403, 404}.contains(error.statusCode)) {
        setState(() {
          _accessDenied = true;
          _clearThread();
          _chatNotice = 'Chat pesanan tidak dapat diakses.';
        });
      } else {
        setState(() => pending.waiting = false);
      }
      if (error is CustomerApiException && error.statusCode == 409) _poll();
    }
  }

  Future<void> _askAi(String text) async {
    final scope = _scope;
    setState(() {
      _lastQuestion = text;
      _supportMessages.add({
        'sender': 'user',
        'text': text,
        'time': 'Sekarang',
      });
      _input.clear();
      _aiNotice = null;
      _waitingForAi = true;
    });
    _scrollToBottom();
    try {
      final reply = await _api.aiChat(
        sessionId: 'cs_${_api.cachedUserId}',
        message: text,
      );
      if (!_current(scope)) return;
      setState(
        () => _supportMessages.add({
          'sender': 'ai',
          'text': reply,
          'time': 'Asisten AI',
        }),
      );
    } catch (_) {
      if (_current(scope)) {
        setState(
          () => _aiNotice = 'Asisten AI tidak tersedia. Buat tiket bantuan agar tim RideOn bisa menanggapi.',
        );
      }
    } finally {
      if (_current(scope)) {
        setState(() => _waitingForAi = false);
        _scrollToBottom();
      }
    }
  }

  Future<void> _createTicket() async {
    if (_creatingTicket || !_api.hasSession) return;
    final scope = _scope;
    final draft = _input.text.trim();
    final text = draft.isNotEmpty ? draft : _lastQuestion;
    if (text == null) {
      setState(() => _ticketNotice = 'Tulis kendala Anda untuk membuat tiket.');
      return;
    }
    setState(() {
      _creatingTicket = true;
      _ticketNotice = null;
    });
    try {
      final ticket = await _api.createSupportTicket(
        orderId: widget.orderId,
        subject: 'Bantuan CS In-App',
        bodyText: text,
      );
      if (!_current(scope)) return;
      final status = ticketStatusLabel(ticket['status']);
      setState(() {
        if (draft.isNotEmpty && _input.text.trim() == draft) _input.clear();
        if (_lastQuestion == text) _lastQuestion = null;
        _ticketNotice =
            'Tiket #${ticket['id']} tersimpan ($status). Cek balasan di Tiket saya.';
      });
    } catch (_) {
      if (_current(scope)) {
        setState(
          () => _ticketNotice = 'Tiket belum terkonfirmasi. Periksa Tiket saya sebelum mencoba lagi.',
        );
      }
    } finally {
      if (_current(scope)) setState(() => _creatingTicket = false);
    }
  }

  void _loadTickets() {
    if (!_api.hasSession) return;
    final request = _fetchTickets();
    setState(() {
      _tickets = request;
    });
  }

  Future<List<Map<String, dynamic>>?> _fetchTickets() async {
    try {
      return await _api.getSupportTickets();
    } catch (_) {
      return null;
    }
  }

  void _scrollToBottom() {
    final scope = _scope;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current(scope) && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showCallModal() {
    if (!_canCall) return;
    final scope = _scope;
    final driver = _driverId;
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceCall',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) {
        if (!_current(scope) || driver != _driverId || !_canCall) {
          return const AlertDialog(content: Text('Panggilan tidak tersedia.'));
        }
        return VoiceCallOverlay(
          orderId: widget.orderId,
          peerName: _peerName,
          peerAvatarUrl: _verifiedPeer ? widget.driverAvatarUrl : null,
        );
      },
    );
  }

  String? get _peerName => _verifiedPeer && (widget.driverName ?? '').isNotEmpty
      ? '${widget.driverName} (Driver)'
      : null;

  void _back() {
    if (widget.showBackButton) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _showDetail = false;
        _resetScope();
      });
      _start();
    }
  }

  @override
  void dispose() {
    _api.sessionChanges.removeListener(_onSessionChange);
    _pollTimer?.cancel();
    _presenceTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _buildInbox() => ChatInboxView(
    onBack: widget.onBack,
    driverOrders: _inbox,
    isLoading: _loadingInbox,
    onOpenOrderConversation: (order) => _open(
      ChatScreen(
        showBackButton: true,
        orderId: order.id,
        driverId: order.driverId,
        driverName: order.driverName,
        driverAvatarUrl: order.driverAvatarUrl,
        driverVehicleInfo: [
          order.driverVehicleBrand,
          order.driverPlate,
        ].where((s) => s.isNotEmpty).join(' • '),
      ),
    ),
    onOpenConversation: () =>
        _open(ChatScreen(showBackButton: true, orderId: widget.orderId)),
    onOpenCustomerService: () => _open(
      ChatScreen(
        showBackButton: true,
        isCustomerService: true,
        orderId: widget.orderId,
      ),
    ),
  );

  void _open(ChatScreen screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  static String _formatTime(DateTime date) {
    final local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
  }

  List<Widget> _buildMessages() {
    if (widget.isCustomerService) {
      return _supportMessages.map((m) => MessageBubble(msg: m)).toList();
    }
    if (_preview) {
      return const [
        MessageBubble(
          msg: {
            'sender': 'driver',
            'text': 'Halo bu, saya sudah sampai di pasar.',
            'time': '10.11',
          },
        ),
      ];
    }
    final confirmed = _confirmed.values.toList()
      ..sort((a, b) {
        final byDate = a.createdAt.compareTo(b.createdAt);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    return [
      for (final m in confirmed)
        MessageBubble(
          key: ValueKey(m.id),
          msg: {
            'sender': m.isFromCustomer ? 'user' : 'driver',
            'text': m.message,
            'time': _formatTime(m.createdAt),
          },
          deliveryStatus: m.isFromCustomer ? 'Terkirim' : null,
        ),
      for (final entry in _outgoing.entries)
        MessageBubble(
          key: ValueKey(entry.key),
          msg: {'sender': 'user', 'text': entry.value.text, 'time': ''},
          deliveryStatus: entry.value.waiting ? 'Menunggu…' : 'Gagal dikirim',
          onRetry: !entry.value.waiting && _canSend
              ? () => _deliver(entry.key)
              : null,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!_showDetail) return _buildInbox();
    final tickets = _tickets;
    if (tickets != null && _api.hasSession) {
      return SupportTicketHistory(
        tickets: tickets,
        onBack: () => setState(() => _tickets = null),
        onReload: _loadTickets,
      );
    }
    final support = widget.isCustomerService;
    final isOnline = _effectivePresence == ChatPresence.online;
    final vehicle = _verifiedPeer ? widget.driverVehicleInfo ?? '' : '';
    final subtitle = support || _preview
        ? null
        : switch (_orderStatus) {
            'CANCELLED' => 'Pesanan dibatalkan',
            'COMPLETED' || 'TALANGAN_CLAIMED' => 'Pesanan selesai',
            _ => switch (_effectivePresence) {
              ChatPresence.online =>
                vehicle.isEmpty ? 'Online' : 'Online • $vehicle',
              ChatPresence.offline => 'Offline',
              ChatPresence.unknown => 'Status driver tidak diketahui',
            },
          };
    final notice = support ? _aiNotice : _chatNotice ?? _unavailableNotice;
    final enabled = support ? _canAskAi : _canSend;
    final replies = support
        ? const [
            'Kendala Pesanan',
            'Bantuan Akun',
            'Metode Pembayaran',
            'Hubungi Tim Teknis',
          ]
        : _preview
        ? const [
            'Boleh mas, sekalian aja',
            'Makasih ya mas',
            'Segera meluncur ya mas',
          ]
        : const [
            'Sudah di titik jemput',
            'Mohon ditunggu sebentar',
            'Terima kasih kak',
          ];
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          ConversationHeader(
            isCustomerService: support,
            customTitle: _peerName,
            customSubtitle: subtitle,
            avatarUrl: _verifiedPeer ? widget.driverAvatarUrl : null,
            isOnline: isOnline || _preview,
            canCall: _canCall,
            onBack: _back,
            onCall: _showCallModal,
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              children: [
                ..._buildMessages(),
                if (_waitingForAi)
                  const Center(child: Text('Menunggu jawaban asisten AI…')),
              ],
            ),
          ),
          if (notice != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(notice),
            ),
          if (support && _api.hasSession) ...[
            if (_ticketNotice != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(_ticketNotice!),
              ),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  key: const ValueKey('btn_escalate_cs_ticket'),
                  onPressed: _creatingTicket ? null : _createTicket,
                  label: Text(
                    _creatingTicket ? 'Membuat tiket…' : 'Buat tiket bantuan',
                  ),
                ),
                TextButton(
                  onPressed: _loadTickets,
                  child: const Text('Tiket saya'),
                ),
              ],
            ),
          ],
          QuickRepliesBar(
            quickReplies: replies,
            onSelectReply: _submit,
            enabled: enabled || _preview,
          ),
          ChatInputBar(
            controller: _input,
            enabled: enabled || _preview || (support && _api.hasSession),
            hintText: support
                ? 'Jelaskan kendala Anda…'
                : 'Ketik pesan untuk driver...',
            onSend: _submit,
          ),
        ],
      ),
    );
  }

  String? get _unavailableNotice {
    if (_preview) return null;
    if (!_api.hasSession) return 'Masuk untuk mengakses chat.';
    if ((widget.orderId ?? '').isEmpty) return 'Buka chat dari pesanan Anda.';
    if (_closed) return 'Chat hanya dapat dibaca.';
    if (_driverId == '') return 'Belum ada driver untuk pesanan ini.';
    if (_driverId == null || !_serverCanSend) return 'Menunggu chat pesanan…';
    return null;
  }
}
