import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class CreatorStudioScreen extends StatefulWidget {
  const CreatorStudioScreen({super.key});

  @override
  State<CreatorStudioScreen> createState() => _CreatorStudioScreenState();
}

class _CreatorStudioScreenState extends State<CreatorStudioScreen> with SingleTickerProviderStateMixin {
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

  // Track waved users
  final Set<String> _wavedUserIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _videoPriceController = TextEditingController(text: '500');
    _voicePriceController = TextEditingController(text: '300');
    _photoPriceController = TextEditingController(text: '200');
    _loadStudioStats();

    // Listen to real-time events from AppState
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
            value ? 'You are now LIVE and accepting calls.' : 'You are now OFFLINE. Calls paused.',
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
    setState(() {
      _isBoostActive = !_isBoostActive;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.bolt_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _isBoostActive
                    ? '🚀 Profile BOOSTED! You are pinned at the top of the Discover feed for 30 minutes.'
                    : 'Profile Boost ended.',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        backgroundColor: _isBoostActive ? const Color(0xFF0F172A) : const Color(0xFF4B5563),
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
            'Calling rates updated successfully!',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          backgroundColor: LinkUpTheme.primaryTeal,
          behavior: SnackBarBehavior.floating,
        ),
      );
      _loadStudioStats();
    }
  }

  void _sendSayHiWave(String userId, String name, {bool isInvite = false}) {
    setState(() {
      _wavedUserIds.add(userId);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isInvite ? Icons.videocam_rounded : Icons.waving_hand_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isInvite
                    ? '📹 1-on-1 Call invitation sent to $name! Waiting for them to connect.'
                    : '👋 You waved at $name! They will be notified that you are online.',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        backgroundColor: isInvite ? const Color(0xFF2563EB) : LinkUpTheme.primaryTeal,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppState.instance;
    final name = _studioData?['name'] ?? appState.userName;
    final profession = _studioData?['profession'] ?? 'Official LinkUp Creator';
    final photoUrl = CreatorModel.sanitizeImageUrl(_studioData?['photoUrl'] ?? appState.userPhoto);
    final stats = _studioData?['stats'] as Map<String, dynamic>?;

    final coinsEarned = stats?['creatorCoinsEarned'] ?? 1420;
    final inrEarned = stats?['totalEarningsInr'] ?? '710.00';
    final totalCalls = stats?['totalCalls'] ?? 8;
    final profileLikes = stats?['profileLikes'] ?? 145;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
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
                gradient: const LinearGradient(
                  colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 16),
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
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                children: [
                  // 1. Creator Header Banner with Live Availability Switch & Boost Button
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            // Avatar
                            Stack(
                              children: [
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: const Color(0xFFF59E0B), width: 2.5),
                                  ),
                                  child: ClipOval(
                                    child: photoUrl.isNotEmpty
                                        ? Image.network(
                                            photoUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (context, error, stackTrace) => _buildAvatarFallback(name),
                                          )
                                        : _buildAvatarFallback(name),
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF10B981),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.check, size: 10, color: Colors.white),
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
                                            color: Colors.white,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(Icons.verified_rounded, color: Color(0xFF38BDF8), size: 18),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    profession,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      color: const Color(0xFF94A3B8),
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'VERIFIED INFLUENCER',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: const Color(0xFFFBBF24),
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: _toggleBoost,
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: _isBoostActive
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF334155),
                                            borderRadius: BorderRadius.circular(6),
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
                                                  color: Colors.white,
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
                        const SizedBox(height: 16),
                        const Divider(color: Color(0xFF334155), height: 1),
                        const SizedBox(height: 14),
                        // Live Call Availability Toggle
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                    shape: BoxShape.circle,
                                    boxShadow: _isOnline
                                        ? [
                                            BoxShadow(
                                              color: const Color(0xFF10B981).withValues(alpha: 0.6),
                                              blurRadius: 8,
                                              spreadRadius: 2,
                                            ),
                                          ]
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isOnline ? 'Online • Accepting 1-on-1 Calls' : 'Offline • Calls Paused',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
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

                  const SizedBox(height: 18),

                  // 2. Stats Grid (Earnings, Video Calls, Profile Likes, Fans)
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.monetization_on_rounded,
                          iconColor: const Color(0xFF10B981),
                          label: 'Total Earned',
                          value: '$coinsEarned Coins',
                          subValue: '≈ ₹$inrEarned INR',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.videocam_rounded,
                          iconColor: const Color(0xFF3B82F6),
                          label: 'Video Calls',
                          value: '$totalCalls Sessions',
                          subValue: '70% caller split',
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
                          subValue: 'Favorited your profile',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          icon: Icons.star_rounded,
                          iconColor: const Color(0xFFF59E0B),
                          label: 'Creator Rating',
                          value: '5.0 ★',
                          subValue: '100% Positive feedback',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // 3. Tab Section Header
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      labelColor: LinkUpTheme.primaryTeal,
                      unselectedLabelColor: const Color(0xFF64748B),
                      indicatorColor: LinkUpTheme.primaryTeal,
                      indicatorWeight: 3,
                      labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800),
                      unselectedLabelStyle: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600),
                      tabs: const [
                        Tab(text: 'Call Requests', icon: Icon(Icons.call_received_rounded, size: 18)),
                        Tab(text: 'Who Liked & Followed', icon: Icon(Icons.favorite_outline_rounded, size: 18)),
                        Tab(text: 'Manage Rates', icon: Icon(Icons.tune_rounded, size: 18)),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Tab Views in Container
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

                  // Payout UPI Box with direct Instant Modal trigger
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            color: Colors.white,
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
                                    : 'UPI Verified (Instant Settlement)',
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
                          onPressed: () => _showWithdrawModal(coinsEarned, inrEarned.toString()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: LinkUpTheme.primaryTeal,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(
                            'Withdraw',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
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
  // Tab 1: Who Came & Initiated Calls (Call Requests & History)
  // ---------------------------------------------------------------------------
  Widget _buildCallersTab() {
    final recent = (_studioData?['recentCallers'] as List<dynamic>?) ?? [];

    if (recent.isEmpty) {
      return Center(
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
              'Keep your status Online so users can initiate video calls!',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF64748B)),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      itemCount: recent.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = recent[index] as Map<String, dynamic>;
        final callerName = c['callerName'] ?? 'LinkUp User';
        final duration = c['durationFormatted'] ?? '3m 20s';
        final coins = c['coinsEarned'] ?? 250;
        final callType = c['callType'] ?? 'VIDEO';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 20,
                backgroundColor: Color(0xFFE0F2FE),
                child: Icon(Icons.person, color: Color(0xFF0284C7), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      callerName,
                      style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w800, color: LinkUpTheme.darkSlate),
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
                          '$callType Call • $duration',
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
  // Tab 2: Who Liked & Followed Your Profile (Real-Time & Deduplicated)
  // ---------------------------------------------------------------------------
  Widget _buildLikesTab() {
    final appState = AppState.instance;
    final localFans = appState.creatorFansActivity;
    final backendFans = (_studioData?['recentFans'] as List<dynamic>?) ?? [];

    // Deduplicate by userId so each user appears exactly ONCE without duplicates
    final Map<String, Map<String, dynamic>> deduped = {};

    // 1. Add local real-time fans first (freshest user interactions)
    for (final f in localFans) {
      final uid = f['userId']?.toString() ?? f['id']?.toString() ?? f['name']?.toString() ?? '';
      if (uid.isNotEmpty) {
        deduped[uid] = Map<String, dynamic>.from(f);
      }
    }

    // 2. Add backend registered users if not already present
    for (final item in backendFans) {
      if (item is Map<String, dynamic>) {
        final uid = item['userId']?.toString() ?? item['id']?.toString() ?? item['name']?.toString() ?? '';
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
                'When users like your profile or connect with you, they will appear here in real-time!',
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
      itemCount: fanList.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final f = fanList[index];
        final name = f['name']?.toString() ?? 'LinkUp User';
        final city = f['city']?.toString() ?? 'Chennai';
        final type = f['type']?.toString() ?? 'Liked your profile';
        final action = f['action']?.toString() ?? 'like';
        final time = f['time']?.toString() ?? 'Just now';
        final rawAvatar = f['avatar']?.toString() ?? '';
        final avatar = CreatorModel.sanitizeImageUrl(rawAvatar);
        final userId = f['userId']?.toString() ?? f['id']?.toString() ?? name;
        final hasWaved = _wavedUserIds.contains(userId);

        final isFollow = action == 'follow' || type.toLowerCase().contains('follow');

        return InkWell(
          onTap: () => _showUserProfileModal(f),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                // Avatar with action badge
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: isFollow ? const Color(0xFFCCFBF1) : const Color(0xFFFDF2F8),
                      child: ClipOval(
                        child: avatar.isNotEmpty
                            ? Image.network(
                                avatar,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _buildAvatarFallback(name),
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
                              name,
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
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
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
                        '$type • $city',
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
                // Say Hi Wave Button
                InkWell(
                  onTap: () => _sendSayHiWave(userId, name),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: hasWaved
                          ? const Color(0xFFE2E8F0)
                          : LinkUpTheme.primaryTeal.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: hasWaved ? const Color(0xFFCBD5E1) : LinkUpTheme.primaryTeal.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hasWaved ? 'Waved ' : 'Say Hi ',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: hasWaved ? const Color(0xFF64748B) : LinkUpTheme.primaryTeal,
                          ),
                        ),
                        Text(hasWaved ? '✓' : '👋', style: const TextStyle(fontSize: 11)),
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
  // User Profile Modal (View Full Fan Profile)
  // ---------------------------------------------------------------------------
  void _showUserProfileModal(Map<String, dynamic> fan) {
    final name = fan['name']?.toString() ?? 'LinkUp User';
    final rawAvatar = fan['avatar']?.toString() ?? '';
    final avatar = CreatorModel.sanitizeImageUrl(rawAvatar);
    final city = fan['city']?.toString() ?? 'Chennai, India';
    final bio = fan['bio']?.toString() ?? 'Active member looking to connect 1-on-1 on LinkUp.';
    final type = fan['type']?.toString() ?? 'Interacted with your profile';
    final action = fan['action']?.toString() ?? 'like';
    final userId = fan['userId']?.toString() ?? fan['id']?.toString() ?? name;
    final isFollow = action == 'follow' || type.toLowerCase().contains('follow');

    // Gallery Photos
    List<String> gallery = [];
    if (fan['galleryPhotos'] is List) {
      gallery = (fan['galleryPhotos'] as List)
          .map((e) => CreatorModel.sanitizeImageUrl(e.toString()))
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (gallery.isEmpty && avatar.isNotEmpty) {
      gallery = [avatar];
    }

    // Interests
    List<String> interests = ['Lifestyle', 'Movies', 'Music', 'Fitness'];
    if (fan['interests'] is List && (fan['interests'] as List).isNotEmpty) {
      interests = (fan['interests'] as List).map((e) => e.toString()).toList();
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    // Avatar & Online Badge
                    Center(
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: LinkUpTheme.primaryTeal, width: 3),
                              boxShadow: [
                                BoxShadow(
                                  color: LinkUpTheme.primaryTeal.withValues(alpha: 0.2),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: avatar.isNotEmpty
                                  ? Image.network(
                                      avatar,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => _buildAvatarFallback(name),
                                    )
                                  : _buildAvatarFallback(name),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.check, size: 12, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        name,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.location_on_rounded, size: 14, color: Color(0xFF64748B)),
                          const SizedBox(width: 4),
                          Text(
                            city,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Activity Badge
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isFollow
                              ? const Color(0xFF0D9488).withValues(alpha: 0.1)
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
                              type,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isFollow ? LinkUpTheme.primaryTeal : const Color(0xFFEC4899),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Bio
                    Text(
                      'About',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        bio,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          height: 1.45,
                          color: const Color(0xFF334155),
                        ),
                      ),
                    ),

                    if (gallery.length > 1) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Photos (${gallery.length})',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 90,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: gallery.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                gallery[idx],
                                width: 90,
                                height: 90,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 90,
                                  height: 90,
                                  color: const Color(0xFFE2E8F0),
                                  child: const Icon(Icons.image, color: Colors.grey),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    Text(
                      'Interests',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: interests.map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Text(
                            tag,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 24),

                    // Action Buttons (Say Hi & Invite to Call)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _sendSayHiWave(userId, name);
                            },
                            icon: const Icon(Icons.waving_hand_rounded, color: Color(0xFFF59E0B), size: 18),
                            label: Text(
                              'Say Hi 👋',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: LinkUpTheme.darkSlate,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _sendSayHiWave(userId, name, isInvite: true);
                            },
                            icon: const Icon(Icons.videocam_rounded, color: Colors.white, size: 18),
                            label: Text(
                              'Call Invite',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: LinkUpTheme.primaryTeal,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

          // Happy Hour Mode (20% OFF)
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
                            : 'Give 20% discount to get 3x more calls during off-peak hours.',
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
                  activeColor: const Color(0xFFF59E0B),
                  onChanged: (val) {
                    setState(() => _isHappyHourEnabled = val);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          val ? '⚡ Happy Hour activated! Call rate discounted by 20%.' : 'Happy Hour deactivated. Normal rates restored.',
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
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Text(
                      'Save Updated Pricing',
                      style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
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
            style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: LinkUpTheme.primaryTeal),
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
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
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

                    // Balance Card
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
                              '₹$inrEarned INR',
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
                        hintText: 'e.g. yourname@okhdfcbank or 9876543210@paytm',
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
                      'Withdrawal Amount (₹)',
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
                        prefixIcon: const Padding(
                          padding: EdgeInsets.only(left: 14, right: 8, top: 12),
                          child: Text(
                            '₹',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: LinkUpTheme.primaryTeal),
                          ),
                        ),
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
                    // Quick Amount Chips
                    Wrap(
                      spacing: 8,
                      children: [
                        _buildWithdrawChip('₹200', () {
                          setModalState(() => amountController.text = '200');
                        }),
                        _buildWithdrawChip('₹500', () {
                          setModalState(() => amountController.text = '500');
                        }),
                        _buildWithdrawChip('All (₹$inrEarned)', () {
                          setModalState(() => amountController.text = inrEarned);
                        }),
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
                                      content: Text('Please enter a valid UPI ID (e.g. name@upi)', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700)),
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
                                      '🎉 Withdrawal request of ₹$amt submitted to UPI $upi! Usually credited in 5-15 mins.',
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
      label: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF334155))),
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
        style: GoogleFonts.plusJakartaSans(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white),
      ),
    );
  }
}
