import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/recharge_packages_sheet.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';
import 'package:version1/widgets/call_request_interactive_sheet.dart';
import 'package:version1/widgets/coin_icon.dart';
import 'package:version1/widgets/profile_safety_widgets.dart';

/// Service Option model for Platform Standard Pricing
class ServiceOption {
  final String id;
  final String title;
  final String description;
  final int basePrice;
  final String baseDuration;
  final IconData icon;

  const ServiceOption({
    required this.id,
    required this.title,
    required this.description,
    required this.basePrice,
    required this.baseDuration,
    required this.icon,
  });
}

class CreatorDetailScreen extends StatefulWidget {
  final CreatorModel creator;
  final bool isPreview;

  const CreatorDetailScreen({
    super.key,
    required this.creator,
    this.isPreview = false,
  });

  @override
  State<CreatorDetailScreen> createState() => _CreatorDetailScreenState();
}

class _CreatorDetailScreenState extends State<CreatorDetailScreen> {
  final PageController _pageController = PageController();
  int _currentImageIndex = 0;
  bool _isFavorite = false;

  late final List<String> _gallery;
  List<Map<String, dynamic>> _latestReviews = [];
  int _totalCalls = 0;
  String _availability = 'ONLINE';
  String _lastActiveAgo = '';
  String? _targetUserId;
  bool _isRequestingCall = false;
  bool _requestSent = false;
  bool _isCancellingRequest = false;
  String? _pendingRequestId;
  String? _joiningAcceptedCallId;
  int _selectedDurationMinutes = 3;
  StreamSubscription<Map<String, dynamic>>? _callRequestSub;

  // Platform Standard Services with Duration Options (PRD Section Pricing)
  late final List<ServiceOption> _services;

