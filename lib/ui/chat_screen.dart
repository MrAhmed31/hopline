import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:hopline/domain/chat_message.dart';
import 'package:hopline/domain/shared_location.dart';
import 'package:hopline/radio/location_platform.dart';
import 'package:hopline/radio/mesh_platform.dart';
import 'package:hopline/session/mesh_controller.dart';
import 'package:hopline/ui/hop_entrance.dart';
import 'package:hopline/ui/image_view_screen.dart';
import 'package:hopline/ui/location_screen.dart';
import 'package:hopline/ui/safety_sheet.dart';
import 'package:hopline/ui/theme.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    required this.chatId,
    required this.title,
  });

  final MeshController controller;
  final String chatId;
  final String title;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  String? _error;
  bool _gettingLocation = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    if (source == ImageSource.camera) {
      final camera = await Permission.camera.request();
      if (!camera.isGranted && !camera.isLimited) {
        if (mounted) {
          setState(
            () => _error = 'Camera permission is needed to take a photo.',
          );
        }
        return;
      }
    } else {
      final sdk = await MeshPlatform.sdkInt();
      if (sdk > 0 && sdk < 33) {
        await Permission.storage.request();
      }
    }
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 80,
    );
    if (picked == null || !mounted) {
      return;
    }
    final bytes = await picked.readAsBytes();
    final error = await widget.controller.sendImage(widget.chatId, bytes);
    if (!mounted) {
      return;
    }
    setState(() => _error = error);
  }

  Future<void> _send() async {
    final error = await widget.controller.sendText(widget.chatId, _text.text);
    if (!mounted) {
      return;
    }
    setState(() => _error = error);
    if (error == null) {
      _text.clear();
    }
  }

  Future<void> _shareLocation() async {
    setState(() => _gettingLocation = true);
    try {
      final location = await LocationPlatform.currentLocation();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      setState(() => _gettingLocation = false);
      final share = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Share location with ${widget.title}?'),
          content: Text(
            '${location.coordinates}\n\nSend this point once in the chat.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Share location'),
            ),
          ],
        ),
      );
      if (share != true || !mounted) return;
      final error = await widget.controller.sendText(
        widget.chatId,
        location.message,
      );
      if (mounted) setState(() => _error = error);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _error = error.message ?? 'GPS is unavailable.');
      }
    } on StateError {
      if (mounted) {
        setState(() => _error = 'GPS closed before returning a location.');
      }
    } finally {
      if (mounted) setState(() => _gettingLocation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.chatId.startsWith('dm:') && LocationPlatform.isSupported)
            IconButton(
              tooltip: 'Share location',
              onPressed: _gettingLocation ? null : _shareLocation,
              icon: _gettingLocation
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.location_on_outlined),
            ),
          if (widget.chatId.startsWith('dm:'))
            IconButton(
              tooltip: 'Safety number',
              onPressed: () => showSafetyNumber(
                context,
                widget.controller.safetyNumberFor(widget.chatId.substring(3)),
              ),
              icon: const Icon(Icons.verified_user_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final messages = widget.controller.messages
                .where((message) => message.chatId == widget.chatId)
                .toList();
            return Column(
              children: [
                Expanded(
                  child: messages.isEmpty
                      ? const Center(child: Text('Nothing on this hop yet.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            return _Bubble(message: messages[index]);
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: 'Photo library',
                        onPressed: () => _pick(ImageSource.gallery),
                        icon: const Icon(Icons.photo_outlined),
                      ),
                      IconButton(
                        tooltip: 'Camera',
                        onPressed: () => _pick(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('chat-input'),
                          controller: _text,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            hintText: 'Write a note',
                            errorText: _error,
                          ),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        key: const Key('chat-send'),
                        onPressed: _send,
                        icon: const Icon(Icons.send),
                        tooltip: 'Send',
                        style: IconButton.styleFrom(
                          backgroundColor: HoplineColors.amber,
                          foregroundColor: HoplineColors.ink,
                          minimumSize: const Size(48, 48),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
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
    if (message.kind == 'image') {
      return _ImageBubble(message: message);
    }
    final location = SharedLocation.fromMessage(message.text);
    final mine = message.direction == 'out';
    final scheme = Theme.of(context).colorScheme;
    final status = switch (message.status) {
      'pending' => 'Pending',
      'delivered' => 'Delivered',
      'sent' => 'Sent',
      'failed' => 'Failed',
      'undecryptable' => 'Unreadable',
      _ =>
        message.direction == 'in' && message.hopCount > 0
            ? '${message.hopCount} hops'
            : '',
    };
    return HopEntrance(
      incoming: !mine,
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            color: mine ? HoplineColors.field : scheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (location == null)
                    Text(
                      message.text,
                      style: TextStyle(
                        color: mine ? HoplineColors.paper : scheme.onSurface,
                      ),
                    )
                  else
                    TextButton.icon(
                      style: mine
                          ? TextButton.styleFrom(
                              foregroundColor: HoplineColors.paper,
                            )
                          : null,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => LocationScreen(destination: location),
                        ),
                      ),
                      icon: const Icon(Icons.location_on_outlined),
                      label: const Text('View location'),
                    ),
                  if (status.isNotEmpty)
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 12,
                        color: mine
                            ? HoplineColors.amber
                            : scheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageBubble extends StatelessWidget {
  const _ImageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final mine = message.direction == 'out';
    final bytes = message.imageBytes;
    final total = message.chunkTotal;
    final progress = total == 0 ? null : message.chunkDone / total;
    final busy = message.status == 'pending' || message.status == 'sent';
    final label = switch (message.status) {
      'pending' => 'Pending',
      'sent' => 'Sent',
      'delivered' => 'Delivered',
      'failed' => 'Failed',
      'received' =>
        message.hopCount > 0 ? '${message.hopCount} hops' : 'Received',
      _ => message.status,
    };
    return HopEntrance(
      incoming: !mine,
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onTap: bytes == null
              ? null
              : () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ImageViewScreen(
                        bytes: bytes,
                        title: mine ? 'Sent picture' : 'Picture',
                      ),
                    ),
                  );
                },
          child: Card(
            color: mine
                ? HoplineColors.field
                : Theme.of(context).colorScheme.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 200,
              height: 168,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bytes != null)
                    Image.memory(bytes, fit: BoxFit.cover)
                  else
                    const Center(child: Text('Picture')),
                  if (busy)
                    Center(
                      child: CircularProgressIndicator(
                        value: progress != null && progress < 1
                            ? progress
                            : null,
                      ),
                    ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: mine ? HoplineColors.amber : HoplineColors.ink,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
