import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/room_model.dart';
import '../../theme/app_theme.dart';
import '../../theme/home_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../components/move_board_sheet.dart' show roomDeletedText;
import 'create_room_screen.dart';

class RoomManagementScreen extends StatefulWidget {
  const RoomManagementScreen({super.key});

  @override
  State<RoomManagementScreen> createState() => _RoomManagementScreenState();
}

class _RoomManagementScreenState extends State<RoomManagementScreen> {
  String? _lastCreatedRoomId;

  Future<void> _navigateToCreateRoom(BuildContext context) async {
    final createdId = await Navigator.push<String?>(
      context,
      MaterialPageRoute(
        builder: (_) => const CreateRoomScreen(),
      ),
    );

    if (createdId != null && mounted) {
      setState(() {
        _lastCreatedRoomId = createdId;
      });
    }
  }

  Future<void> _confirmAndDeleteRoom(BuildContext context, MeshController c, RoomModel room) async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Room',
      // 1.3.0 (G1): the room's boards move to Favorites
      message: 'Are you sure you want to delete "${room.name}"? Its boards move to Favorites.',
      confirmLabel: 'Delete Room',
      isDangerous: true,
      icon: Icons.delete_outline_rounded,
      titleStyle: HomeTypography.subtitleStyle,
      messageStyle: HomeTypography.secondaryStyle,
      cancelStyle: HomeTypography.labelStyle.copyWith(color: HomeTypography.secondaryColor),
      confirmStyle: HomeTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      theme: HomeTypography.createScopedTheme(context),
    );

    if (confirmed == true) {
      final moved = await c.deleteRoom(room.id);
      if (_lastCreatedRoomId == room.id) {
        _lastCreatedRoomId = null;
      }
      if (context.mounted) {
        AppToast.show(
          context,
          message: roomDeletedText(room.name, moved),
          variant: AppToastVariant.success,
          messageStyle: HomeTypography.secondaryStyle,
          theme: HomeTypography.createScopedTheme(context),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    // Exclude Favorites permanently from deletable rooms list
    final createdRooms = c.rooms.where(
      (r) => r.id != 'room_favorites' && r.name.toLowerCase() != 'favorites',
    ).toList();

    final media = MediaQuery.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: HomeDimens.maxTextScaleFactor),
      ),
      child: Theme(
        data: HomeTypography.createScopedTheme(context),
        child: PopScope(
          canPop: true,
          onPopInvokedWithResult: (didPop, result) {
            // Will return _lastCreatedRoomId via Navigator.pop
          },
          child: Scaffold(
            backgroundColor: AppColors.comfortCream,
            appBar: AppBar(
              backgroundColor: AppColors.comfortCream,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back, color: AppColors.deepCharcoal),
                onPressed: () => Navigator.pop(context, _lastCreatedRoomId),
              ),
              title: const Text(
                'Room Management',
                style: HomeTypography.titleStyle,
              ),
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTheme.spaceLG),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Create Room Option
                    Card(
                      color: AppColors.pureWhite,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _navigateToCreateRoom(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: AppColors.softShield.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.add_rounded,
                                  color: AppColors.actionOrange,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Create Room',
                                      style: HomeTypography.bodyStyle,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Add a new room to your home setup',
                                      style: HomeTypography.secondaryStyle.copyWith(
                                        color: HomeTypography.secondaryColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.mediumGray,
                                size: 26,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // 2. Delete Room Section Header
                    const Text(
                      'Delete Room',
                      style: HomeTypography.subtitleStyle,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select a created room to remove it permanently.',
                      style: HomeTypography.secondaryStyle.copyWith(
                        color: HomeTypography.secondaryColor,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Delete Room List or Empty State
                    if (createdRooms.isEmpty)
                      Card(
                        color: AppColors.pureWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                          child: Center(
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.meeting_room_outlined,
                                  size: 38,
                                  color: Color(0xFFC0BAB0),
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'No created rooms yet',
                                  style: HomeTypography.bodyStyle,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Rooms you create will appear here and can be deleted.',
                                  style: HomeTypography.secondaryStyle.copyWith(
                                    color: HomeTypography.secondaryColor,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      Card(
                        color: AppColors.pureWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: createdRooms.length,
                          separatorBuilder: (context, index) => const Divider(
                            height: 1,
                            color: Color(0xFFEFE8DE),
                          ),
                          itemBuilder: (context, index) {
                            final room = createdRooms[index];
                            final deviceCount = c.getBoardCountForRoom(room.id);

                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF7F4EE),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.meeting_room_outlined,
                                  color: AppColors.deepCharcoal,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                room.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HomeTypography.bodyStyle,
                              ),
                              subtitle: Text(
                                '$deviceCount device${deviceCount == 1 ? '' : 's'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HomeTypography.captionStyle.copyWith(
                                  color: HomeTypography.secondaryColor,
                                ),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.dangerRed,
                                  size: 22,
                                ),
                                tooltip: 'Delete "${room.name}"',
                                onPressed: () => _confirmAndDeleteRoom(context, c, room),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
