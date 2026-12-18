import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/creator_detail_screen.dart';
import 'package:version1/screens/notification_center_screen.dart';
import 'package:version1/screens/user_dating_profile_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';

class CreatorStudioScreen extends StatefulWidget {
  final int initialTabIndex;
  const CreatorStudioScreen({super.key, this.initialTabIndex = 0});

  @override
  State<CreatorStudioScreen> createState() => _CreatorStudioScreenState();
}

class _CreatorStudioScreenState extends State<CreatorStudioScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _isLoading = true;
  String? _loadError;
  Map<String, dynamic>? _studioData;
  bool _isOnline = true;
  bool _isTogglingOnline = false;

  // Boost Profile & Happy Hour state
  bool _isBoostActive = false;
  int _boostRemainingSeconds = 0;
  int _happyHourRemainingSeconds = 0;
  int _currentVideoRate = 50;
  Timer? _promoTimer;
  List<Map<String, dynamic>> _withdrawals = [];
  List<Map<String, dynamic>> _pendingCallRequests = [];
  final Set<String> _processingRequestIds = {};
  StreamSubscription<Map<String, dynamic>>? _callRequestSub;
  StreamSubscription<Map<String, dynamic>>? _callEndedSub;
  StreamSubscription<Map<String, dynamic>>? _walletUpdateSub;

  // Track invited users in current session
  final Set<String> _invitedUserIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _loadStudioStats();

    AppState.instance.addListener(_onAppStateChanged);
    _callRequestSub = AppState.instance.callRequestEventStream.listen((_) {
      if (mounted) _loadStudioStats(silent: true);
    });
    _callEndedSub = AppState.instance.callEndedStream.listen((_) {
      if (mounted) _loadStudioStats(silent: true);
    });
    _walletUpdateSub = AppState.instance.walletUpdateStream.listen((_) {
      if (mounted) _loadStudioStats(silent: true);
    });
  }

  void _onAppStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_onAppStateChanged);
    _callRequestSub?.cancel();
    _callEndedSub?.cancel();
    _walletUpdateSub?.cancel();
    _promoTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  void _startPromoCountdown() {
    _promoTimer?.cancel();
    if (_boostRemainingSeconds <= 0 && _happyHourRemainingSeconds <= 0) return;
    _promoTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        if (_boostRemainingSeconds > 0) {
          _boostRemainingSeconds--;
          if (_boostRemainingSeconds == 0) _isBoostActive = false;
        }
        if (_happyHourRemainingSeconds > 0) {
          _happyHourRemainingSeconds--;
        }
        if (_boostRemainingSeconds <= 0 && _happyHourRemainingSeconds <= 0) {
          t.cancel();
        }
      });
    });
  }

  Future<void> _loadStudioStats({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    final appState = AppState.instance;
    final userId = appState.backendUserId;

    if (userId == null) {
      setState(() {
        _isLoading = false;
        _loadError = 'Please sign in to access Creator Studio.';
      });
      return;
    }

    final results = await Future.wait([
      ApiService.instance.fetchCreatorStudioStats(userId),
      ApiService.instance.fetchCreatorMeStatus(),
      ApiService.instance.fetchWithdrawals(),
      ApiService.instance.fetchCreatorCallRequests(),
    ]);
    if (!mounted) return;

    final res = results[0] as Map<String, dynamic>;
    final statusRes = results[1] as Map<String, dynamic>;
    final withdrawRes = results[2] as Map<String, dynamic>;
    final pendingRequests = results[3] as List<Map<String, dynamic>>;

    setState(() {
      _pendingCallRequests = pendingRequests;
    });

    if (res['success'] == true && res['data'] != null) {
      final data = res['data'] as Map<String, dynamic>;
      final rates = data['rates'] as Map<String, dynamic>?;
      setState(() {
        _studioData = data;
        _loadError = null;
        _isOnline = data['isOnline'] == true;
        if (rates != null && rates['videoCallPrice'] != null) {
          _currentVideoRate = (rates['videoCallPrice'] as num?)?.toInt() ?? _currentVideoRate;
        }
      });
    } else if (_studioData == null) {
      setState(() {
        _loadError = res['error']?.toString() ?? 'Could not load Creator Studio stats.';
      });
    }

    if (statusRes['success'] == true) {
      setState(() {
        _isBoostActive = statusRes['isBoosted'] == true;
        _boostRemainingSeconds = (statusRes['boostRemainingSeconds'] as num?)?.toInt() ?? 0;
        _happyHourRemainingSeconds = (statusRes['happyHourRemainingSeconds'] as num?)?.toInt() ?? 0;
      });
      _startPromoCountdown();
    }

    if (withdrawRes['success'] == true && withdrawRes['withdrawals'] is List) {
      setState(() {
        _withdrawals = (withdrawRes['withdrawals'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    }

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _toggleOnlineStatus(bool value) async {
    final userId = AppState.instance.backendUserId;
    if (userId == null) return;

    setState(() {
      _isTogglingOnline = true;
      _isOnline = value;
    });

    final success = await ApiService.instance.toggleCreatorOnlineStatus(userId, value);
    if (!mounted) return;
    setState(() => _isTogglingOnline = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value ? 'You are now Online and accepting 1-on-1 video calls.' : 'You are now Offline. Calls paused.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: value ? LinkUpTheme.primaryTeal : const Color(0xFF4B5563),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      setState(() => _isOnline = !value);
    }
  }

  Future<void> _toggleBoost() async {
    final res = await ApiService.instance.toggleCreatorBoost();
    if (!mounted) return;

    if (res['success'] == true) {
      setState(() {
        _isBoostActive = res['isBoosted'] == true;
        _boostRemainingSeconds = (res['remainingSeconds'] as num?)?.toInt() ?? 0;
      });
      _startPromoCountdown();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.bolt_rounded, color: Colors.amber, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isBoostActive
                      ? 'Profile Boosted (${AppState.instance.boostDurationMinutes} min). Featured at top of Discover.'
                      : 'Profile Boost ended.',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          backgroundColor: _isBoostActive ? LinkUpTheme.darkSlate : const Color(0xFF4B5563),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['error']?.toString() ?? 'Could not activate Boost.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _inviteFanToVideoCall(Map<String, dynamic> fan) async {
    final creatorUserId = AppState.instance.backendUserId;
    final targetUserId = fan['userId']?.toString() ?? fan['id']?.toString() ?? '';
    final targetName = fan['name']?.toString() ?? 'LinkUp Member';

    if (creatorUserId == null || creatorUserId.isEmpty || targetUserId.isEmpty) return;

    setState(() => _invitedUserIds.add(targetUserId));

    final res = await ApiService.instance.inviteUserToCall(
      creatorUserId: creatorUserId,
      targetUserId: targetUserId,
      callType: 'VIDEO',
    );

    if (!mounted) return;

    if (res['success'] == true && res['callId'] != null) {
      final avatar = CreatorModel.sanitizeImageUrl(fan['avatar']?.toString() ?? '');
      final ratePerMin = (res['ratePerMin'] is int)
          ? res['ratePerMin'] as int
          : _currentVideoRate;

      final targetAsCreator = CreatorModel(
        id: targetUserId,
        userId: targetUserId,
        name: targetName,
        age: (fan['age'] is int) ? fan['age'] as int : int.tryParse('${fan['age'] ?? 22}') ?? 22,
        photoUrl: avatar,
        diamondsPerMin: ratePerMin,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ringing $targetName for a 1-on-1 Video Call...',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: LinkUpTheme.primaryTeal,
          behavior: SnackBarBehavior.floating,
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
            agoraAppId: res['agoraAppId']?.toString(),
            agoraChannel: res['agoraChannel']?.toString(),
            agoraToken: res['agoraToken']?.toString(),
            startedAt: res['startedAt'] != null ? DateTime.tryParse(res['startedAt'].toString()) : null,
            endsAt: res['endsAt'] != null ? DateTime.tryParse(res['endsAt'].toString()) : null,
            serverNow: res['serverNow'] != null ? DateTime.tryParse(res['serverNow'].toString()) : null,
          ),
        ),
      );
    } else {
      setState(() => _invitedUserIds.remove(targetUserId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['error']?.toString() ?? 'Could not send video call invite.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _resolveCreatorPhoto(AppState appState) {
    final candidates = [
      _studioData?['photoUrl']?.toString() ?? '',
      appState.userPhoto,
      if (appState.userProfile.galleryPhotos.isNotEmpty) appState.userProfile.galleryPhotos.first,
    ];
    for (final raw in candidates) {
      final clean = CreatorModel.sanitizeImageUrl(raw);
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppState.instance;
    final name = (_studioData?['name']?.toString().isNotEmpty == true)
        ? _studioData!['name'].toString()
        : (appState.userName.isNotEmpty ? appState.userName : 'Creator');
    final profession = _studioData?['profession']?.toString() ?? 'Official LinkUp Creator';
    final photoUrl = _resolveCreatorPhoto(appState);
    final stats = _studioData?['stats'] as Map<String, dynamic>?;

    // 100% Real-Time Stats (Zero Dummy Fallbacks)
    final int coinsEarned = (stats?['creatorCoinsEarned'] is int)
        ? stats!['creatorCoinsEarned'] as int
        : int.tryParse('${stats?['creatorCoinsEarned'] ?? 0}') ?? 0;
    final int availableBalance = (stats?['availableBalance'] as num?)?.toInt() ?? coinsEarned;
    final String availableInr = (availableBalance * AppState.instance.withdrawRateInrPerCoin).toStringAsFixed(2);
    final String inrEarned = stats?['totalEarningsInr']?.toString() ?? '0.00';
    final int totalCalls = (stats?['totalCalls'] is int)
        ? stats!['totalCalls'] as int
        : int.tryParse('${stats?['totalCalls'] ?? 0}') ?? 0;
    final int profileLikes = (stats?['profileLikes'] is int)
        ? stats!['profileLikes'] as int
        : int.tryParse('${stats?['profileLikes'] ?? 0}') ?? 0;
    final int reviewCount = (stats?['reviewCount'] is int)
        ? stats!['reviewCount'] as int
        : int.tryParse('${stats?['reviewCount'] ?? 0}') ?? 0;
    final String ratingLabel = reviewCount > 0 ? '${stats?['rating'] ?? 5.0} / 5.0' : 'New';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: LinkUpTheme.darkSlate, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: LinkUpTheme.primaryTeal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.auto_awesome_rounded, color: LinkUpTheme.primaryTeal, size: 16),
            ),
            const SizedBox(width: 8),
            Text(
              'Creator Studio',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: LinkUpTheme.darkSlate,
              ),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded, color: LinkUpTheme.darkSlate),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NotificationCenterScreen()),
                ),
                tooltip: 'Notifications',
              ),
              if (appState.unreadNotificationCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      appState.unreadNotificationCount > 99
                          ? '99+'
                          : '${appState.unreadNotificationCount}',
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: LinkUpTheme.primaryTeal),
            onPressed: _loadStudioStats,
            tooltip: 'Refresh Stats',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: LinkUpTheme.primaryTeal))
          : _loadError != null && _studioData == null
              ? RefreshIndicator(
                  onRefresh: () => _loadStudioStats(),
                  color: LinkUpTheme.primaryTeal,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 80),
                      const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFDC2626)),
                      const SizedBox(height: 14),
                      Text(
                        'Unable to Load Creator Studio',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _loadError!,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Center(
                        child: ElevatedButton.icon(
                          onPressed: () => _loadStudioStats(),
                          icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                          label: const Text('Retry', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: LinkUpTheme.primaryTeal,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
              onRefresh: _loadStudioStats,
              color: LinkUpTheme.primaryTeal,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                children: [
                  // 1. Home-Screen Style White Creator Header Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            // Avatar with Home-Screen Teal Ring
                            Stack(
                              children: [
                                Container(
                                  width: 62,
                                  height: 62,
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: LinkUpTheme.primaryTeal, width: 2.2),
                                  ),
                                  child: ClipOval(
                                    child: photoUrl.isNotEmpty
                                        ? AppImage(
                                            path: photoUrl,
                                            width: 58,
                                            height: 58,
                                            fit: BoxFit.cover,
                                            errorWidget: _buildAvatarFallback(name),
                                          )
                                        : _buildAvatarFallback(name),
                                  ),
                                ),
                                Positioned(
                                  bottom: 2,
                                  right: 2,
                                  child: Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: _isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 2),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 14),
                            // Creator Info
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w900,
                                            color: LinkUpTheme.darkSlate,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      const Icon(Icons.verified_rounded, color: Color(0xFF2563EB), size: 17),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    profession,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      color: const Color(0xFF64748B),
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 7),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: LinkUpTheme.palePink,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'VERIFIED CREATOR',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: LinkUpTheme.primaryTeal,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () {
                                          final rates = _studioData?['rates'] as Map<String, dynamic>?;
                                          final gallery = <String>{
                                            if (photoUrl.isNotEmpty) photoUrl,
                                            ...appState.userProfile.galleryPhotos
                                                .map(CreatorModel.sanitizeImageUrl)
                                                .where((p) => p.isNotEmpty),
                                          }.toList();
                                          final previewModel = CreatorModel(
                                            id: _studioData?['creatorId']?.toString() ??
                                                appState.backendUserId ??
                                                'self_preview',
                                            userId: _studioData?['userId']?.toString() ??
                                                appState.backendUserId,
                                            name: name,
                                            age: appState.userProfile.age,
                                            photoUrl: photoUrl,
                                            galleryPhotos: gallery,
                                            isOnline: _isOnline,
                                            isVerified: true,
                                            isActive: true,
                                            bio: appState.userBio,
                                            profession: profession,
                                            location: appState.userCity.isNotEmpty
                                                ? appState.userCity
                                                : 'India',
                                            rating: (stats?['rating'] as num?)?.toDouble() ?? 0.0,
                                            reviewCount: reviewCount,
                                            likesCount: profileLikes,
                                            followers: '${stats?['followers'] ?? 0}',
                                            tier: _studioData?['tier']?.toString() ?? 'VIP',
                                            videoCallPrice: (rates?['videoCallPrice'] as num?)?.toInt() ?? _currentVideoRate,
                                            voiceCallPrice: (rates?['voiceCallPrice'] as num?)?.toInt() ?? 30,
                                            photoPrice: (rates?['photoPrice'] as num?)?.toInt() ?? 100,
                                            effectiveRatePerMin:
                                                (rates?['videoCallPrice'] as num?)?.toInt() ?? _currentVideoRate,
                                            originalRatePerMin:
                                                (rates?['videoCallPrice'] as num?)?.toInt() ?? _currentVideoRate,
                                            isBoosted: _isBoostActive,
                                            isHappyHour: _happyHourRemainingSeconds > 0,
                                          );
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => CreatorDetailScreen(
                                                creator: previewModel,
                                                isPreview: true,
                                              ),
                                            ),
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF0FAF8),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFF99E2D8)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.visibility_rounded,
                                                size: 12,
                                                color: LinkUpTheme.primaryTeal,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Preview as Fan',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: LinkUpTheme.primaryTeal,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: _toggleBoost,
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: _isBoostActive
                                                ? LinkUpTheme.primaryTeal
                                                : const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: _isBoostActive
                                                  ? LinkUpTheme.primaryTeal
                                                  : const Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.bolt_rounded,
                                                size: 12,
                                                color: _isBoostActive ? Colors.white : const Color(0xFFF59E0B),
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                _isBoostActive ? 'BOOST ACTIVE' : 'BOOST (30m)',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: _isBoostActive ? Colors.white : LinkUpTheme.darkSlate,
                                                ),
                                              ),
                                            ],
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
                        const SizedBox(height: 14),
                        const Divider(color: Color(0xFFF1F5F9), height: 1),
                        const SizedBox(height: 12),
                        // Live Call Availability Toggle
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: _isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _isOnline
                                          ? 'Online  |  Accepting Video Calls'
                                          : 'Offline  |  Calls Paused',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: LinkUpTheme.darkSlate,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Switch.adaptive(
                              value: _isOnline,
                              activeTrackColor: LinkUpTheme.primaryTeal,
                              onChanged: _isTogglingOnline ? null : _toggleOnlineStatus,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 2. Real-Time Stats Grid (Zero Dummy Values)
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.monetization_on_rounded,
                          iconColor: const Color(0xFF10B981),
                          label: 'Total Lifetime Earned',
                          value: '$coinsEarned Coins',
                          subValue: 'INR $inrEarned • Avail: $availableBalance',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.videocam_rounded,
                          iconColor: const Color(0xFF3B82F6),
                          label: 'Video Calls',
                          value: '$totalCalls Sessions',
                          subValue: '70% creator split',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.favorite_rounded,
                          iconColor: const Color(0xFFEC4899),
                          label: 'Profile Likes',
                          value: '$profileLikes Likes',
                          subValue: 'Real user likes',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.star_rounded,
                          iconColor: const Color(0xFFF59E0B),
                          label: 'Creator Rating',
                          value: ratingLabel,
                          subValue: reviewCount > 0 ? '$reviewCount reviews' : 'No reviews yet',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // 3. Clean Non-Truncated Pill Tab Bar
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      dividerColor: Colors.transparent,
                      dividerHeight: 0,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: LinkUpTheme.primaryTeal,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      labelColor: Colors.white,
                      unselectedLabelColor: const Color(0xFF64748B),
                      labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w800),
                      unselectedLabelStyle: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w700),
                      tabs: [
                        Tab(
                          text: _pendingCallRequests.isNotEmpty
                              ? 'Calls (${_pendingCallRequests.length})'
                              : 'Calls',
                          icon: const Icon(Icons.call_received_rounded, size: 16),
                        ),
                        const Tab(text: 'Fans & Likes', icon: Icon(Icons.favorite_outline_rounded, size: 16)),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Tab Views
                  SizedBox(
                    height: 440,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildCallersTab(),
                        _buildLikesTab(),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Payout UPI Box
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: LinkUpTheme.palePink,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.account_balance_rounded, color: LinkUpTheme.primaryTeal, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Available for Withdrawal • $availableBalance Coins (₹$availableInr)',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  color: const Color(0xFF64748B),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _studioData?['payoutUpiId']?.isNotEmpty == true
                                    ? _studioData!['payoutUpiId']
                                    : 'Add UPI ID for Instant Payout',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: LinkUpTheme.darkSlate,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () => _showWithdrawModal(availableBalance, availableInr),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: LinkUpTheme.primaryTeal,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(
                            'Withdraw',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_withdrawals.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Withdrawal History',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: LinkUpTheme.darkSlate,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._withdrawals.take(10).map((w) {
                            final status = w['status']?.toString() ?? 'PENDING';
                            final coins = (w['coins'] as num?)?.toInt() ?? 0;
                            final inr = w['amountInr']?.toString() ?? '0';
                            final utr = w['utr']?.toString();
                            final reason = w['rejectReason']?.toString();
                            final statusColor = status == 'PAID'
                                ? const Color(0xFF059669)
                                : status == 'REJECTED'
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFD97706);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '$coins Coins (₹$inr)',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: LinkUpTheme.darkSlate,
                                          ),
                                        ),
                                        Text(
                                          utr != null && utr.isNotEmpty
                                              ? 'UTR: $utr'
                                              : (reason != null && reason.isNotEmpty ? 'Reason: $reason' : (w['upiId']?.toString() ?? '')),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            color: const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      status,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 30),
                ],
              ),
            ),
    );
  }

  Future<void> _acceptCallRequest(Map<String, dynamic> req) async {
    final requestId = req['id']?.toString() ?? '';
    if (requestId.isEmpty || _processingRequestIds.contains(requestId)) return;

    final durationMinutes = (req['durationMinutes'] as num?)?.toInt();
    setState(() => _processingRequestIds.add(requestId));
    final res = await ApiService.instance.acceptCreatorCallRequest(
      requestId,
      durationMinutes: durationMinutes,
    );
    if (!mounted) return;
    setState(() => _processingRequestIds.remove(requestId));

    if (res['success'] == true && res['callId'] != null) {
      setState(() {
        _pendingCallRequests.removeWhere((r) => r['id']?.toString() == requestId);
      });
      final userMap = (req['user'] is Map) ? Map<String, dynamic>.from(req['user'] as Map) : <String, dynamic>{};
      final targetId = res['targetUserId']?.toString() ?? userMap['id']?.toString() ?? '';
      final targetName = res['targetUserName']?.toString() ?? userMap['name']?.toString() ?? 'LinkUp Member';
      final targetPhoto = CreatorModel.sanitizeImageUrl(
        res['targetUserPhoto']?.toString() ?? userMap['photoUrl']?.toString() ?? '',
      );
      final targetAge = (userMap['age'] as num?)?.toInt() ?? 22;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ActiveCallScreen(
            creator: CreatorModel(
              id: targetId,
              userId: targetId,
              name: targetName,
              age: targetAge,
              photoUrl: targetPhoto,
              diamondsPerMin: (res['ratePerMin'] as num?)?.toInt() ?? _currentVideoRate,
            ),
            isVideoCall: true,
            callId: res['callId'].toString(),
            isCaller: false,
            agoraAppId: res['agoraAppId']?.toString(),
            agoraChannel: res['agoraChannel']?.toString(),
            agoraToken: res['agoraToken']?.toString(),
            startedAt: res['startedAt'] != null ? DateTime.tryParse(res['startedAt'].toString()) : null,
            endsAt: res['endsAt'] != null ? DateTime.tryParse(res['endsAt'].toString()) : null,
            serverNow: res['serverNow'] != null ? DateTime.tryParse(res['serverNow'].toString()) : null,
            initialDurationSeconds: durationMinutes != null ? durationMinutes * 60 : null,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['error']?.toString() ?? 'Could not accept call request'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _declineCallRequest(String requestId) async {
    if (requestId.isEmpty || _processingRequestIds.contains(requestId)) return;
    setState(() => _processingRequestIds.add(requestId));
    final ok = await ApiService.instance.declineCreatorCallRequest(requestId);
    if (!mounted) return;
    setState(() {
      _processingRequestIds.remove(requestId);
      if (ok) {
        _pendingCallRequests.removeWhere((r) => r['id']?.toString() == requestId);
      }
    });
  }

  String _formatRelativeTime(String? iso) {
    if (iso == null || iso.isEmpty) return 'Just now';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return 'Just now';
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // ---------------------------------------------------------------------------
  // Tab 1: Call Requests & History
  // ---------------------------------------------------------------------------
  Widget _buildCallersTab() {
    final recent = (_studioData?['recentCallers'] as List<dynamic>?) ?? [];

    if (_pendingCallRequests.isEmpty && recent.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.videocam_outlined, size: 36, color: Color(0xFF3B82F6)),
              ),
              const SizedBox(height: 12),
              Text(
                'No Call Requests Yet',
                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800, color: LinkUpTheme.darkSlate),
              ),
              const SizedBox(height: 4),
              Text(
                'When a user requests a video call, it will appear here to Accept or Decline.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      children: [
        if (_pendingCallRequests.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Pending Call Requests (${_pendingCallRequests.length})',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.primaryTeal,
              ),
            ),
          ),
          ..._pendingCallRequests.map((req) {
            final requestId = req['id']?.toString() ?? '';
            final userMap = (req['user'] is Map) ? Map<String, dynamic>.from(req['user'] as Map) : <String, dynamic>{};
            final userName = userMap['name']?.toString() ?? 'LinkUp Member';
            final userAge = (userMap['age'] as num?)?.toInt() ?? 22;
            final userCity = userMap['city']?.toString() ?? '';
            final userPhoto = CreatorModel.sanitizeImageUrl(userMap['photoUrl']?.toString() ?? '');
            final isBusy = _processingRequestIds.contains(requestId);
            final timeAgo = _formatRelativeTime(req['createdAt']?.toString());

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: LinkUpTheme.primaryTeal.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          final uid = userMap['id']?.toString() ?? '';
                          if (uid.isNotEmpty) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => UserDatingProfileScreen(fan: {'userId': uid})),
                            );
                          }
                        },
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: const Color(0xFFCCFBF1),
                          child: ClipOval(
                            child: userPhoto.isNotEmpty
                                ? AppImage(
                                    path: userPhoto,
                                    width: 44,
                                    height: 44,
                                    fit: BoxFit.cover,
                                    errorWidget: _buildAvatarFallback(userName),
                                  )
                                : _buildAvatarFallback(userName),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '$userName, $userAge',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: LinkUpTheme.darkSlate,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${(req['durationMinutes'] as num?)?.toInt() ?? 3} Mins',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF047857),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              userCity.isNotEmpty ? '$userCity • $timeAgo' : timeAgo,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                color: const Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isBusy ? null : () => _declineCallRequest(requestId),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF64748B),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          child: Text(
                            'Decline',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: isBusy ? null : () => _acceptCallRequest(req),
                          icon: isBusy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.videocam_rounded, size: 16, color: Colors.white),
                          label: Text(
                            isBusy ? 'Connecting...' : 'Accept & Ring',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: LinkUpTheme.primaryTeal,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Recent Completed Calls',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
        ...recent.map((raw) {
          final c = raw as Map<String, dynamic>;
          final callerName = c['callerName']?.toString() ?? 'LinkUp User';
          final callerAvatar = CreatorModel.sanitizeImageUrl(c['callerAvatar']?.toString() ?? '');
          final duration = c['durationFormatted']?.toString() ?? '0m 0s';
          final coins = c['coinsEarned'] ?? 0;
          final callType = c['callType']?.toString() ?? 'VIDEO';

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 21,
                  backgroundColor: const Color(0xFFE0F2FE),
                  child: ClipOval(
                    child: callerAvatar.isNotEmpty
                        ? AppImage(
                            path: callerAvatar,
                            width: 42,
                            height: 42,
                            fit: BoxFit.cover,
                            errorWidget: _buildAvatarFallback(callerName),
                          )
                        : _buildAvatarFallback(callerName),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        callerName,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            callType == 'VIDEO' ? Icons.videocam_rounded : Icons.call_rounded,
                            size: 13,
                            color: const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$callType Call  |  $duration',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '+$coins Coins',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF059669),
                      ),
                    ),
                    Text(
                      'Earned',
                      style: GoogleFonts.plusJakartaSans(fontSize: 10, color: const Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Real-Time Deduplicated Fans & Likes (Opens Full Dating Profile)
  // ---------------------------------------------------------------------------
  Widget _buildLikesTab() {
    final appState = AppState.instance;
    final localFans = appState.creatorFansActivity;
    final backendFans = (_studioData?['recentFans'] as List<dynamic>?) ?? [];

    final Map<String, Map<String, dynamic>> deduped = {};

    for (final f in localFans) {
      final uid = f['userId']?.toString() ?? f['id']?.toString() ?? '';
      if (uid.isNotEmpty) {
        deduped[uid] = Map<String, dynamic>.from(f);
      }
    }

    for (final item in backendFans) {
      if (item is Map<String, dynamic>) {
        final uid = item['userId']?.toString() ?? item['id']?.toString() ?? '';
        if (uid.isNotEmpty && !deduped.containsKey(uid)) {
          deduped[uid] = Map<String, dynamic>.from(item);
        }
      }
    }

    final fanList = deduped.values.toList();

    if (fanList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFFDF2F8),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.favorite_outline_rounded, size: 36, color: Color(0xFFEC4899)),
              ),
              const SizedBox(height: 12),
              Text(
                'No Fan Activity Yet',
                style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800, color: LinkUpTheme.darkSlate),
              ),
              const SizedBox(height: 6),
              Text(
                'Real users who like or follow your profile will appear here in real-time.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    final videoRate = _currentVideoRate;

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      itemCount: fanList.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final f = fanList[index];
        final name = f['name']?.toString() ?? 'LinkUp Member';
        final age = f['age']?.toString() ?? '';
        final city = f['city']?.toString() ?? 'India';
        final type = f['type']?.toString() ?? 'Liked your profile';
        final action = f['action']?.toString() ?? 'like';
        final time = f['time']?.toString() ?? 'Just now';
        final avatar = CreatorModel.sanitizeImageUrl(f['avatar']?.toString() ?? '');
        final userId = f['userId']?.toString() ?? f['id']?.toString() ?? name;
        final isFollow = action == 'follow' || type.toLowerCase().contains('follow');
        final hasInvited = _invitedUserIds.contains(userId);

        return InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => UserDatingProfileScreen(
                  fan: f,
                  videoRatePerMin: videoRate,
                ),
              ),
            );
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 23,
                      backgroundColor: isFollow ? const Color(0xFFCCFBF1) : const Color(0xFFFDF2F8),
                      child: ClipOval(
                        child: avatar.isNotEmpty
                            ? AppImage(
                                path: avatar,
                                width: 46,
                                height: 46,
                                fit: BoxFit.cover,
                                errorWidget: _buildAvatarFallback(name),
                              )
                            : _buildAvatarFallback(name),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: isFollow ? LinkUpTheme.primaryTeal : const Color(0xFFEC4899),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isFollow ? Icons.person_add_rounded : Icons.favorite_rounded,
                          size: 9,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              age.isNotEmpty ? '$name, $age' : name,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: LinkUpTheme.darkSlate,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              time,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 9.5,
                                color: const Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$type  |  $city',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: const Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _inviteFanToVideoCall(f),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: hasInvited ? const Color(0xFFE2E8F0) : LinkUpTheme.primaryTeal,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_rounded,
                          size: 14,
                          color: hasInvited ? const Color(0xFF64748B) : Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          hasInvited ? 'Invited' : 'Call',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: hasInvited ? const Color(0xFF64748B) : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Payout Instant UPI Modal
  // ---------------------------------------------------------------------------
  void _showWithdrawModal(int availableCoins, String availableInr) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _WithdrawModalSheet(
        initialUpiId: _studioData?['payoutUpiId']?.toString() ?? '',
        availableCoins: availableCoins,
        availableInr: availableInr,
        onSubmitted: () {
          _loadStudioStats();
          AppState.instance.syncWalletFromBackend();
        },
      ),
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required String subValue,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: LinkUpTheme.darkSlate,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subValue,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarFallback(String name) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'C';
    return Container(
      color: LinkUpTheme.primaryTeal,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: GoogleFonts.plusJakartaSans(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
      ),
    );
  }
}

