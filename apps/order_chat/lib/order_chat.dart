import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

const _limit = 12 * 1024 * 1024;
const _purple = Color(0xff6b48fc);
const _formats = ['jpg', 'jpeg', 'png', 'webp', 'mp4', 'mov', 'pdf', 'm4a'];

class OrderChat {
  final String orderId;
  final String Function(String) resolve;
  final Future<String?> Function() token;
  final http.Client? client;
  const OrderChat(this.orderId, this.resolve, this.token, {this.client});

  Uri _endpoint(String path) =>
      Uri.parse(resolve('/v1/orders/${Uri.encodeComponent(orderId)}/$path'));

  Future<http.Response> _request(http.BaseRequest request) async {
    final jwt = await token();
    if (jwt == null || jwt.isEmpty)
      throw const FormatException('Silakan masuk kembali.');
    request.headers['Authorization'] = 'Bearer $jwt';
    request.followRedirects = false;
    final connection = client ?? http.Client();
    try {
      final stream = await connection
          .send(request)
          .timeout(const Duration(seconds: 90));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode == 413)
        throw const FormatException('Ukuran file maksimal 12 MB.');
      if (response.statusCode == 415)
        throw const FormatException('Format file tidak didukung.');
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const FormatException(
          'Lampiran tidak tersedia. Periksa koneksi atau akses pesanan.',
        );
      }
      return response;
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<Map<String, dynamic>> send(
    Stream<List<int>> bytes,
    int size,
    String name, {
    int? seconds,
  }) async {
    if (size > _limit)
      throw const FormatException('Ukuran file maksimal 12 MB.');
    final req = http.MultipartRequest('POST', _endpoint('messages'));
    if (seconds != null) req.fields['voice_seconds'] = seconds.toString();
    req.files.add(http.MultipartFile('file', bytes, size, filename: name));
    final res = await _request(req);
    return jsonDecode(utf8.decode(res.bodyBytes))['message']
        as Map<String, dynamic>;
  }

  Future<File> download(String id, String ext) async {
    if (!_formats.contains(ext) || !RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw const FormatException('Lampiran tidak valid.');
    }
    final res = await _request(
      http.Request('GET', _endpoint('attachments/$id')),
    );
    if (res.bodyBytes.isEmpty || res.bodyBytes.length > _limit)
      throw const FormatException('Ukuran file tidak valid.');
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/$id.$ext')
        .writeAsBytes(res.bodyBytes, flush: true);
  }
}

void _notice(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error is FormatException
            ? error.message
            : 'Gagal memproses lampiran. Coba lagi.',
      ),
    ),
  );
}

enum _Source { camera, image, video, pdf }

class ChatTools extends StatefulWidget {
  final OrderChat chat;
  final ValueChanged<Map<String, dynamic>> onSent;
  final ImagePicker? camera;
  const ChatTools({
    super.key,
    required this.chat,
    required this.onSent,
    this.camera,
  });
  @override
  State<ChatTools> createState() => _ChatToolsState();
}

class _ChatToolsState extends State<ChatTools> {
  bool busy = false;
  bool uploading = false;

