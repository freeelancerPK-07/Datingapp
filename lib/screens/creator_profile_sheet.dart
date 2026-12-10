import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/creator_detail_screen.dart';
import 'package:version1/screens/recharge_packages_sheet.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';

class CreatorProfileSheet extends StatefulWidget {
  final CreatorModel creator;

  const CreatorProfileSheet({
    super.key,
    required this.creator,
  });

  static Future<void> show(BuildContext context, CreatorModel creator) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CreatorProfileSheet(creator: creator),
    );
  }

  @override
  State<CreatorProfileSheet> createState() => _CreatorProfileSheetState();
}

class _CreatorProfileSheetState extends State<CreatorProfileSheet> {
  bool _isRequestingCall = false;

  void _handleVideoCall() async {
    if (_isRequestingCall) return;
    final appState = AppState.instance;
    final check = appState.canStartVideoCall(widget.creator);

    if (!check.isAllowed) {
      if (check.isInsufficientBalance) {
        // Insufficient diamonds (PRD Section 5 & 14)
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: Row(
              children: const [
                Icon(Icons.monetization_on_rounded, color: Color(0xFF007A78), size: 20),
                Text('Low Diamond Balance'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your diamond balance is too low to start this connection.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    color: const Color(0xFF111111),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Required: ${widget.creator.diamondsPerMin} / min\nYour Balance: ${appState.diamondBalance}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: LinkUpTheme.activePink,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  RechargePackagesSheet.show(context);
                },
                child: const Text('Recharge Diamonds →', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      } else {
        // Administrative or other restriction
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            content: Text(
              check.errorMessage ?? 'Unable to connect video call.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        );
      }
      return;
    }

    setState(() => _isRequestingCall = true);
    final res = await ApiService.instance.requestCreatorCall(
      widget.creator.id,
      durationMinutes: 3,
    );
    if (!mounted) return;
    setState(() => _isRequestingCall = false);

    if (res['sent'] == true || res['success'] == true) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Call request sent! ${widget.creator.name} will ring you once accepted.'),
          backgroundColor: LinkUpTheme.primaryTeal,
        ),
      );
    } else if (res['statusCode'] == 402 || res['code'] == 'INSUFFICIENT_COINS') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['error']?.toString() ?? 'Insufficient coins to request a call.'),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      RechargePackagesSheet.show(context);
    } else if (res['statusCode'] == 429) {
      final secs = (res['retryAfterSeconds'] as num?)?.toInt() ?? 0;
      final mins = (secs / 60).ceil();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            mins > 0
                ? 'Please wait ~$mins min before requesting again.'
                : (res['error']?.toString() ?? 'Request limit reached.'),
          ),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['error']?.toString() ?? 'Could not send request.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final creator = AppState.instance.getCreatorById(widget.creator.id) ?? widget.creator;
    final statusColor = !creator.isOnline
        ? const Color(0xFF9CA3AF)
        : (creator.isBusy ? const Color(0xFFF59E0B) : const Color(0xFF10B981));
    final statusLabel = !creator.isOnline
        ? 'Offline'
        : (creator.isBusy ? 'Busy on Call' : 'Live Online');

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            top: 14,
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 26,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          // Drag pill
          Center(
            child: Container(
              width: 44,
              height: 4.5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Creator Header Photo & Details
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Photo with online indicator
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: AppImage(
                      path: CreatorModel.sanitizeImageUrl(creator.photoUrl),
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                      errorWidget: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDE7F0),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(
                          Icons.person_rounded,
                          size: 40,
                          color: LinkUpTheme.activePink,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),

              // Name, Age, Badges
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${creator.name}, ${creator.age}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF111111),
                            ),
                          ),
                        ),
                        if (creator.isVerified) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: Color(0xFF4285FF),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      creator.location,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Rate Badge & Live Status Pill
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFDE1EE)),
                          ),
                          child: Text(
                            '${creator.diamondsPerMin} Coins / min • 3, 5 & 10 Min',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: LinkUpTheme.activePink,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            statusLabel,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: !creator.isOnline
                                  ? const Color(0xFF6B7280)
                                  : (creator.isBusy ? const Color(0xFFB45309) : const Color(0xFF047857)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Bio text
          Text(
            creator.bio,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              color: const Color(0xFF4B5563),
              height: 1.4,
            ),
          ),

          const SizedBox(height: 12),

          // Tags
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: creator.tags.map((tag) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  tag,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 16),

          // View Full Profile Action
          Center(
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CreatorDetailScreen(creator: creator),
                  ),
                );
              },
              icon: const Icon(Icons.person_outline_rounded, color: LinkUpTheme.activePink, size: 18),
              label: Text(
                'View Full Profile →',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: LinkUpTheme.activePink,
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Connection Entry Point: 1-on-1 Video Call
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              key: const ValueKey('video_call_btn'),
              onPressed: _isRequestingCall ? null : _handleVideoCall,
              style: ElevatedButton.styleFrom(
                backgroundColor: LinkUpTheme.activePink,
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              icon: _isRequestingCall
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.videocam_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
              label: Text(
                _isRequestingCall
                    ? 'Sending Request...'
                    : 'Request Video Call • ${creator.diamondsPerMin} Coins/min',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);
  }
}