class _WithdrawModalSheet extends StatefulWidget {
  final String initialUpiId;
  final int availableCoins;
  final String availableInr;
  final VoidCallback onSubmitted;

  const _WithdrawModalSheet({
    required this.initialUpiId,
    required this.availableCoins,
    required this.availableInr,
    required this.onSubmitted,
  });

  @override
  State<_WithdrawModalSheet> createState() => _WithdrawModalSheetState();
}

class _WithdrawModalSheetState extends State<_WithdrawModalSheet> {
  late final TextEditingController _upiController;
  late final TextEditingController _amountController;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _upiController = TextEditingController(text: widget.initialUpiId);
    _amountController = TextEditingController(text: widget.availableInr);
  }

  @override
  void dispose() {
    _upiController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Widget _buildWithdrawChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF334155),
        ),
      ),
      backgroundColor: const Color(0xFFF1F5F9),
      side: const BorderSide(color: Color(0xFFE2E8F0)),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).padding.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF10B981), size: 24),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Instant UPI Payout',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    Text(
                      'Direct transfer to GPay / PhonePe / Paytm',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: const Color(0xFF64748B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Available for Withdrawal',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.availableCoins} Coins',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'INR ${widget.availableInr}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF047857),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'UPI ID (VPA)',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _upiController,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: LinkUpTheme.darkSlate,
              ),
              decoration: InputDecoration(
                hintText: 'e.g. yourname@okhdfcbank',
                hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF94A3B8)),
                prefixIcon: const Icon(Icons.alternate_email_rounded, color: LinkUpTheme.primaryTeal, size: 18),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: LinkUpTheme.primaryTeal, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Withdrawal Amount (INR)',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: LinkUpTheme.primaryTeal,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.currency_rupee_rounded, color: LinkUpTheme.primaryTeal, size: 18),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: LinkUpTheme.primaryTeal, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                _buildWithdrawChip('${AppState.instance.minWithdrawInr}', () => setState(() => _amountController.text = '${AppState.instance.minWithdrawInr}')),
                _buildWithdrawChip('1000', () => setState(() => _amountController.text = '1000')),
                _buildWithdrawChip('All (${widget.availableInr})', () => setState(() => _amountController.text = widget.availableInr)),
              ],
            ),
            const SizedBox(height: 14),
            Builder(
              builder: (_) {
                final amtInr = double.tryParse(_amountController.text.trim()) ?? 0;
                final rate = AppState.instance.withdrawRateInrPerCoin;
                final coins = rate > 0 ? (amtInr / rate).round() : 0;
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '$coins Coins × ₹${rate.toStringAsFixed(2)}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF475569),
                            ),
                          ),
                          Text(
                            '₹${amtInr.toStringAsFixed(2)}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: LinkUpTheme.darkSlate,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Payout Processing Fee',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF475569),
                            ),
                          ),
                          Text(
                            '₹0.00',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F766E),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isSubmitting
                    ? null
                    : () async {
                        final upi = _upiController.text.trim();
                        final amtInr = double.tryParse(_amountController.text.trim()) ?? 0;
                        final rate = AppState.instance.withdrawRateInrPerCoin;
                        final coins = rate > 0 ? (amtInr / rate).round() : 0;
                        if (upi.isEmpty || !upi.contains('@')) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Please enter a valid UPI ID (e.g. name@upi)',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                              ),
                              backgroundColor: const Color(0xFFEF4444),
                            ),
                          );
                          return;
                        }
                        if (coins <= 0 || amtInr < AppState.instance.minWithdrawInr) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Minimum withdrawal is ₹${AppState.instance.minWithdrawInr}',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                              ),
                              backgroundColor: const Color(0xFFEF4444),
                            ),
                          );
                          return;
                        }
                        setState(() => _isSubmitting = true);
                        final res = await ApiService.instance.requestWithdrawal(
                          coins: coins,
                          upiId: upi,
                        );
                        if (!mounted) return;
                        if (res['success'] == true) {
                          final messenger = ScaffoldMessenger.of(this.context);
                          Navigator.pop(this.context);
                          widget.onSubmitted();
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Withdrawal request of $coins Coins (₹${amtInr.toStringAsFixed(0)}) submitted to $upi.',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                              ),
                              backgroundColor: const Color(0xFF059669),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } else {
                          setState(() => _isSubmitting = false);
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res['error']?.toString() ?? 'Withdrawal failed.',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                              ),
                              backgroundColor: const Color(0xFFEF4444),
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(
                        'Confirm & Withdraw',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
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