  Future<void> _choose(bool voice) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    busy = true;
    File? recording;
    try {
      final chat = widget.chat;
      Map<String, dynamic> sent;
      if (voice) {
        final result = await showModalBottomSheet<(File, int)>(
          context: context,
          isDismissible: false,
          enableDrag: false,
          builder: (_) => const _RecorderSheet(),
        );
        if (result == null) return;
        recording = result.$1;
        if (!mounted) return;
        setState(() => uploading = true);
        sent = await chat.send(
          recording.openRead(),
          await recording.length(),
          'voice.m4a',
          seconds: result.$2,
        );
      } else {
        final type = await showModalBottomSheet<_Source>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (sheet) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in const [
                    (_Source.camera, Icons.photo_camera_outlined, 'Kamera'),
                    (_Source.image, Icons.photo_outlined, 'Foto'),
                    (_Source.video, Icons.videocam_outlined, 'Video'),
                    (_Source.pdf, Icons.description_outlined, 'Dokumen PDF'),
                  ])
                    ListTile(
                      leading: Icon(entry.$2, color: _purple),
                      title: Text(entry.$3),
                      onTap: () => Navigator.pop(sheet, entry.$1),
                    ),
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Maksimal 12 MB per file'),
                  ),
                ],
              ),
            ),
          ),
        );
        if (type == null || !mounted || chat.orderId != widget.chat.orderId)
          return;
        final String name;
        final int size;
        final Stream<List<int>> Function() open;
        Uint8List? preview;
        if (type == _Source.camera) {
          final XFile? photo;
          try {
            photo = await (widget.camera ?? ImagePicker()).pickImage(
              source: ImageSource.camera,
              maxWidth: 2048,
              maxHeight: 2048,
              imageQuality: 85,
              requestFullMetadata: false,
            );
          } on PlatformException catch (e) {
            throw FormatException(
              e.code == 'camera_access_denied' ||
                      e.code == 'camera_access_restricted'
                  ? 'Izinkan akses kamera di pengaturan aplikasi.'
                  : 'Kamera tidak dapat dibuka. Coba lagi.',
            );
          }
          if (photo == null || !mounted) return;
          name = photo.name;
          size = await photo.length();
          if (size <= _limit) preview = await photo.readAsBytes();
          open = photo.openRead;
        } else {
          final picked = await FilePicker.pickFile(
            type: switch (type) {
              _Source.image => FileType.image,
              _Source.video => FileType.video,
              _ => FileType.custom,
            },
            allowedExtensions: type == _Source.pdf ? ['pdf'] : null,
          );
          if (picked == null || !mounted) return;
          name = picked.name;
          size = await picked.length();
          open = () => picked.readAsByteStream();
        }
        if (!mounted || chat.orderId != widget.chat.orderId) return;
        if (!_formats.contains(name.split('.').last.toLowerCase())) {
          throw const FormatException(
            'Gunakan JPG, PNG, WebP, MP4, MOV, atau PDF.',
          );
        }

        if (size > _limit)
          throw const FormatException('Ukuran file maksimal 12 MB.');
        final image = preview;
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(image == null ? 'Kirim lampiran?' : 'Kirim foto?'),
            scrollable: true,
            content: image != null
                ? Image.memory(
                    image,
                    height: 240,
                    cacheWidth: 720,
                    fit: BoxFit.contain,
                  )
                : Text('${name}\n${(size / 1024).ceil()} KB'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Kirim'),
              ),
            ],
          ),
        );
        if (ok != true || !mounted || chat.orderId != widget.chat.orderId)
          return;
        setState(() => uploading = true);
        sent = await chat.send(open(), size, name);
      }
      if (mounted && chat.orderId == widget.chat.orderId) widget.onSent(sent);
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      busy = false;
      if (mounted && uploading) setState(() => uploading = false);
      if (recording != null) {
        try {
          await recording.delete();
        } on FileSystemException {
          /* Already removed. */
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => uploading
      ? const Padding(
          padding: EdgeInsets.all(10),
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        )
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Tambah lampiran',
              onPressed: () => _choose(false),
              icon: const Icon(Icons.add_circle_outline, color: _purple),
            ),
            IconButton(
              tooltip: 'Rekam pesan suara',
              onPressed: () => _choose(true),
              icon: const Icon(Icons.mic_none_rounded, color: _purple),
            ),
          ],
        );
}

class _RecorderSheet extends StatefulWidget {
  const _RecorderSheet();
  @override
  State<_RecorderSheet> createState() => _RecorderSheetState();
}

