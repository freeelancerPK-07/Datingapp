import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/models/notification_models.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/creator_detail_screen.dart';
import 'package:version1/screens/creator_studio_screen.dart';
import 'package:version1/screens/user_dating_profile_screen.dart';
import 'package:version1/screens/wallet_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class NotificationCenterScreen extends StatefulWidget {
  final bool embedded;
  const NotificationCenterScreen({super.key, this.embedded = false});

  @override
  State<NotificationCenterScreen> createState() => _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<Map<String, dynamic>>? _notificationSub;
  List<AppNotification> _items = [];
  String? _nextCursor;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _markingAllRead = false;
  String? _errorMessage;
  final Set<String> _callingBackIds = {};

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _scrollController.addListener(_onScroll);
    _notificationSub = AppState.instance.notificationEventStream.listen(_onRealtimeNotification);
  }

  @override
  void dispose() {
    _notificationSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _onRealtimeNotification(Map<String, dynamic> event) {
    if (!mounted) return;
    final incoming = AppNotification.fromJson(event);
    if (incoming.id.isEmpty) {
      _loadInitial(silent: true);
      return;
    }
    setState(() {
      _items.removeWhere((n) => n.id == incoming.id);
      _items.insert(0, incoming);
      _errorMessage = null;
      _isLoading = false;
    });
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 160 &&
        !_isLoadingMore &&
        _nextCursor != null) {
      _loadMore();
    }
  }

  Future<void> _loadInitial({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    final res = await ApiService.instance.fetchNotifications(limit: 20);
    if (!mounted) return;
    if (res['success'] == true) {
      final raw = (res['items'] as List? ?? [])
          .whereType<Map>()
          .map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      setState(() {
        _items = raw;
        _nextCursor = res['nextCursor']?.toString();
        _isLoading = false;
        _errorMessage = null;
      });
      AppState.instance.setUnreadNotificationCount((res['unreadCount'] as num?)?.toInt() ?? 0);
    } else {
      setState(() {
        _isLoading = false;
        if (_items.isEmpty) {
          _errorMessage = res['error']?.toString() ?? 'Could not load notifications.';
        }
      });
    }
  }

  Future<void> _loadMore() async {
    if (_nextCursor == null || _isLoadingMore) return;
    setState(() => _isLoadingMore = true);
    final res = await ApiService.instance.fetchNotifications(cursor: _nextCursor, limit: 20);
    if (!mounted) return;
    if (res['success'] == true) {
      final raw = (res['items'] as List? ?? [])
          .whereType<Map>()
          .map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      setState(() {
        _items.addAll(raw);
        _nextCursor = res['nextCursor']?.toString();
        _isLoadingMore = false;
      });
    } else {
      setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    final res = await ApiService.instance.markNotificationsRead(all: true);
    if (!mounted) return;
    setState(() => _markingAllRead = false);
    if (res['success'] == true) {
      final now = DateTime.now();
      setState(() {
        _items = _items.map((n) => n.isUnread ? n.copyWith(readAt: now) : n).toList();
      });
      AppState.instance.setUnreadNotificationCount(0);
    }
  }

  Future<void> _handleTap(AppNotification item) async {
    if (item.isUnread) {
      final res = await ApiService.instance.markNotificationsRead(ids: [item.id]);
      if (mounted && res['success'] == true) {
        setState(() {
          _items = _items.map((n) => n.id == item.id ? n.copyWith(readAt: DateTime.now()) : n).toList();
        });
        AppState.instance.setUnreadNotificationCount((res['unreadCount'] as num?)?.toInt() ?? 0);
      }
    }
    if (!mounted) return;
    final deepLink = item.data['deepLink']?.toString() ?? '';

    if (item.type == 'PAYOUT_PAID' || item.type == 'PAYOUT_REJECTED' || deepLink == 'creator_payouts') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const CreatorStudioScreen()));
    } else if (item.type == 'LOW_BALANCE' || deepLink == 'wallet') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen()));
    } else if (deepLink == 'fan_profile' || item.type == 'CALL_REQUEST' || item.type == 'FOLLOW') {
      final fanId = item.data['fanUserId']?.toString() ?? item.actorUserId ?? '';
      if (fanId.isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UserDatingProfileScreen(fan: {'userId': fanId}),
          ),
        );
      }
    } else if (deepLink == 'creator_detail' || item.type == 'CREATOR_ONLINE') {
      final creatorId = item.data['creatorId']?.toString() ?? '';
      final match = AppState.instance.allCreators.where((c) => c.id == creatorId).toList();
      if (match.isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CreatorDetailScreen(creator: match.first)),
        );
      }
    }
  }

  Future<void> _handleCallBack(AppNotification item) async {
    if (_callingBackIds.contains(item.id)) return;
    setState(() => _callingBackIds.add(item.id));
    try {
      await _performCallBack(item);
    } finally {
      if (mounted) {
        setState(() => _callingBackIds.remove(item.id));
      }
    }
  }

  Future<void> _performCallBack(AppNotification item) async {
    final appState = AppState.instance;
    final callerId = item.data['callerId']?.toString() ?? item.actorUserId ?? '';
    final creatorId = item.data['creatorId']?.toString() ?? '';
    final callerName = item.data['callerName']?.toString() ?? 'Member';

    if (appState.isCreator && callerId.isNotEmpty && callerId != appState.backendUserId) {
      final uid = appState.backendUserId;
      if (uid == null) return;
      final res = await ApiService.instance.inviteUserToCall(
        creatorUserId: uid,
        targetUserId: callerId,
        callType: 'VIDEO',
      );
      if (!mounted) return;
      if (res['success'] == true && res['callId'] != null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ActiveCallScreen(
              creator: CreatorModel(id: callerId, userId: callerId, name: callerName, age: 22, photoUrl: ''),
              isVideoCall: true,
              callId: res['callId'].toString(),
              isCaller: false,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res['error']?.toString() ?? 'Could not invite $callerName')),
        );
      }
      return;
    }

    // Fan calling back Creator
    final match = appState.allCreators.where((c) => c.id == creatorId || c.userId == callerId).toList();
    if (match.isNotEmpty) {
      final creator = match.first;
      final rate = creator.effectiveRatePerMin > 0 ? creator.effectiveRatePerMin : creator.diamondsPerMin;
      final minRequired = rate * appState.minBalanceMinutes;
      if (appState.availableCoins < minRequired) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Need at least $minRequired coins to call. Please recharge.')),
        );
        Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen()));
        return;
      }
      final res = await ApiService.instance.requestCreatorCall(
        creator.id,
        durationMinutes: 3,
      );
      if (!mounted) return;
      if (res['sent'] == true || res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Call request sent! ${creator.name} will ring you once accepted.'),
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
        Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen()));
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
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Creator is currently unavailable')),
      );
    }
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'CALL_MISSED':
        return Icons.call_missed_rounded;
      case 'FOLLOW':
        return Icons.person_add_alt_1_rounded;
      case 'LIKE_DIGEST':
        return Icons.favorite_rounded;
      case 'CALL_REQUEST':
        return Icons.videocam_rounded;
      case 'CREATOR_ONLINE':
        return Icons.bolt_rounded;
      case 'PAYOUT_PAID':
      case 'PAYOUT_REJECTED':
        return Icons.account_balance_wallet_rounded;
      case 'LOW_BALANCE':
        return Icons.warning_amber_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayItems = _items.where((i) => !i.createdAt.isBefore(todayStart)).toList();
    final earlierItems = _items.where((i) => i.createdAt.isBefore(todayStart)).toList();

    final bodyContent = _isLoading
        ? const Center(child: CircularProgressIndicator(color: LinkUpTheme.primaryTeal))
        : _errorMessage != null && _items.isEmpty
            ? RefreshIndicator(
                onRefresh: _loadInitial,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  children: [
                    const SizedBox(height: 110),
                    const Icon(Icons.wifi_off_rounded, size: 50, color: Color(0xFF94A3B8)),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF475569),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: OutlinedButton.icon(
                        onPressed: _loadInitial,
                        icon: const Icon(Icons.refresh_rounded, size: 18, color: LinkUpTheme.primaryTeal),
                        label: const Text(
                          'Retry',
                          style: TextStyle(color: LinkUpTheme.primaryTeal, fontWeight: FontWeight.w700),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: LinkUpTheme.primaryTeal),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadInitial,
                child: _items.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        children: [
                          const SizedBox(height: 120),
                          const Icon(Icons.notifications_none_rounded, size: 52, color: Color(0xFF94A3B8)),
                          const SizedBox(height: 12),
                          Center(
                            child: Text(
                              "You're all caught up",
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: Text(
                              'Pull down to check for new activity.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (widget.embedded)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                children: [
                                  Text(
                                    'Activity & Notifications',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_items.any((i) => i.isUnread))
                                    TextButton(
                                      onPressed: _markingAllRead ? null : _markAllRead,
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                        minimumSize: const Size(0, 32),
                                      ),
                                      child: Text(_markingAllRead ? 'Marking...' : 'Mark all read'),
                                    ),
                                ],
                              ),
                            ),
                          if (todayItems.isNotEmpty) ...[
                            _groupHeader('Today'),
                            const SizedBox(height: 8),
                            ...todayItems.map(_buildTile),
                            const SizedBox(height: 16),
                          ],
                          if (earlierItems.isNotEmpty) ...[
                            _groupHeader('Earlier'),
                            const SizedBox(height: 8),
                            ...earlierItems.map(_buildTile),
                          ],
                          if (_isLoadingMore)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            ),
                        ],
                      ),
              );

    if (widget.embedded) {
      return Container(
        color: const Color(0xFFF8FAFC),
        child: bodyContent,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: LinkUpTheme.darkSlate, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Notifications',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: LinkUpTheme.darkSlate,
          ),
        ),
        actions: [
          if (_items.any((i) => i.isUnread))
            TextButton(
              onPressed: _markingAllRead ? null : _markAllRead,
              child: Text(_markingAllRead ? 'Marking...' : 'Mark all read'),
            ),
        ],
      ),
      body: bodyContent,
    );
  }

  Widget _groupHeader(String title) {
    return Text(
      title,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: const Color(0xFF64748B),
      ),
    );
  }

  Widget _buildTile(AppNotification item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: item.isUnread ? const Color(0xFFF0FAF8) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.isUnread ? const Color(0xFFCEF1EB) : const Color(0xFFE2E8F0),
        ),
      ),
      child: ListTile(
        onTap: () => _handleTap(item),
        leading: Stack(
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFFE2E8F0),
              child: Icon(_iconForType(item.type), color: LinkUpTheme.primaryTeal, size: 20),
            ),
            if (item.isUnread)
              const Positioned(
                right: 0,
                top: 0,
                child: CircleAvatar(radius: 4.5, backgroundColor: LinkUpTheme.primaryTeal),
              ),
          ],
        ),
        title: Text(
          item.title,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: LinkUpTheme.darkSlate,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              item.body,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF475569)),
            ),
            if (item.type == 'CALL_MISSED') ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _callingBackIds.contains(item.id) ? null : () => _handleCallBack(item),
                icon: _callingBackIds.contains(item.id)
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: LinkUpTheme.primaryTeal,
                        ),
                      )
                    : const Icon(Icons.videocam_rounded, size: 16, color: LinkUpTheme.primaryTeal),
                label: Text(_callingBackIds.contains(item.id) ? 'Requesting...' : 'Call back'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: LinkUpTheme.primaryTeal,
                  side: const BorderSide(color: LinkUpTheme.primaryTeal),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  minimumSize: const Size(0, 32),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
