import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../components/icon_badge.dart';
import 'room_detail_screen.dart';
import '../../widgets/feedback_modal.dart';

class AddRoomDialog extends StatefulWidget {
  const AddRoomDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const AddRoomDialog(),
    );
  }

  @override
  State<AddRoomDialog> createState() => _AddRoomDialogState();
}

class _AddRoomDialogState extends State<AddRoomDialog> {
  final _nameController = TextEditingController();
  final _picker = ImagePicker();
  String? _selectedImagePath;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _onSave() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorText = 'Please enter a room name';
      });
      return;
    }

    try {
      final c = context.read<MeshController>();
      final newRoom = await c.addRoom(
        name: name,
        imagePath: _selectedImagePath,
      );

      if (!mounted) return;
      Navigator.pop(context); // Close modal dialog

      await showFeedbackModal(
        context,
        variant: FeedbackVariant.success,
        heading: 'Room Created!',
        message: 'Room "$name" created successfully.',
        primaryButtonText: 'Open Room',
      );

      // Sequentially navigate into the newly created room's detail page
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RoomDetailScreen(room: newRoom),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      await showFeedbackModal(
        context,
        variant: FeedbackVariant.error,
        heading: 'Creation Failed',
        message: 'Failed to create room. Please try again.',
        primaryButtonText: 'Close',
        secondaryButtonText: 'Retry',
        onSecondaryPressed: _onSave,
      );
    }
  }

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (image != null) {
        setState(() {
          _selectedImagePath = image.path;
        });
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Room',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.deepCharcoal,
              ),
            ),
            const SizedBox(height: 16),

            // Image Preview Container
            Container(
              height: 150,
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.softShield.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFEFE8DE)),
                image: (_selectedImagePath != null && File(_selectedImagePath!).existsSync())
                    ? DecorationImage(
                        image: FileImage(File(_selectedImagePath!)),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child: _selectedImagePath == null
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconBadge(icon: Icons.image_outlined, size: 40, iconSize: 20),
                          SizedBox(height: 8),
                          Text(
                            'No room image selected',
                            style: TextStyle(
                              color: AppColors.mediumGray,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 16),

            // Room Name TextField
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: 'Room name',
                labelStyle: const TextStyle(color: AppColors.mediumGray, fontSize: 14),
                errorText: _errorText,
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.actionOrange, width: 2),
                ),
                enabledBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: Color(0xFFEFE8DE)),
                ),
              ),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
            const SizedBox(height: 16),

            // Select Image Button
            InkWell(
              onTap: _pickImage,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.collections_outlined, color: AppColors.actionOrange, size: 20), // Orange icon for the select image action
                    SizedBox(width: 8),
                    Text(
                      'Select image',
                      style: TextStyle(
                        color: AppColors.actionOrange, // Orange text for the select image action 
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Action Buttons (Cancel / Save)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.mediumGray),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: _onSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.actionOrange, // Orange background for the save button
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
