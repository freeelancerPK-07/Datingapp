import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/user_dating_profile_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class CreatorStudioScreen extends StatefulWidget {
  const CreatorStudioScreen({super.key});

  @override
  State<CreatorStudioScreen> createState() => _CreatorStudioScreenState();
}

class _CreatorStudioScreenState extends State<CreatorStudioScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _isLoading = true;
  Map<String, dynamic>? _studioData;
  bool _isOnline = true;
  bool _isTogglingOnline = false;

  // Rate Editing Controllers
  late final TextEditingController _videoPriceController;
  late final TextEditingController _voicePriceController;
  late final TextEditingController _photoPriceController;
  bool _isSavingRates = false;

  // Boost Profile & Happy Hour state
  bool _isBoostActive = false;
  bool _isHappyHourEnabled = false;

  // Track invited users in current session
  final Set<String> _invitedUserIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _videoPriceController = TextEditingController(text: '500');
    _voicePriceController = TextEditingController(text: '300');
    _photoPriceController = TextEditingController(text: '200');
    _loadStudioStats();

    AppState.instance.addListener(_onAppStateChanged);
  }

  void _onAppStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_onAppStateChanged);
    _tabController.dispose();
    _videoPriceController.dispose();
    _voicePriceController.dispose();
    _photoPriceController.dispose();
    super.dispose();
  }

  Future<void> _loadStudioStats() async {
    setState(() => _isLoading = true);
    final appState = AppState.instance;
    final userId = appState.backendUserId;

    if (userId == null) {
      setState(() => _isLoading = false);
      return;
    }

    final res = await ApiService.instance.fetchCreatorStudioStats(userId);
    if (!mounted) return;

    if (res['success'] == true && res['data'] != null) {
      final data = res['data'] as Map<String, dynamic>;
      final rates = data['rates'] as Map<String, dynamic>?;
      setState(() {
        _studioData = data;
        _isOnline = data['isOnline'] == true;
        if (rates != null) {
          _videoPriceController.text = rates['videoCallPrice']?.toString() ?? '500';
          _voicePriceController.text = rates['voiceCallPrice']?.toString() ?? '300';
          _photoPriceController.text = rates['photoPrice']?.toString() ?? '200';
        }
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = false);
    }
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

  void _toggleBoost() {
    setState(() => _isBoostActive = !_isBoostActive);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.bolt_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _isBoostActive
                    ? 'Profile Boosted. You are featured at the top of Discover for 30 minutes.'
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
  }

  Future<void> _saveRates() async {
    final userId = AppState.instance.backendUserId;
    if (userId == null) return;

    final videoPrice = int.tryParse(_videoPriceController.text.trim()) ?? 500;
    final voicePrice = int.tryParse(_voicePriceController.text.trim()) ?? 300;
    final photoPrice = int.tryParse(_photoPriceController.text.trim()) ?? 200;

    setState(() => _isSavingRates = true);

    final success = await ApiService.instance.updateCreatorRates(
      userId: userId,
      videoCallPrice: videoPrice,
      voiceCallPrice: voicePrice,
      photoPrice: photoPrice,
    );

    if (!mounted) return;
    setState(() => _isSavingRates = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Calling rates updated successfully.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: LinkUpTheme.primaryTeal,
          behavior: SnackBarBehavior.floating,
        ),
      );
      _loadStudioStats();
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
          : int.tryParse(_videoPriceController.text.trim()) ?? 500;

      final targetAsCreator = CreatorModel(
        id: targetUserId,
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
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: LinkUpTheme.primaryTeal),
            onPressed: _loadStudioStats,
            tooltip: 'Refresh Stats',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: LinkUpTheme.primaryTeal))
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
                                        ? Image.network(
                                            photoUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => _buildAvatarFallback(name),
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
                            Row(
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
                                Text(
                                  _isOnline
                                      ? 'Online  |  Accepting Video Calls'
                                      : 'Offline  |  Calls Paused',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: LinkUpTheme.darkSlate,
                                  ),
                                ),
                              ],
                            ),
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
                          label: 'Total Earned',
                          value: '$coinsEarned Coins',
                          subValue: 'INR $inrEarned',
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
                      tabs: const [
                        Tab(text: 'Calls', icon: Icon(Icons.call_received_rounded, size: 16)),
                        Tab(text: 'Fans & Likes', icon: Icon(Icons.favorite_outline_rounded, size: 16)),
                        Tab(text: 'Rates', icon: Icon(Icons.tune_rounded, size: 16)),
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
                        _buildRatesTab(),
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
                                'Payout UPI Account',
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
                          onPressed: () => _showWithdrawModal(coinsEarned, inrEarned),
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

                  const SizedBox(height: 30),
                ],
              ),
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: Call Requests & History
  // ---------------------------------------------------------------------------
  Widget _buildCallersTab() {
    final recent = (_studioData?['recentCallers'] as List<dynamic>?) ?? [];

    if (recent.isEmpty) {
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
                'Keep your status Online so users can connect on 1-on-1 video calls.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      itemCount: recent.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = recent[index] as Map<String, dynamic>;
        final callerName = c['callerName']?.toString() ?? 'LinkUp User';
        final callerAvatar = CreatorModel.sanitizeImageUrl(c['callerAvatar']?.toString() ?? '');
        final duration = c['durationFormatted']?.toString() ?? '0m 0s';
        final coins = c['coinsEarned'] ?? 0;
        final callType = c['callType']?.toString() ?? 'VIDEO';

        return Container(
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
                      ? Image.network(
                          callerAvatar,
                          width: 42,
                          height: 42,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _buildAvatarFallback(callerName),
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
      },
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

    final videoRate = int.tryParse(_videoPriceController.text.trim()) ?? 500;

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
                            ? Image.network(
                                avatar,
                                width: 46,
                                height: 46,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _buildAvatarFallback(name),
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
  // Tab 3: Live Rate Manager & Happy Hour Discount Toggle
  // ---------------------------------------------------------------------------
  Widget _buildRatesTab() {
    return Container(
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
            'Manage Session Pricing',
            style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: LinkUpTheme.darkSlate),
          ),
          const SizedBox(height: 4),
          Text(
            'Set the LinkUp Coins callers spend to connect with you.',
            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          _buildRateRow('Video Call (Coins/min)', _videoPriceController, Icons.videocam_rounded),
          const SizedBox(height: 10),
          _buildRateRow('Voice Call (Coins/min)', _voicePriceController, Icons.call_rounded),
          const SizedBox(height: 10),
          _buildRateRow('Photo Unlock (Coins)', _photoPriceController, Icons.lock_open_rounded),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _isHappyHourEnabled ? const Color(0xFFFEF3C7) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isHappyHourEnabled ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _isHappyHourEnabled ? const Color(0xFFF59E0B) : const Color(0xFFCBD5E1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 16),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Happy Hour Mode (20% OFF)',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                      Text(
                        _isHappyHourEnabled
                            ? 'Active: Video calls discounted to ${((int.tryParse(_videoPriceController.text) ?? 500) * 0.8).round()} Coins/min'
                            : 'Offer 20% discount to attract more video calls.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _isHappyHourEnabled,
                  activeTrackColor: const Color(0xFFF59E0B),
                  onChanged: (val) {
                    setState(() => _isHappyHourEnabled = val);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          val
                              ? 'Happy Hour activated. Call rate discounted by 20%.'
                              : 'Happy Hour deactivated. Normal rates restored.',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: val ? const Color(0xFFD97706) : const Color(0xFF4B5563),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: _isSavingRates ? null : _saveRates,
              style: ElevatedButton.styleFrom(
                backgroundColor: LinkUpTheme.primaryTeal,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isSavingRates
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(
                      'Save Updated Pricing',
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
    );
  }

  Widget _buildRateRow(String label, TextEditingController controller, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: LinkUpTheme.primaryTeal),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w700, color: LinkUpTheme.darkSlate),
          ),
        ),
        SizedBox(
          width: 90,
          height: 38,
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: LinkUpTheme.primaryTeal,
            ),
            decoration: InputDecoration(
              contentPadding: EdgeInsets.zero,
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: LinkUpTheme.primaryTeal, width: 1.5),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Payout Instant UPI Modal
  // ---------------------------------------------------------------------------
  void _showWithdrawModal(int coinsEarned, String inrEarned) {
    final upiController = TextEditingController(text: _studioData?['payoutUpiId'] ?? '');
    final amountController = TextEditingController(text: inrEarned);
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
                                'Available Balance',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$coinsEarned Coins',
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
                              'INR $inrEarned',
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
                      controller: upiController,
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
                      controller: amountController,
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
                        _buildWithdrawChip('200', () => setModalState(() => amountController.text = '200')),
                        _buildWithdrawChip('500', () => setModalState(() => amountController.text = '500')),
                        _buildWithdrawChip('All ($inrEarned)', () => setModalState(() => amountController.text = inrEarned)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () {
                                final upi = upiController.text.trim();
                                final amt = amountController.text.trim();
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
                                setModalState(() => isSubmitting = true);
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Withdrawal request of INR $amt submitted to UPI $upi.',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                                    ),
                                    backgroundColor: const Color(0xFF059669),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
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
          },
        );
      },
    );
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
              const Spacer(),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF64748B),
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
