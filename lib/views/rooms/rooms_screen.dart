import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/room_model.dart';
import '../../theme/app_theme.dart';
import 'add_room_dialog.dart';
import 'room_detail_screen.dart';

class RoomsScreen extends StatelessWidget {
  const RoomsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();

    return Scaffold(
      backgroundColor: AppColors.comfortCream,
      appBar: AppBar(
        backgroundColor: AppColors.comfortCream,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text(
              'Rooms',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.deepCharcoal,
              ),
            ),
            Text(
              'Manage your rooms',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.mediumGray,
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceLG, vertical: AppTheme.spaceMD),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columnCount = constraints.maxWidth >= 600 ? 3 : 2;
              return GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columnCount,
                  crossAxisSpacing: AppTheme.spaceMD,
                  mainAxisSpacing: AppTheme.spaceMD,
                  childAspectRatio: 0.95,
                ),
                itemCount: c.rooms.length + 1, // +1 for the Add Room tile
                itemBuilder: (context, i) {
                  if (i == c.rooms.length) {
                    return _buildAddRoomTile(context);
                  }
                  final room = c.rooms[i];
                  final boardCount = c.getBoardCountForRoom(room.id);
                  return _AnimatedRoomsGridCard(
                    room: room,
                    boardCount: boardCount,
                    index: i,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RoomDetailScreen(room: room),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAddRoomTile(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.softShield, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepCharcoal.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => AddRoomDialog.show(context),
        borderRadius: BorderRadius.circular(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(
                Icons.add_circle_outline,
                size: 36,
                color: AppColors.actionOrange,
              ),
              SizedBox(height: AppTheme.spaceSM),
              Text(
                'Add Room',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.deepCharcoal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimatedRoomsGridCard extends StatefulWidget {
  final RoomModel room;
  final int boardCount;
  final int index;
  final VoidCallback onTap;

  const _AnimatedRoomsGridCard({
    required this.room,
    required this.boardCount,
    required this.index,
    required this.onTap,
  });

  @override
  State<_AnimatedRoomsGridCard> createState() => _AnimatedRoomsGridCardState();
}

class _AnimatedRoomsGridCardState extends State<_AnimatedRoomsGridCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _pressController;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );
  }

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;

    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 250 + (widget.index * 40)),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Transform.scale(
          scale: 0.90 + (0.10 * value),
          child: Opacity(
            opacity: value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
      child: Card(
        color: AppColors.pureWhite,
        clipBehavior: Clip.antiAlias,
        elevation: 2,
        shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: InkWell(
          onTapDown: (_) {
            _pressController.forward();
          },
          onTapUp: (_) {
            _pressController.reverse();
            widget.onTap();
          },
          onTapCancel: () {
            _pressController.reverse();
          },
          child: ScaleTransition(
            scale: Tween<double>(begin: 1.0, end: 0.96).animate(
              CurvedAnimation(parent: _pressController, curve: Curves.easeInOut),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Hero Room Image
                Hero(
                  tag: 'room_img_${room.id}',
                  child: _buildRoomImageContent(room),
                ),

                // Bottom Gradient Overlay for readability
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.2),
                          Colors.black.withValues(alpha: 0.75),
                        ],
                        stops: const [0.4, 0.65, 1.0],
                      ),
                    ),
                  ),
                ),

                // White Text sitting inside Gradient
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          shadows: [
                            Shadow(blurRadius: 4, color: Colors.black45, offset: Offset(0, 1)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.boardCount} boards',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.85),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoomImageContent(RoomModel room) {
    if (room.imagePath != null && room.imagePath!.isNotEmpty) {
      if (room.imagePath!.startsWith('http')) {
        return Image.network(
          room.imagePath!,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildPlaceholderContent(),
        );
      } else {
        final file = File(room.imagePath!);
        if (file.existsSync()) {
          return Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _buildPlaceholderContent(),
          );
        }
      }
    }
    return _buildPlaceholderContent();
  }

  Widget _buildPlaceholderContent() {
    return Container(
      color: AppColors.softShield,
      child: const Center(
        child: Icon(Icons.meeting_room_outlined, size: 44, color: AppColors.actionOrange),
      ),
    );
  }
}