class _RecorderSheetState extends State<_RecorderSheet>
    with WidgetsBindingObserver {
  final recorder = AudioRecorder();
  Timer? timer;
  int seconds = 0;
  bool recording = false, finishing = false;
  String? path, error;
  bool keep = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    try {
      final allowed = await recorder.hasPermission();
      if (!mounted) return;
      if (!allowed) {
        setState(() => error = 'Izinkan akses mikrofon untuk merekam.');
        return;
      }
      final dir = await getTemporaryDirectory();
      if (!mounted) return;
      path = '${dir.path}/vn-${DateTime.now().microsecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path!,
      );
      if (!mounted) return;
      setState(() => recording = true);
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        setState(() => seconds = t.tick.clamp(1, 120));
        if (seconds >= 120) _stop(false);
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Mikrofon tidak tersedia.');
    }
  }

  Future<void> _stop(bool send) async {
    if (finishing) return;
    finishing = true;
    timer?.cancel();
    try {
      if (recording) {
        final saved = await recorder.stop();
        if (saved == null) throw StateError('Recording missing');
        path = saved;
        recording = false;
      }
      if (!mounted) return;
      if (send) {
        keep = true;
        Navigator.pop(context, (File(path!), seconds));
      } else {
        setState(() => finishing = false);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Rekaman gagal disimpan.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && recording) _stop(false);
  }

  Future<void> _release() async {
    try {
      if (recording) await recorder.cancel();
    } finally {
      await recorder.dispose();
      if (!keep && path != null) {
        try {
          await File(path!).delete();
        } on FileSystemException {
          /* Cancel already removed it. */
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.mic, color: recording ? Colors.red : _purple),
          Text(
            error ??
                (recording
                    ? 'Merekam pesan suara'
                    : path == null
                    ? 'Menyiapkan mikrofon…'
                    : 'Rekaman selesai'),
          ),
          if (error == null)
            Text(
              '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')} / 02:00',
            ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal'),
              ),
              FilledButton.icon(
                onPressed: seconds > 0 && error == null && !finishing
                    ? () => _stop(true)
                    : null,
                icon: const Icon(Icons.send),
                label: const Text('Kirim'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class AttachmentBubble extends StatefulWidget {
  final OrderChat chat;
  final String messageId, text;
  final Color color;
  const AttachmentBubble({
    super.key,
    required this.chat,
    required this.messageId,
    required this.text,
    required this.color,
  });

  static bool matches(String text) =>
      text.startsWith('Lampiran: ') || text.startsWith('Pesan suara: ');
  @override
  State<AttachmentBubble> createState() => _AttachmentBubbleState();
}

class _AttachmentBubbleState extends State<AttachmentBubble> {
  static AudioPlayer? active;
  AudioPlayer? player;
  File? file;
  bool busy = false;
  bool playing = false;
  bool paused = false;
  bool get voice => widget.text.startsWith('Pesan suara: ');
  String get ext => voice ? 'm4a' : widget.text.split('.').last.toLowerCase();
  bool get photo => const ['jpg', 'jpeg', 'webp', 'png'].contains(ext);

  Future<void> _open() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (file == null || !await file!.exists()) {
        file = await widget.chat.download(widget.messageId, ext);
      }
      if (!mounted) return;
      if (voice) {
        if (player == null) {
          player = AudioPlayer();
          player!.onPlayerStateChanged.listen((s) {
            if (mounted)
              setState(() {
                playing = s == PlayerState.playing;
                paused = s == PlayerState.paused;
              });
          });
        }
        if (playing) {
          await player!.pause();
        } else {
          if (active != player) await active?.pause();
          if (!mounted) return;
          active = player;
          if (paused) {
            await player!.resume();
          } else {
            await player!.play(DeviceFileSource(file!.path));
          }
        }
      } else if (photo) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => Dialog(
            child: Stack(
              children: [
                InteractiveViewer(
                  child: Image.file(
                    file!,
                    cacheWidth: 1440,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Text('Foto tidak dapat dibuka.'),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filled(
                    onPressed: () => Navigator.pop(dialog),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final result = await OpenFilex.open(file!.path);
        if (result.type != ResultType.done)
          throw const FormatException(
            'Tidak ada aplikasi yang dapat membuka file ini.',
          );
      }
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    if (active == player) active = null;
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = voice
        ? (playing ? Icons.pause_circle : Icons.play_circle)
        : photo
        ? Icons.photo
        : ext == 'pdf'
        ? Icons.picture_as_pdf
        : Icons.movie;
    return InkWell(
      onTap: busy ? null : _open,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy
                ? SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: widget.color,
                    ),
                  )
                : Icon(icon, size: 28, color: widget.color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                widget.text.replaceFirst('Lampiran: ', ''),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.color,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
