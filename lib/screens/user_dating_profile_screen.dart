import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/profile_safety_widgets.dart';

class UserDatingProfileScreen extends StatefulWidget {
  final Map<String, dynamic> fan;
  final int videoRatePerMin;
  final bool isPreview;

  const UserDatingProfileScreen({
    super.key,
    required this.fan,
    this.videoRatePerMin = 50,
    this.isPreview = false,
  });

  @override
  State<UserDatingProfileScreen> createState() => _UserDatingProfileScreenState();
}

class _UserDatingProfileScreenState extends State<UserDatingProfileScreen> {
  late final PageController _pageController;
  int _currentPhotoIndex = 0;
  bool _isInviting = false;
  late Map<String, dynamic> _fan;
  bool _isLoading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _fan = Map<String, dynamic>.from(widget.fan);
    _hydrateProfile();
  }

  Future<void> _hydrateProfile() async {
    final targetUserId = _fan['userId']?.toString() ?? _fan['id']?.toString() ?? '';
    if (targetUserId.isEmpty) return;
    if ((_fan['name']?.toString() ?? '').isEmpty) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    final res = await ApiService.instance.fetchUserProfile(targetUserId, preview: widget.isPreview);
    if (!mounted) return;
    if (res['success'] == true && res['profile'] is Map) {
      final p = Map<String, dynamic>.from(res['profile'] as Map);
      setState(() {
        _fan = {
          ..._fan,
          ...p,
          'galleryPhotos': p['photos'] ?? _fan['galleryPhotos'],
          'avatar': (p['photos'] is List && (p['photos'] as List).isNotEmpty)
              ? (p['photos'] as List).first
              : _fan['avatar'],
        };
        _isLoading = false;
        _loadError = null;
      });
    } else if (_isLoading) {
      setState(() {
        _isLoading = false;
        _loadError = res['error']?.toString() ?? 'Could not load profile';
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<String> _extractPhotos() {
    final rawAvatar = CreatorModel.sanitizeImageUrl(_fan['avatar']?.toString() ?? '');
    final List<String> photos = [];
    if (_fan['galleryPhotos'] is List) {
      for (final p in (_fan['galleryPhotos'] as List)) {
        final clean = CreatorModel.sanitizeImageUrl(p.toString());
        if (clean.isNotEmpty && !photos.contains(clean)) {
          photos.add(clean);
        }
      }
    }
    if (rawAvatar.isNotEmpty && !photos.contains(rawAvatar)) {
      photos.insert(0, rawAvatar);
    }
    return photos.take(6).toList();
  }

  List<String> _extractInterests() {
    if (_fan['interests'] is List) {
      return (_fan['interests'] as List)
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }

  List<String> _extractLanguages() {
    if (_fan['languages'] is List) {
      return (_fan['languages'] as List)
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }

  List<Map<String, String>> _extractPrompts() {
    final List<Map<String, String>> result = [];
    final raw = _fan['prompts'];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final q = item['question']?.toString().trim() ?? '';
          final a = item['answer']?.toString().trim() ?? '';
          if (q.isNotEmpty && a.isNotEmpty) {
            result.add({'question': q, 'answer': a});
          }
        }
      }
    }
    return result;
  }

  IconData _iconForInterest(String interest) {
    final lower = interest.toLowerCase();
    if (lower.contains('music') || lower.contains('sing')) return Icons.music_note_rounded;
    if (lower.contains('travel') || lower.contains('trip')) return Icons.flight_takeoff_rounded;
    if (lower.contains('movie') || lower.contains('film') || lower.contains('cinema')) return Icons.movie_outlined;
    if (lower.contains('fit') || lower.contains('gym') || lower.contains('workout')) return Icons.fitness_center_rounded;
    if (lower.contains('coffee') || lower.contains('cafe')) return Icons.local_cafe_rounded;
    if (lower.contains('gam')) return Icons.sports_esports_rounded;
    if (lower.contains('photo') || lower.contains('cam')) return Icons.camera_alt_outlined;
    if (lower.contains('food') || lower.contains('cook')) return Icons.restaurant_rounded;
    if (lower.contains('art') || lower.contains('paint') || lower.contains('design')) return Icons.palette_outlined;
    if (lower.contains('book') || lower.contains('read')) return Icons.menu_book_rounded;
    if (lower.contains('bike') || lower.contains('ride') || lower.contains('car')) return Icons.directions_bike_rounded;
    if (lower.contains('tech') || lower.contains('code')) return Icons.devices_rounded;
    if (lower.contains('fashion') || lower.contains('style')) return Icons.checkroom_rounded;
    if (lower.contains('sport') || lower.contains('cricket') || lower.contains('football')) return Icons.sports_soccer_rounded;
    return Icons.interests_rounded;
  }

  Future<void> _inviteToVideoCall() async {
    if (_isInviting) return;
    final creatorUserId = AppState.instance.backendUserId;
    final targetUserId = widget.fan['userId']?.toString() ?? widget.fan['id']?.toString() ?? '';
    final targetName = widget.fan['name']?.toString() ?? 'LinkUp Member';

    if (creatorUserId == null || creatorUserId.isEmpty || targetUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to send video call invite right now.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    setState(() => _isInviting = true);

    final res = await ApiService.instance.inviteUserToCall(
      creatorUserId: creatorUserId,
      targetUserId: targetUserId,
      callType: 'VIDEO',
    );

    if (!mounted) return;
    setState(() => _isInviting = false);

    if (res['success'] == true && res['callId'] != null) {
      final photos = _extractPhotos();
      final targetAsCreator = CreatorModel(
        id: targetUserId,
        name: targetName,
        age: (widget.fan['age'] is int)
            ? widget.fan['age'] as int
            : int.tryParse('${widget.fan['age'] ?? 22}') ?? 22,
        photoUrl: photos.isNotEmpty ? photos.first : '',
        diamondsPerMin: (res['ratePerMin'] is int)
            ? res['ratePerMin'] as int
            : widget.videoRatePerMin,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ringing $targetName for a 1-on-1 Video Call...',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: LinkUpTheme.primaryTeal,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ActiveCallScreen(
            creator: targetAsCreator,
            isVideoCall: true,
            callId: res['callId'].toString(),
            isCaller: false,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['error']?.toString() ?? 'Failed to invite $targetName to call.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showSafetyMenu() {
    final name = _fan['name']?.toString() ?? 'Member';
    final targetUserId = _fan['userId']?.toString() ?? _fan['id']?.toString() ?? '';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.block_rounded, color: Color(0xFFEF4444)),
              title: Text(
                'Block $name',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, color: const Color(0xFFEF4444)),
              ),
              onTap: () {
                Navigator.pop(ctx);
                if (targetUserId.isNotEmpty) {
                  ReportBlockHelper.confirmBlock(
                    context,
                    targetUserId: targetUserId,
                    targetName: name,
                    onBlocked: () {
                      if (mounted) Navigator.pop(context);
                    },
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.flag_outlined, color: Color(0xFF64748B)),
              title: Text(
                'Report Profile',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, color: LinkUpTheme.darkSlate),
              ),
              onTap: () {
                Navigator.pop(ctx);
                if (targetUserId.isNotEmpty) {
                  ReportBlockHelper.showReportSheet(
                    context,
                    targetUserId: targetUserId,
                    targetName: name,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body: SafeArea(child: ProfileSkeletonLoader()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(backgroundColor: Colors.white, elevation: 0),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 42, color: Color(0xFF94A3B8)),
                const SizedBox(height: 12),
                Text(_loadError!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                ElevatedButton(onPressed: _hydrateProfile, child: const Text('Retry')),
              ],
            ),
          ),
        ),
      );
    }

    final photos = _extractPhotos();
    final interests = _extractInterests();
    final languages = _extractLanguages();
    final prompts = _extractPrompts();

    final name = _fan['name']?.toString() ?? 'LinkUp Member';
    final age = _fan['age']?.toString() ?? '22';
    final city = _fan['city']?.toString() ?? '';
    final state = _fan['state']?.toString() ?? '';
    final locationLabel = city.isEmpty ? '' : (state.isNotEmpty ? '$city, $state' : city);
    final bio = _fan['bio']?.toString().trim() ?? '';
    final work = _fan['work']?.toString().trim() ?? '';
    final education = _fan['education']?.toString().trim() ?? '';
    final heightCm = (_fan['heightCm'] as num?)?.toInt();
    final lookingFor = _fan['lookingFor']?.toString().trim() ?? '';
    final activityType = _fan['type']?.toString() ?? 'Interacted with your profile';
    final activityTime = _fan['time']?.toString() ?? 'Recently';
    final isFollow = (_fan['action']?.toString() ?? '') == 'follow' ||
        activityType.toLowerCase().contains('follow');
    final phoneVerified = _fan['phoneVerified'] == true;
    final photoVerified = _fan['photoVerified'] == true;
    final totalCalls = (_fan['totalCalls'] as num?)?.toInt() ?? 0;
    final behaviorRating = (_fan['behaviorRating'] as num?)?.toDouble();
    final canAffordCall = _fan['canAffordCall'] == true;
    final memberSinceRaw = _fan['memberSince']?.toString();
    final memberSinceDate = memberSinceRaw != null ? DateTime.tryParse(memberSinceRaw) : null;

    final serverMutuals = (_fan['mutualInterests'] is List)
        ? (_fan['mutualInterests'] as List).map<String>((e) => e.toString().toLowerCase()).toSet()
        : <String>{};
    final myInterests = <String>{
      ...serverMutuals,
      ...AppState.instance.userProfile.interests.map((e) => e.toLowerCase()),
    };
    final mutualCount = interests.where((i) => myInterests.contains(i.toLowerCase())).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // 1. Top Full-Bleed Hero Banner with 6-Photo Swipe Carousel & Story Bars
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 440,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (photos.isNotEmpty)
                        PageView.builder(
                          controller: _pageController,
                          itemCount: photos.length,
                          onPageChanged: (idx) => setState(() => _currentPhotoIndex = idx),
                          itemBuilder: (context, idx) {
                            return Image.network(
                              photos[idx],
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _buildHeroFallback(name),
                            );
                          },
                        )
                      else
                        _buildHeroFallback(name),

                      // Tap left / right zones for quick story-style photo switching
                      if (photos.length > 1)
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: () {
                                  if (_currentPhotoIndex > 0) {
                                    _pageController.previousPage(
                                      duration: const Duration(milliseconds: 240),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                },
                              ),
                            ),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: () {
                                  if (_currentPhotoIndex < photos.length - 1) {
                                    _pageController.nextPage(
                                      duration: const Duration(milliseconds: 240),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),

                      // Bottom dark gradient for readable overlay text
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 180,
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.78),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Story Progress Bars at Top
                      if (photos.length > 1)
                        Positioned(
                          top: MediaQuery.of(context).padding.top + 8,
                          left: 16,
                          right: 16,
                          child: Row(
                            children: List.generate(photos.length, (idx) {
                              final active = idx == _currentPhotoIndex;
                              return Expanded(
                                child: Container(
                                  height: 3.5,
                                  margin: EdgeInsets.only(right: idx == photos.length - 1 ? 0 : 5),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),

                      // Top Navigation Bar (Back + Safety Menu)
                      Positioned(
                        top: MediaQuery.of(context).padding.top + 20,
                        left: 14,
                        right: 14,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _circleGlassButton(
                              icon: Icons.arrow_back_ios_new_rounded,
                              onTap: () => Navigator.pop(context),
                            ),
                            Row(
                              children: [
                                if (photos.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '${_currentPhotoIndex + 1} / ${photos.length}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                _circleGlassButton(
                                  icon: Icons.more_horiz_rounded,
                                  onTap: _showSafetyMenu,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Bottom Hero Overlay: Active badge, Name, Age, Location
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 20,
                        child: IgnorePointer(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF10B981),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Active Member',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '$name, $age',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.verified_rounded, color: Color(0xFF38BDF8), size: 22),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.location_on_rounded, color: Colors.white70, size: 15),
                                  const SizedBox(width: 4),
                                  Text(
                                    locationLabel,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. Profile Body Details
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 110),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    // Activity & Looking For Badges Row
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: isFollow
                                ? LinkUpTheme.primaryTeal.withValues(alpha: 0.1)
                                : const Color(0xFFEC4899).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isFollow ? Icons.person_add_rounded : Icons.favorite_rounded,
                                size: 14,
                                color: isFollow ? LinkUpTheme.primaryTeal : const Color(0xFFEC4899),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$activityType ($activityTime)',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: isFollow ? LinkUpTheme.primaryTeal : const Color(0xFFEC4899),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lookingFor.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F2FE),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.videocam_outlined, size: 14, color: Color(0xFF0369A1)),
                                const SizedBox(width: 6),
                                Text(
                                  'Looking for: $lookingFor',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF0369A1),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // About Section
                    if (bio.isNotEmpty) ...[
                      _sectionTitle('About'),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: _cardDecoration(),
                        child: Text(
                          bio,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            height: 1.5,
                            color: const Color(0xFF334155),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],

                    // Prompts interleaved with photos (photo 2 + prompt 1, photo 3 + prompt 2, photo 4 + prompt 3)
                    if (prompts.isNotEmpty) ...[
                      for (int i = 0; i < prompts.length; i++) ...[
                        if (photos.length > i + 1) ...[
                          GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ProfilePhotoGalleryViewer(photos: photos, initialIndex: i + 1),
                              ),
                            ),
                            child: ProfileNetworkImage(
                              url: photos[i + 1],
                              height: 280,
                              width: double.infinity,
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(16),
                          decoration: _cardDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                prompts[i]['question'] ?? '',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: LinkUpTheme.primaryTeal,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                prompts[i]['answer'] ?? '',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: LinkUpTheme.darkSlate,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],

                    // Rich Interests Section with Mutual Highlight
                    if (interests.isNotEmpty) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _sectionTitle('Interests (${interests.length})'),
                          if (mutualCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: LinkUpTheme.primaryTeal.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '$mutualCount Mutual',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: LinkUpTheme.primaryTeal,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: interests.map((item) {
                          final isMutual = myInterests.contains(item.toLowerCase());
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isMutual ? LinkUpTheme.primaryTeal.withValues(alpha: 0.1) : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isMutual ? LinkUpTheme.primaryTeal : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _iconForInterest(item),
                                  size: 15,
                                  color: isMutual ? LinkUpTheme.primaryTeal : const Color(0xFF475569),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  item,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isMutual ? LinkUpTheme.primaryTeal : LinkUpTheme.darkSlate,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),
                    ],

                    // Lifestyle & Basics Card (work, education, height, languages)
                    if (work.isNotEmpty || education.isNotEmpty || heightCm != null || languages.isNotEmpty) ...[
                      _sectionTitle('Basics & Languages'),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: _cardDecoration(),
                        child: Column(
                          children: [
                            if (work.isNotEmpty)
                              _infoRow(Icons.work_outline_rounded, 'Work', work),
                            if (education.isNotEmpty) ...[
                              if (work.isNotEmpty) const Divider(height: 18, color: Color(0xFFF1F5F9)),
                              _infoRow(Icons.school_outlined, 'Education', education),
                            ],
                            if (heightCm != null) ...[
                              if (work.isNotEmpty || education.isNotEmpty)
                                const Divider(height: 18, color: Color(0xFFF1F5F9)),
                              _infoRow(Icons.height_rounded, 'Height', '$heightCm cm'),
                            ],
                            if (languages.isNotEmpty) ...[
                              if (work.isNotEmpty || education.isNotEmpty || heightCm != null)
                                const Divider(height: 18, color: Color(0xFFF1F5F9)),
                              _infoRow(Icons.translate_rounded, 'Speaks', languages.join(', ')),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],

                    // Remaining Photos (5 & 6 or all photos) with Full-Screen Pinch Zoom
                    if (photos.length > 1) ...[
                      _sectionTitle('Photos (${photos.length})'),
                      const SizedBox(height: 10),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: photos.length,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemBuilder: (context, idx) {
                          final selected = idx == _currentPhotoIndex;
                          return GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ProfilePhotoGalleryViewer(photos: photos, initialIndex: idx),
                              ),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected ? LinkUpTheme.primaryTeal : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                              child: ProfileNetworkImage(
                                url: photos[idx],
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                    ],

                    // Trust & Verification Block
                    _sectionTitle('Trust & Verification'),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: _cardDecoration(),
                      child: Column(
                        children: [
                          _infoRow(
                            Icons.phone_android_rounded,
                            'Phone Verified',
                            phoneVerified ? 'Verified' : 'Pending',
                          ),
                          const Divider(height: 16, color: Color(0xFFF1F5F9)),
                          _infoRow(
                            Icons.verified_user_outlined,
                            'Photo Verified',
                            photoVerified ? 'Verified' : 'Pending',
                          ),
                          if (memberSinceDate != null) ...[
                            const Divider(height: 16, color: Color(0xFFF1F5F9)),
                            _infoRow(
                              Icons.calendar_today_rounded,
                              'Member Since',
                              '${memberSinceDate.month}/${memberSinceDate.year}',
                            ),
                          ],
                          const Divider(height: 16, color: Color(0xFFF1F5F9)),
                          _infoRow(Icons.call_rounded, 'Total Calls', '$totalCalls'),
                          if (behaviorRating != null) ...[
                            const Divider(height: 16, color: Color(0xFFF1F5F9)),
                            _infoRow(Icons.star_rounded, 'Behavior Rating', '$behaviorRating / 5.0'),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Ready to Call Badge (never show coin balance)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: canAffordCall ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: canAffordCall ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            canAffordCall ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                            size: 18,
                            color: canAffordCall ? const Color(0xFF059669) : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            canAffordCall ? 'Ready to call' : 'Low call readiness',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: canAffordCall ? const Color(0xFF065F46) : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),

          // 3. Bottom Sticky Video-Call-Only Action Bar
          if (!widget.isPreview)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                18,
                12,
                18,
                12 + MediaQuery.of(context).padding.bottom,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.96),
                border: const Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _isInviting ? null : _inviteToVideoCall,
                        icon: _isInviting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.videocam_rounded, color: Colors.white, size: 22),
                        label: Text(
                          _isInviting ? 'Sending Invite...' : 'Invite to Video Call',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: LinkUpTheme.primaryTeal,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: 'Check out $name on LinkUp!'));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Profile link copied')),
                      );
                    },
                    icon: const Icon(Icons.share_rounded, color: LinkUpTheme.darkSlate),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleGlassButton({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: LinkUpTheme.darkSlate,
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 18, color: LinkUpTheme.primaryTeal),
        const SizedBox(width: 10),
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF64748B),
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: LinkUpTheme.darkSlate,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeroFallback(String name) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'M';
    return Container(
      decoration: const BoxDecoration(gradient: LinkUpTheme.primaryGradient),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 64,
          fontWeight: FontWeight.w900,
          color: Colors.white,
        ),
      ),
    );
  }
}
