import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/typography.dart';

/// Full-screen view of ONE photo (pinch to zoom) with a visible Delete button
/// under it, so deleting never depends on discovering a long-press.
///
/// Used by Profile > Photos and Saved photos. [onDelete] owns the confirm
/// dialog and the repository call and returns true only when the photo is
/// really gone; on true this screen closes itself, otherwise it stays open.
class PhotoPreviewScreen extends StatefulWidget {
  const PhotoPreviewScreen({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.onDelete,
  });

  final String imageUrl;
  final String title;
  final Future<bool> Function() onDelete;

  @override
  State<PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<PhotoPreviewScreen> {
  bool _busy = false;

  Future<void> _onDeletePressed() async {
    if (_busy) return;
    setState(() => _busy = true);
    final deleted = await widget.onDelete();
    if (!mounted) return;
    if (deleted) {
      // Remove THIS route, not whatever is on top (a sheet may have been pushed
      // while the delete ran).
      final route = ModalRoute.of(context);
      if (route != null) Navigator.of(context).removeRoute(route);
      return;
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.title, style: AppTypography.h3),
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: Image.network(
                  widget.imageUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const Center(
                          child: CircularProgressIndicator(
                              color: AppColors.accent)),
                  errorBuilder: (context, error, stack) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined,
                          size: 48, color: AppColors.textSecondary),
                      const SizedBox(height: 8),
                      Text('Couldn\'t load this photo',
                          style: AppTypography.body.copyWith(
                              fontSize: 13, color: AppColors.textDim)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              child: TextButton.icon(
                key: const Key('photo_preview_delete'),
                onPressed: _busy ? null : _onDeletePressed,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.red))
                    : const Icon(Icons.delete_outline,
                        size: 18, color: AppColors.red),
                label: Text(_busy ? 'Deleting…' : 'Delete photo',
                    style: AppTypography.body.copyWith(
                        fontWeight: FontWeight.w800, color: AppColors.red)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
