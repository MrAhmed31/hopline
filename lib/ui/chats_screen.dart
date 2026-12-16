import 'package:material_ui/material_ui.dart';
import 'package:hopline/domain/peer.dart';
import 'package:hopline/domain/shared_location.dart';
import 'package:hopline/protocol/limits.dart';
import 'package:hopline/session/mesh_controller.dart';
import 'package:hopline/ui/chat_screen.dart';
import 'package:hopline/ui/theme.dart';

class ChatsScreen extends StatelessWidget {
  const ChatsScreen({super.key, required this.controller});

  final MeshController controller;

  @override
  Widget build(BuildContext context) {
    final direct = controller.peers.where((peer) => peer.direct).length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final list = _ChatIndex(controller: controller);
        if (!wide) {
          return Column(
            children: [
              _StatusStrip(direct: direct, peers: controller.peers.length),
              Expanded(child: list),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 220, child: _HopRail(controller: controller)),
            Expanded(child: list),
          ],
        );
      },
    );
  }
}

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({required this.direct, required this.peers});

  final int direct;
  final int peers;

  @override
  Widget build(BuildContext context) {
    final radios = direct == 1 ? '1 radio in range' : '$direct radios in range';
    return Container(
      width: double.infinity,
      color: HoplineColors.field,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        '$radios · $peers known',
        style: const TextStyle(color: HoplineColors.paper),
      ),
    );
  }
}

class _HopRail extends StatelessWidget {
  const _HopRail({required this.controller});

  final MeshController controller;

  @override
  Widget build(BuildContext context) {
    final stations = controller.peers.where((peer) => peer.direct).toList();
    return ColoredBox(
      color: HoplineColors.field,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Hop rail',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: HoplineColors.paper,
            ),
          ),
          const SizedBox(height: 12),
          if (stations.isEmpty)
            const Text(
              'No station in range.',
              style: TextStyle(color: HoplineColors.paper),
            ),
          for (final peer in stations) _Station(peer: peer),
        ],
      ),
    );
  }
}

class _Station extends StatelessWidget {
  const _Station({required this.peer});

  final PeerRecord peer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          const Icon(Icons.circle, size: 10, color: HoplineColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              peer.displayName,
              style: const TextStyle(color: HoplineColors.paper),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatIndex extends StatelessWidget {
  const _ChatIndex({required this.controller});

  final MeshController controller;

  @override
  Widget build(BuildContext context) {
    final rows = <_ChatRow>[
      _ChatRow(
        chatId: ProtocolLimits.broadcastChat,
        title: 'Broadcast',
        preview: _preview(ProtocolLimits.broadcastChat),
      ),
      for (final peer in controller.peers)
        _ChatRow(
          chatId: ProtocolLimits.dmChat(peer.deviceId),
          title: peer.displayName,
          preview: _preview(ProtocolLimits.dmChat(peer.deviceId)),
        ),
    ];
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final row = rows[index];
        return ListTile(
          key: Key('chat-${row.chatId}'),
          minTileHeight: 56,
          title: Text(row.title),
          subtitle: Text(row.preview, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ChatScreen(
                  controller: controller,
                  chatId: row.chatId,
                  title: row.title,
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _preview(String chatId) {
    final mine = controller.messages.where((message) => message.chatId == chatId);
    if (mine.isEmpty) {
      return chatId == ProtocolLimits.broadcastChat
          ? 'One note for everyone in the mesh.'
          : 'No messages yet.';
    }
    final last = mine.last;
    if (last.kind == 'image') {
      return 'Picture';
    }
    return SharedLocation.fromMessage(last.text) == null
        ? last.text
        : 'Shared location';
  }
}

class _ChatRow {
  const _ChatRow({
    required this.chatId,
    required this.title,
    required this.preview,
  });

  final String chatId;
  final String title;
  final String preview;
}
