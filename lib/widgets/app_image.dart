import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Centralized image widget supporting both remote Network URLs and local File paths
/// from Camera/Gallery uploads, with graceful fallback for empty or broken images.
class AppImage extends StatelessWidget {
  final String? path;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;

  const AppImage({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    final imagePath = path?.trim() ?? '';
    Widget imageWidget;

    if (imagePath.isEmpty) {
      imageWidget = _buildFallback();
    } else if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      imageWidget = CachedNetworkImage(
        imageUrl: imagePath,
        width: width,
        height: height,
        fit: fit,
        fadeInDuration: const Duration(milliseconds: 180),
        placeholder: (context, url) =>
            placeholder ??
            Container(
              width: width,
              height: height,
              color: const Color(0xFFF3F4F6),
            ),
        errorWidget: (context, url, error) =>
            errorWidget ?? _buildFallback(),
      );
    } else {
      // Local file path from Camera or Gallery
      final file = File(imagePath);
      if (file.existsSync() || imagePath.contains(Platform.pathSeparator) || imagePath.startsWith('/')) {
        imageWidget = Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (context, error, stackTrace) =>
              errorWidget ?? _buildFallback(),
        );
      } else {
        imageWidget = _buildFallback();
      }
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: imageWidget,
      );
    }
    return imageWidget;
  }

  Widget _buildFallback() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFFE5E7EB),
      child: Center(
        child: Icon(
          Icons.person_rounded,
          size: width != null ? (width! * 0.45).clamp(16.0, 48.0) : 24,
          color: const Color(0xFF9CA3AF),
        ),
      ),
    );
  }
}

/// Helper to get ImageProvider for CircleAvatar or DecorationImage
ImageProvider? getAppImageProvider(String? path) {
  final imagePath = path?.trim() ?? '';
  if (imagePath.isEmpty) return null;
  if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
    return CachedNetworkImageProvider(imagePath);
  }
  return FileImage(File(imagePath));
}

/// Service for real Camera and Gallery image capture
class AppImagePickerService {
  static final ImagePicker _picker = ImagePicker();

  /// Captures a live photo using the device camera
  static Future<String?> pickFromCamera({
    int imageQuality = 78,
    double maxWidth = 1080,
    double maxHeight = 1440,
  }) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: imageQuality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
      return file?.path;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error picking from camera: $e');
      }
      return null;
    }
  }

  /// Selects a photo from the device photo gallery / camera roll
  static Future<String?> pickFromGallery({
    int imageQuality = 78,
    double maxWidth = 1080,
    double maxHeight = 1440,
  }) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: imageQuality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
      return file?.path;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error picking from gallery: $e');
      }
      return null;
    }
  }
}
