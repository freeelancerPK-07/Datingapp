import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/services/api_service.dart';

class ProfileNetworkImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  const ProfileNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final child = url.isEmpty
        ? Container(
            width: width,
            height: height,
            color: const Color(0xFFF1F5F9),
            child: const Icon(Icons.person_outline_rounded, size: 42, color: Color(0xFF94A3B8)),
          )
        : Image.network(
            url,
            width: width,
            height: height,
            fit: fit,
            frameBuilder: (context, imgChild, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded) return imgChild;
              return AnimatedOpacity(
                opacity: frame == null ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
                child: imgChild,
              );
            },
            loadingBuilder: (context, imgChild, progress) {
              if (progress == null) return imgChild;
              return Container(
                width: width,
                height: height,
                color: const Color(0xFFF1F5F9),
                child: const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2, color: LinkUpTheme.primaryTeal),
                  ),
                ),
              );
            },
            errorBuilder: (context, error, stackTrace) {
              debugPrint('[ProfileNetworkImage] Failed to load URL: $url | Error: $error');
              return Container(
                width: width,
                height: height,
                color: const Color(0xFFF1F5F9),
                child: const Icon(Icons.broken_image_outlined, size: 36, color: Color(0xFF94A3B8)),
              );
            },
          );

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }
}

class ProfileSkeletonLoader extends StatefulWidget {
  const ProfileSkeletonLoader({super.key});

  @override
  State<ProfileSkeletonLoader> createState() => _ProfileSkeletonLoaderState();
}

class _ProfileSkeletonLoaderState extends State<ProfileSkeletonLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final color = Color.lerp(
          const Color(0xFFE2E8F0),
          const Color(0xFFF1F5F9),
          _controller.value,
        )!;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              height: 340,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(24)),
            ),
            const SizedBox(height: 16),
            Container(
              height: 24,
              width: 180,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
            ),
            const SizedBox(height: 12),
            Container(
              height: 80,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
            ),
            const SizedBox(height: 12),
            Container(
              height: 120,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
            ),
          ],
        );
      },
    );
  }
}

class ProfilePhotoGalleryViewer extends StatefulWidget {
  final List<String> photos;
  final int initialIndex;

  const ProfilePhotoGalleryViewer({
    super.key,
    required this.photos,
    this.initialIndex = 0,
  });

  @override
  State<ProfilePhotoGalleryViewer> createState() => _ProfilePhotoGalleryViewerState();
}

class _ProfilePhotoGalleryViewerState extends State<ProfilePhotoGalleryViewer> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.photos.isEmpty ? 0 : widget.photos.length - 1);
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          '${_index + 1} / ${widget.photos.length}',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.photos.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => InteractiveViewer(
          minScale: 1.0,
          maxScale: 4.0,
          child: Center(
            child: ProfileNetworkImage(
              url: widget.photos[i],
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

class ReportBlockHelper {
  static const List<Map<String, String>> reportReasons = [
    {'value': 'FAKE_PROFILE', 'label': 'Fake profile or impersonation'},
    {'value': 'INAPPROPRIATE_PHOTOS', 'label': 'Inappropriate photos'},
    {'value': 'HARASSMENT', 'label': 'Harassment or abusive behavior'},
    {'value': 'UNDERAGE', 'label': 'User appears under 18'},
    {'value': 'OFF_PLATFORM_CONTACT', 'label': 'Sharing phone, UPI, or social handle'},
    {'value': 'SPAM', 'label': 'Spam or scam'},
    {'value': 'OTHER', 'label': 'Other safety concern'},
  ];

  static Future<void> showReportSheet(
    BuildContext context, {
    required String targetUserId,
    required String targetName,
    String contextType = 'PROFILE',
    String? callId,
  }) async {
    String selectedReason = reportReasons.first['value']!;
    final noteController = TextEditingController();
    bool isSubmitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Report $targetName',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: LinkUpTheme.darkSlate,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Select a reason. Our safety team reviews every report.',
                  style: GoogleFonts.plusJakartaSans(fontSize: 13, color: const Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                ...reportReasons.map((r) {
                  final selected = selectedReason == r['value'];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: selected ? LinkUpTheme.primaryTeal : const Color(0xFF94A3B8),
                    ),
                    title: Text(
                      r['label']!,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    onTap: () => setModalState(() => selectedReason = r['value']!),
                  );
                }),
                const SizedBox(height: 10),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: InputDecoration(
                    hintText: 'Optional note for reviewers',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          setModalState(() => isSubmitting = true);
                          final res = await ApiService.instance.reportUser(
                            targetUserId: targetUserId,
                            reason: selectedReason,
                            note: noteController.text.trim(),
                            context: contextType,
                            callId: callId,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res['success'] == true
                                      ? 'Report submitted. Thank you for helping keep LinkUp safe.'
                                      : (res['error']?.toString() ?? 'Could not submit report.'),
                                ),
                                backgroundColor: res['success'] == true
                                    ? LinkUpTheme.primaryTeal
                                    : const Color(0xFFDC2626),
                              ),
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    isSubmitting ? 'Submitting...' : 'Submit Report',
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> confirmBlock(
    BuildContext context, {
    required String targetUserId,
    required String targetName,
    VoidCallback? onBlocked,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Block $targetName?',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
        ),
        content: Text(
          'You will no longer see each other or be able to send or receive call invites.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Block'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final res = await ApiService.instance.blockUser(targetUserId);
    if (!context.mounted) return;
    if (res['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$targetName has been blocked.'),
          backgroundColor: const Color(0xFF1E293B),
        ),
      );
      onBlocked?.call();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['error']?.toString() ?? 'Could not block user.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }
}