  @override
  void initState() {
    super.initState();
    _isFavorite = AppState.instance.isCreatorLiked(widget.creator.id);
    _targetUserId = widget.creator.userId;
    _availability = !widget.creator.isOnline
        ? 'OFFLINE'
        : (widget.creator.isBusy ? 'BUSY' : 'ONLINE');
    _hydrateFromBackend();

    AppState.instance.addListener(_onAppStateChanged);
    _callRequestSub = AppState.instance.callRequestEventStream.listen((data) {
      if (!mounted) return;
      final cid = data['creatorId']?.toString() ?? '';
      if (cid.isNotEmpty &&
          cid != widget.creator.id &&
          cid != widget.creator.userId) {
        return;
      }
      final status = (data['status']?.toString() ?? '').toUpperCase();
      if (status == 'DECLINED' || status == 'CANCELLED' || status == 'EXPIRED') {
        final reason = data['reason']?.toString() ?? '';
        setState(() {
          _requestSent = false;
          _pendingRequestId = null;
        });
        if (reason == 'USER_CANCELLED') {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              reason == 'INSUFFICIENT_COINS'
                  ? 'Call request cancelled: insufficient coins.'
                  : '${widget.creator.name} declined or missed the request. You can try again.',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFFD97706),
          ),
        );
      } else if (status == 'ACCEPTED') {
        final callId = data['callId']?.toString() ?? '';
        setState(() {
          _requestSent = false;
          _pendingRequestId = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${widget.creator.name} accepted your request! Connecting call...',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: LinkUpTheme.primaryTeal,
          ),
        );
        if (callId.isNotEmpty && _joiningAcceptedCallId != callId) {
          _joinAcceptedCall(callId);
        }
      }
    });
    
    // Build real gallery from creator's uploaded primary photo + gallery photos (no dummy images)
    final List<String> photos = [];
    final mainPhoto = CreatorModel.sanitizeImageUrl(widget.creator.photoUrl);
    if (mainPhoto.isNotEmpty) {
      photos.add(mainPhoto);
    }
    for (final p in widget.creator.galleryPhotos) {
      final sanitized = CreatorModel.sanitizeImageUrl(p);
      if (sanitized.isNotEmpty && !photos.contains(sanitized)) {
        photos.add(sanitized);
      }
    }
    _gallery = photos;

    final ratePerMin = widget.creator.effectiveRatePerMin > 0
        ? widget.creator.effectiveRatePerMin
        : (widget.creator.diamondsPerMin > 0 ? widget.creator.diamondsPerMin : 50);

    _services = [
      ServiceOption(
        id: 'video_call',
        title: 'Video Call (3, 5 & 10 Min Sessions)',
        description: 'Private 1-on-1 live HD video call interaction',
        basePrice: ratePerMin * 3,
        baseDuration: '3, 5 & 10 Min Sessions',
        icon: Icons.videocam_rounded,
      ),
    ];
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    final liveCreator = AppState.instance.getCreatorById(widget.creator.id);
    if (liveCreator != null) {
      final nextAvail = !liveCreator.isOnline
          ? 'OFFLINE'
          : (liveCreator.isBusy ? 'BUSY' : 'ONLINE');
      if (nextAvail != _availability) {
        setState(() => _availability = nextAvail);
        return;
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_onAppStateChanged);
    _callRequestSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _joinAcceptedCall(String callId) async {
    _joiningAcceptedCallId = callId;
    AppState.instance.dismissIncomingCall(callId: callId);
    if (!kIsWeb) {
      FlutterCallkitIncoming.endCall(callId).catchError((_) {});
    }
    try {
      final res = await ApiService.instance.acceptCall(callId);
      if (!mounted) return;
      if (res['success'] == true) {
        final startedAt = res['startedAt'] != null
            ? DateTime.tryParse(res['startedAt'].toString())
            : null;
        final endsAt = res['endsAt'] != null
            ? DateTime.tryParse(res['endsAt'].toString())
            : null;
        final serverNow = res['serverNow'] != null
            ? DateTime.tryParse(res['serverNow'].toString())
            : null;
        final remainingSeconds = (res['remainingSeconds'] as num?)?.toInt();

        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ActiveCallScreen(
              creator: widget.creator,
              isVideoCall: true,
              callId: callId,
              isCaller: true,
              initialDurationSeconds: remainingSeconds,
              startedAt: startedAt,
              endsAt: endsAt,
              serverNow: serverNow,
              agoraAppId: res['agoraAppId']?.toString(),
              agoraChannel: res['agoraChannel']?.toString(),
              agoraToken: res['agoraToken']?.toString(),
            ),
          ),
        );
      } else if (res['code'] == 'INSUFFICIENT_COINS' ||
          res['statusCode'] == 402) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Insufficient coins to join this call. Please recharge and try again.',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFFD97706),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res['error']?.toString() ??
                  'Could not connect call. Please try again.',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFF1E293B),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not connect call. Please try again.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFF1E293B),
        ),
      );
    } finally {
      if (_joiningAcceptedCallId == callId) {
        _joiningAcceptedCallId = null;
      }
    }
  }

  Future<void> _hydrateFromBackend() async {
    final lookupId = (widget.creator.userId != null && widget.creator.userId!.isNotEmpty)
        ? widget.creator.userId!
        : widget.creator.id;
    final res = await ApiService.instance.fetchUserProfile(lookupId);
    if (!mounted) return;
    if (res['success'] == true && res['profile'] is Map) {
      final p = Map<String, dynamic>.from(res['profile'] as Map);
      setState(() {
        _targetUserId = p['userId']?.toString() ?? _targetUserId;
        _totalCalls = (p['totalCalls'] as num?)?.toInt() ?? 0;
        _availability = p['availability']?.toString() ?? _availability;
        _lastActiveAgo = p['lastActiveAgo']?.toString() ?? '';
        if (p['reviews'] is List) {
          _latestReviews = (p['reviews'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      });
    }
  }

  void _showTierInfoSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(Icons.monetization_on_rounded, color: Color(0xFF007A78), size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${widget.creator.tier} Creator Status',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: LinkUpTheme.darkSlate,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Creators on LinkUp are categorized into Silver, Gold, Premium, and VIP tiers based on response speed, review rating, and interaction quality.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                height: 1.4,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 16),
            _buildTierRow('VIP', '100% HD Quality • Under 5m Response • Top Rated', const Color(0xFFF59E0B)),
            _buildTierRow('Premium', 'High Definition • Fast Response • Certified Creator', const Color(0xFF8B5CF6)),
            _buildTierRow('Gold', 'Standard Pricing • Verified Identity', const Color(0xFF10B981)),
            _buildTierRow('Silver', 'Introductory Rates • Rising Talent', const Color(0xFF6B7280)),
          ],
        ),
      ),
    );
  }

  Widget _buildTierRow(String tier, String perks, Color color) {
    final isCurrent = widget.creator.tier.toUpperCase() == tier.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isCurrent ? color.withValues(alpha: 0.12) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrent ? color : const Color(0xFFE5E7EB),
          width: isCurrent ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              tier,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              perks,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                color: isCurrent ? LinkUpTheme.darkSlate : const Color(0xFF6B7280),
              ),
            ),
          ),
          if (isCurrent)
            const Icon(Icons.check_circle_rounded, color: Color(0xFF007A78), size: 16),
        ],
      ),
    );
  }

  void _showShareSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Share ${widget.creator.name}\'s Profile',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Invite friends to connect with ${widget.creator.name} on LinkUp.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.link_rounded,
                    color: LinkUpTheme.primaryTeal,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'https://linkup.app/creator/${widget.creator.id}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF374151),
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: 'https://linkup.app/creator/${widget.creator.id}',
                        ),
                      );
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Profile link copied to clipboard!',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          backgroundColor: LinkUpTheme.primaryTeal,
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: LinkUpTheme.primaryTeal,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Copy',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Scrollable Body
          SingleChildScrollView(
            padding: EdgeInsets.only(bottom: bottomPadding + (_requestSent ? 210 : 140)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Hero Photo Carousel
                _buildPhotoCarousel(topPadding),

                // 2. Creator Info & Details Content
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header: Name, Age, Verified badge & Rating Chip
                      _buildHeader(),

                      const SizedBox(height: 6),

                      // Profession, Location & Tier Badge
                      _buildProfessionLocation(),

                      const SizedBox(height: 18),

                      // 3-Column Stats Card (Followers, Reviews, Response)
                      _buildStatsCard(),

                      const SizedBox(height: 20),

                      // Spoken Languages
                      _buildSpokenLanguages(),

                      const SizedBox(height: 20),

                      // About Creator & Hashtag Chips
                      _buildAboutCreator(),

                      const SizedBox(height: 24),

                      // Platform Standard Service Rate Card (All 4 Services)
                      _buildServiceRateCard(),

                      if (_latestReviews.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _buildLatestReviewsSection(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Top Floating Navigation Bar (Back, Favorite, Share)
          _buildTopBar(topPadding),

          // Bottom Action Bar: " Book Service • From ₹200"
          _buildBottomBar(bottomPadding),
        ],
      ),
    );
  }

  // 1. Photo Carousel with online badge and indicator dots
  Widget _buildPhotoCarousel(double topPadding) {
    final imageHeight = MediaQuery.of(context).size.height * 0.44;

    return SizedBox(
      height: imageHeight,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // PageView for photos
          if (_gallery.isEmpty)
            Container(
              color: const Color(0xFF0F2B32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.person_rounded, size: 72, color: Color(0xFF00A896)),
                  const SizedBox(height: 8),
                  Text(
                    'No photos uploaded yet',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            )
          else
            PageView.builder(
              controller: _pageController,
              itemCount: _gallery.length,
              onPageChanged: (index) {
                setState(() => _currentImageIndex = index);
              },
              itemBuilder: (context, index) {
                return AppImage(
                  path: _gallery[index],
                  fit: BoxFit.cover,
                  placeholder: Container(
                    color: const Color(0xFF0F2B32),
                    child: const Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Color(0xFF00A896),
                      ),
                    ),
                  ),
                  errorWidget: Container(
                    color: const Color(0xFF0F2B32),
                    child: const Center(
                      child: Icon(Icons.person, size: 80, color: Color(0xFF00A896)),
                    ),
                  ),
                );
              },
            ),

          // Gradient overlay for bottom fade
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 90,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.0),
                    Colors.black.withValues(alpha: 0.55),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),

          // Online Status Badge (Bottom-left of image)
          Positioned(
            left: 18,
            bottom: 18,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.25),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _availability == 'ONLINE'
                          ? const Color(0xFF10B981)
                          : (_availability == 'BUSY'
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF9CA3AF)),
                      shape: BoxShape.circle,
                      boxShadow: _availability == 'ONLINE' || _availability == 'BUSY'
                          ? [
                              BoxShadow(
                                color: (_availability == 'BUSY'
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981))
                                    .withValues(alpha: 0.6),
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _availability == 'BUSY'
                        ? 'Busy in Call'
                        : (_availability == 'ONLINE'
                            ? 'Online Now'
                            : (_lastActiveAgo.isNotEmpty ? 'Offline · $_lastActiveAgo' : 'Offline')),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Carousel Dot Indicators (Bottom-right of image)
          if (_gallery.length > 1)
            Positioned(
              right: 18,
              bottom: 20,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  _gallery.length,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    width: _currentImageIndex == i ? 16 : 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: _currentImageIndex == i
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Top Floating Bar (Back, Favorite, Share)
  Widget _buildTopBar(double topPadding) {
    return Positioned(
      top: topPadding + 8,
      left: 16,
      right: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Back button
          _buildCircleIconButton(
            icon: Icons.arrow_back_ios_new_rounded,
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.pop(context);
            },
          ),

          // Right action buttons (Heart & Share)
          Row(
            children: [
              if (!widget.isPreview) ...[
                _buildCircleIconButton(
                  icon: _isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  iconColor: _isFavorite
                      ? const Color(0xFFEF4444)
                      : Colors.white,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    AppState.instance.toggleLikeCreator(widget.creator.id);
                    final isFav = AppState.instance.isCreatorLiked(widget.creator.id);
                    setState(() => _isFavorite = isFav);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isFav ? 'Added to favorites' : 'Removed from favorites',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
                        ),
                        backgroundColor: LinkUpTheme.darkSlate,
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 10),
              ],
              _buildCircleIconButton(
                icon: Icons.share_rounded,
                onTap: () {
                  HapticFeedback.lightImpact();
                  _showShareSheet();
                },
              ),
              if (!widget.isPreview) ...[
                const SizedBox(width: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.38),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                      width: 0.8,
                    ),
                  ),
                  child: PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 20),
                    onSelected: (value) async {
                      final targetId = _targetUserId ?? widget.creator.userId ?? '';
                      if (targetId.isEmpty) return;
                      if (value == 'report') {
                        await ReportBlockHelper.showReportSheet(
                          context,
                          targetUserId: targetId,
                          targetName: widget.creator.name,
                        );
                      } else if (value == 'block') {
                        await ReportBlockHelper.confirmBlock(
                          context,
                          targetUserId: targetId,
                          targetName: widget.creator.name,
                          onBlocked: () {
                            if (mounted) Navigator.pop(context);
                          },
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'report', child: Text('Report Creator')),
                      PopupMenuItem(value: 'block', child: Text('Block Creator')),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCircleIconButton({
    required IconData icon,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 0.8,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, color: iconColor, size: 20),
          ),
        ),
      ),
    );
  }

  // Header: Name, Age, Verified badge & Star Rating Chip
  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Name & Age
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  '${widget.creator.name}, ${widget.creator.age}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: LinkUpTheme.darkSlate,
                    letterSpacing: -0.4,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.creator.isVerified) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.verified_rounded,
                  color: LinkUpTheme.mintAccent,
                  size: 20,
                ),
              ],
            ],
          ),
        ),

        // Connect / Following Button
        OutlinedButton(
          onPressed: () {
            HapticFeedback.lightImpact();
            AppState.instance.toggleFollowCreator(widget.creator.id);
            setState(() {});
          },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            minimumSize: Size.zero,
            side: BorderSide(
              color: AppState.instance.isCreatorFollowed(widget.creator.id)
                  ? const Color(0xFFE5E7EB)
                  : LinkUpTheme.primaryTeal,
              width: 1.2,
            ),
            backgroundColor: AppState.instance.isCreatorFollowed(widget.creator.id)
                ? const Color(0xFFF9FAFB)
                : Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: Text(
            AppState.instance.isCreatorFollowed(widget.creator.id) ? 'Following' : 'Connect',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppState.instance.isCreatorFollowed(widget.creator.id)
                  ? const Color(0xFF6B7280)
                  : LinkUpTheme.primaryTeal,
            ),
          ),
        ),
        const SizedBox(width: 8),

        // Rating Chip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFF3FBF9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFCEF1EB)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_rounded,
                color: Color(0xFFF59E0B),
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                (widget.creator.reviewCount > 0 && widget.creator.rating > 0)
                    ? widget.creator.rating.toStringAsFixed(1)
                    : 'New',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: LinkUpTheme.darkSlate,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Profession, Location & Tier Badge
  Widget _buildProfessionLocation() {
    return Row(
      children: [
        Text(
          widget.creator.profession,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: LinkUpTheme.primaryTeal,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 4,
          height: 4,
          decoration: const BoxDecoration(
            color: Color(0xFF9CA3AF),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        const Icon(
          Icons.location_on_outlined,
          size: 14,
          color: Color(0xFF6B7280),
        ),
        const SizedBox(width: 3),
        Expanded(
          child: Text(
            widget.creator.location,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: const Color(0xFF6B7280),
              fontWeight: FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),

        // Tier Pricing Badge (Silver, Gold, Premium, VIP)
        InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            _showTierInfoSheet();
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.monetization_on_rounded, color: Color(0xFF007A78), size: 10),
                const SizedBox(width: 4),
                Text(
                  widget.creator.tier,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // 3-Column Stats Card
  Widget _buildStatsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FCFA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFCEF1EB)),
      ),
      child: Row(
        children: [
          // Followers (Real dynamic count based on user connections)
          Expanded(
            child: _buildStatItem(
              value: '${AppState.instance.getCreatorFollowerCount(widget.creator.id, initialCount: int.tryParse(widget.creator.followers) ?? 0)}',
              label: 'Followers',
            ),
          ),
          Container(
            height: 28,
            width: 1,
            color: const Color(0xFFE2EAEF),
          ),
          // Reviews
          Expanded(
            child: _buildStatItem(
              value: '${widget.creator.reviewCount} Reviews',
              label: 'Reviews',
            ),
          ),
          Container(
            height: 28,
            width: 1,
            color: const Color(0xFFE2EAEF),
          ),
          // Response / Total Calls
          Expanded(
            child: _buildStatItem(
              value: _totalCalls > 0 ? '$_totalCalls Calls' : widget.creator.responseTime,
              label: _totalCalls > 0 ? 'Total Calls' : 'Response',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLatestReviewsSection() {
    final visible = _latestReviews.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Recent Reviews',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
            if (_latestReviews.length > 3)
              TextButton(
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    backgroundColor: Colors.white,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => SafeArea(
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          Text(
                            'All Reviews (${_latestReviews.length})',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: LinkUpTheme.darkSlate,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ..._latestReviews.map(_buildReviewTile),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('See all'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ...visible.map(_buildReviewTile),
      ],
    );
  }

  Widget _buildReviewTile(Map<String, dynamic> r) {
    final name = r['reviewerFirstName']?.toString() ?? 'Member';
    final stars = (r['stars'] as num?)?.toInt() ?? 5;
    final comment = r['comment']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                name,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: LinkUpTheme.darkSlate,
                ),
              ),
              const Spacer(),
              ...List.generate(
                stars.clamp(1, 5),
                (_) => const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B)),
              ),
            ],
          ),
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              comment,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: const Color(0xFF475569),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatItem({required String value, required String label}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: LinkUpTheme.darkSlate,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF6B7280),
          ),
        ),
      ],
    );
  }

  // Spoken Languages
  Widget _buildSpokenLanguages() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Spoken Languages',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: LinkUpTheme.darkSlate,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: widget.creator.languages.map((lang) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2EAEF)),
              ),
              child: Text(
                lang,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: LinkUpTheme.darkSlate,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // About Creator & Hashtag Chips
  Widget _buildAboutCreator() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'About Creator',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: LinkUpTheme.darkSlate,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.creator.bio.trim().isNotEmpty
              ? widget.creator.bio
              : '${widget.creator.name} hasn\'t added a bio yet, but is ready to connect on LinkUp!',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            height: 1.5,
            color: widget.creator.bio.trim().isNotEmpty
                ? const Color(0xFF4A6B74)
                : const Color(0xFF6B7280),
            fontStyle: widget.creator.bio.trim().isNotEmpty ? FontStyle.normal : FontStyle.italic,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: widget.creator.tags.map((tag) {
            final tagText = tag.startsWith('#') ? tag : '#$tag';
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFE5F7F4),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                tagText,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: LinkUpTheme.primaryTeal,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // Service Rate Card (All 4 Platform Standard Services)
  Widget _buildServiceRateCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Service Rate Card',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: LinkUpTheme.darkSlate,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE5F7F4),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Platform Standard',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: LinkUpTheme.primaryTeal,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 4 Standard Service Cards
        ..._services.map((service) {
          final isVideo = service.id == 'video_call';
          final ratePerMin = widget.creator.effectiveRatePerMin > 0
              ? widget.creator.effectiveRatePerMin
              : (widget.creator.diamondsPerMin > 0 ? widget.creator.diamondsPerMin : 50);
          final displayPrice = isVideo ? ratePerMin * _selectedDurationMinutes : service.basePrice;
          final displayDuration = isVideo ? '$_selectedDurationMinutes Min Session (3, 5 & 10 Min)' : service.baseDuration;

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isVideo ? LinkUpTheme.mintAccent : const Color(0xFFE5E7EB),
                    width: isVideo ? 1.5 : 1,
                  ),
                  boxShadow: isVideo
                      ? [
                          BoxShadow(
                            color: LinkUpTheme.primaryTeal.withValues(alpha: 0.08),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  children: [
                    // Service Icon Container
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: isVideo
                            ? const Color(0xFFE5F7F4)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        service.icon,
                        color: isVideo
                            ? LinkUpTheme.primaryTeal
                            : const Color(0xFF374151),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Title & Description
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  service.title,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: LinkUpTheme.darkSlate,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CoinIcon(size: 14),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$displayPrice',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: isVideo
                                          ? LinkUpTheme.primaryTeal
                                          : const Color(0xFF0F2B32),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            service.description,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Duration: $displayDuration • $ratePerMin Coins/min',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: LinkUpTheme.textMuted,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ),
          );
        }),
      ],
    );
  }

  Future<void> _requestCreatorCall() async {
    if (_isRequestingCall || _requestSent) return;
    HapticFeedback.lightImpact();

    final appState = AppState.instance;
    if (!appState.isVideoConnectionEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Video connections are temporarily disabled by the administrator.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }
    if (appState.isFreezeBalance) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Your coin balance is currently frozen per administrative restrictions.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }
    final check = appState.canStartVideoCall(
      widget.creator,
      minMinutes: _selectedDurationMinutes,
    );
    if (!check.isAllowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            check.errorMessage ?? 'Unable to request video call.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: check.isInsufficientBalance
              ? const Color(0xFFD97706)
              : const Color(0xFFDC2626),
        ),
      );
      if (check.isInsufficientBalance) {
        RechargePackagesSheet.show(context);
      }
      return;
    }

    setState(() => _isRequestingCall = true);
    await CallRequestInteractiveSheet.show(
      context,
      creator: widget.creator,
      durationMinutes: _selectedDurationMinutes,
      onRequestSent: (requestId) {
        if (!mounted) return;
        HapticFeedback.lightImpact();
        setState(() {
          _requestSent = true;
          _pendingRequestId = requestId;
        });
      },
      onCancelled: () {
        if (!mounted) return;
        setState(() {
          _requestSent = false;
          _pendingRequestId = null;
        });
      },
    );
    if (mounted) {
      setState(() => _isRequestingCall = false);
    }
  }

  Future<void> _cancelPendingRequest() async {
    final reqId = _pendingRequestId;
    if (_isCancellingRequest) return;
    if (reqId == null || reqId.isEmpty) {
      setState(() => _requestSent = false);
      return;
    }
    setState(() => _isCancellingRequest = true);
    final res = await ApiService.instance.cancelCreatorCallRequest(reqId);
    if (!mounted) return;
    setState(() => _isCancellingRequest = false);
    if (res['cancelled'] == true || res['success'] == true) {
      setState(() {
        _requestSent = false;
        _pendingRequestId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Call request cancelled.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFF475569),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['error']?.toString() ?? 'Could not cancel call request.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  // Bottom Sticky Action Bar: Chat + " Book Video Call • ₹500"
  Widget _buildBottomBar(double bottomPadding) {
    final isUnavailable = _availability == 'OFFLINE' || _availability == 'BUSY';
    final ratePerMin = widget.creator.effectiveRatePerMin > 0
        ? widget.creator.effectiveRatePerMin
        : widget.creator.diamondsPerMin;
    final packageTotal = ratePerMin * _selectedDurationMinutes;
    if (widget.isPreview) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPadding > 0 ? bottomPadding + 8 : 16),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FAF8),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF99E2D8)),
            ),
            child: Row(
              children: [
                const Icon(Icons.visibility_rounded, color: LinkUpTheme.primaryTeal, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Fan Preview Mode — This is how your public creator card appears to fans in Discovery.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: LinkUpTheme.darkSlate,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPadding > 0 ? bottomPadding + 6 : 16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_requestSent)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF8),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF99E2D8)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Color(0xFFCCFBF1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.notifications_active_rounded,
                        color: LinkUpTheme.primaryTeal,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Call request sent! You will get a ringing call when ${widget.creator.name} accepts.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: LinkUpTheme.darkSlate,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _isCancellingRequest ? null : _cancelPendingRequest,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: _isCancellingRequest
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFDC2626),
                              ),
                            )
                          : Text(
                              'Cancel',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [3, 5, 10].map((mins) {
                final isSelected = _selectedDurationMinutes == mins;
                final cost = ratePerMin * mins;
                return Expanded(
                  child: GestureDetector(
                    onTap: _requestSent
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedDurationMinutes = mins);
                          },
                    child: Container(
                      margin: EdgeInsets.only(right: mins == 10 ? 0 : 8),
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? LinkUpTheme.primaryTeal.withValues(alpha: 0.12)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? LinkUpTheme.primaryTeal : const Color(0xFFE2E8F0),
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '$mins Mins',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isSelected ? LinkUpTheme.primaryTeal : LinkUpTheme.darkSlate,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const CoinIcon(size: 11),
                              const SizedBox(width: 3),
                              Text(
                                '$cost',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected ? LinkUpTheme.primaryTeal : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            isUnavailable
            ? SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: (_isRequestingCall || _requestSent) ? null : _requestCreatorCall,
                  icon: _isRequestingCall
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Icon(
                          _requestSent ? Icons.check_circle_outline_rounded : Icons.notifications_active_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                  label: Text(
                    _requestSent
                        ? 'Request sent • $_selectedDurationMinutes Mins'
                        : 'Request $_selectedDurationMinutes-Min Call ($packageTotal Coins)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _requestSent ? const Color(0xFF64748B) : LinkUpTheme.primaryTeal,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                ),
              )
            : SizedBox(
          width: double.infinity,
          height: 52,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinkUpTheme.buttonGradient,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: LinkUpTheme.primaryTeal.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ElevatedButton(
              key: const ValueKey('video_call_btn'),
              onPressed: (_isRequestingCall || _requestSent) ? null : _requestCreatorCall,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isRequestingCall)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  else
                    Icon(
                      _requestSent ? Icons.check_circle_outline_rounded : Icons.videocam_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  const SizedBox(width: 6),
                  if (!_isRequestingCall && !_requestSent) ...[
                    const CoinIcon(size: 14),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: _requestSent
                        ? Text(
                            'Request Sent ($_selectedDurationMinutes Mins) • Waiting',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            overflow: TextOverflow.ellipsis,
                          )
                        : Text(
                            'Request $_selectedDurationMinutes-Min Call • $packageTotal Coins',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
          ],
        ),
      ),
    );
  }
}

