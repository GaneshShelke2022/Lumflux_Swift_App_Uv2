import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/home_styles.dart';
import '../../widgets/app_toast.dart';

class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key});

  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  final _nameController = TextEditingController();
  String? _errorText;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Please enter a room name');
      return;
    }

    if (trimmed.toLowerCase() == 'favorites') {
      setState(() => _errorText = '"Favorites" is reserved as the default room');
      return;
    }

    final c = context.read<MeshController>();
    final duplicate = c.rooms.any(
      (r) => r.name.trim().toLowerCase() == trimmed.toLowerCase(),
    );
    if (duplicate) {
      setState(() => _errorText = 'A room with this name already exists');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final newRoom = await c.addRoom(name: trimmed);
      if (!mounted) return;

      AppToast.show(
        context,
        message: 'Room "$trimmed" created successfully',
        variant: AppToastVariant.success,
        messageStyle: HomeTypography.secondaryStyle,
        theme: HomeTypography.createScopedTheme(context),
      );
      Navigator.pop(context, newRoom.id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.show(
        context,
        message: 'Failed to create room: $e',
        variant: AppToastVariant.error,
        messageStyle: HomeTypography.secondaryStyle,
        theme: HomeTypography.createScopedTheme(context),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: HomeDimens.maxTextScaleFactor),
      ),
      child: Theme(
        data: HomeTypography.createScopedTheme(context),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: AppColors.deepCharcoal),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Text(
              'Create Room',
              style: HomeTypography.titleStyle,
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    color: AppColors.pureWhite,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppTheme.spaceLG),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Room Details',
                            style: HomeTypography.subtitleStyle,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Enter a unique name for your new room (e.g. Living Room, Bedroom).',
                            style: HomeTypography.secondaryStyle.copyWith(
                              color: HomeTypography.secondaryColor,
                            ),
                          ),
                          const SizedBox(height: 20),
                          TextField(
                            controller: _nameController,
                            autofocus: true,
                            style: HomeTypography.bodyStyle,
                            decoration: InputDecoration(
                              labelText: 'Room Name',
                              labelStyle: HomeTypography.secondaryStyle.copyWith(
                                color: HomeTypography.secondaryColor,
                              ),
                              hintText: 'e.g. Living Room',
                              hintStyle: HomeTypography.captionStyle.copyWith(
                                color: HomeTypography.secondaryColor,
                              ),
                              errorText: _errorText,
                              errorStyle: HomeTypography.captionStyle.copyWith(
                                color: AppColors.dangerRed,
                              ),
                              filled: true,
                              fillColor: const Color(0xFFFBF9F5),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: AppColors.actionOrange, width: 2),
                              ),
                            ),
                            onChanged: (_) {
                              if (_errorText != null) {
                                setState(() => _errorText = null);
                              }
                            },
                            onSubmitted: (_) => _handleSave(),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              onPressed: _isSaving ? null : _handleSave,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.actionOrange,
                                foregroundColor: AppColors.pureWhite,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: _isSaving
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      'Save',
                                      style: HomeTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                                    ),
                            ),
                          ),
                        ],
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
