import 'dart:async';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:version1/models/call_record_model.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/home_screen.dart';
import 'package:version1/screens/recharge_packages_sheet.dart';
import 'package:version1/services/agora_call_service.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';
import 'package:version1/widgets/coin_icon.dart';
import 'package:version1/widgets/profile_safety_widgets.dart';

enum NetworkQuality { strong, fair, weak }

class ActiveCallScreen extends StatefulWidget {
  final CreatorModel creator;
  final bool isVideoCall;
  final int? initialDurationSeconds;
  final String? callId;
  final bool isCaller;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? serverNow;
  final String? agoraAppId;
  final String? agoraChannel;
  final String? agoraToken;

  const ActiveCallScreen({
    super.key,
    required this.creator,
    this.isVideoCall = true,
    this.initialDurationSeconds,
    this.callId,
    this.isCaller = true,
    this.startedAt,
    this.endsAt,
    this.serverNow,
    this.agoraAppId,
    this.agoraChannel,
    this.agoraToken,
  });

  @override
  State<ActiveCallScreen> createState() => _ActiveCallScreenState();
}

class _ActiveCallScreenState extends State<ActiveCallScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _secondsRemaining = 0;
  int _elapsedSeconds = 0;
  int _diamondsUsed = 0;
  Timer? _callCountdownTimer;
  Timer? _remoteStatusPollTimer;
  StreamSubscription<Map<String, dynamic>>? _callEndedSub;
  StreamSubscription<Map<String, dynamic>>? _callAcceptedSub;
  StreamSubscription<Map<String, dynamic>>? _lowBalanceSub;
  AgoraCallService? _agora;

  DateTime? _startedAt;
  DateTime? _endsAt;
  Duration _clockOffset = Duration.zero;
  bool _hasEnded = false;
  bool _serverLowBalanceWarning = false;
  String? _lowBalanceBannerText;

  // Call Controls State
  bool _isMuted = false;
  late bool _isVideoEnabled;
  bool _isSpeakerOn = true;
  bool _isFrontCamera = true;

  // Network Quality State
  NetworkQuality _networkQuality = NetworkQuality.strong;
  int _pingMs = 42;

  // Draggable PIP coordinates (initialized cleanly below header on right side)
  Offset? _pipPosition;

  // Pulse animations for Radar waves
  late AnimationController _pulseController;
  late Animation<double> _pulseScale;
  late Animation<double> _pulseOpacity;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isVideoEnabled = widget.isVideoCall;
    _startedAt = widget.startedAt?.toUtc();
    if (widget.serverNow != null) {
      _clockOffset = widget.serverNow!.toUtc().difference(DateTime.now().toUtc());
    }
    _endsAt = widget.endsAt?.toUtc() ??
        (_startedAt != null && widget.initialDurationSeconds != null
            ? _startedAt!.add(Duration(seconds: widget.initialDurationSeconds!))
            : null);
    _recomputeClock();

    // Initialize Agora live video/audio call engine
    if (widget.callId != null) {
      AppState.instance.joinCallRoom(widget.callId!);
      _agora = AgoraCallService(
        callId: widget.callId!,
        isCaller: widget.isCaller,
        isVideoCall: widget.isVideoCall,
        preloadedAppId: widget.agoraAppId,
        preloadedChannelName: widget.agoraChannel,
        preloadedToken: widget.agoraToken,
      );
      _agora!.addListener(() {
        if (mounted) setState(() {});
      });
      _agora!.initialize();

      // Immediate sync with server status
      _syncServerStatus();

      // Listen for Socket.IO call:accepted / call:connected
      _callAcceptedSub = AppState.instance.onCallAccepted.listen((data) {
        if (!mounted || _hasEnded) return;
        if (data['callId']?.toString() == widget.callId) {
          if (data['serverNow'] != null) {
            final sn = DateTime.tryParse(data['serverNow'].toString())?.toUtc();
            if (sn != null) _clockOffset = sn.difference(DateTime.now().toUtc());
          }
          if (data['startedAt'] != null) {
            final sa = DateTime.tryParse(data['startedAt'].toString())?.toUtc();
            if (sa != null) _startedAt = sa;
          } else {
            _startedAt ??= DateTime.now().toUtc().add(_clockOffset);
          }
          if (data['endsAt'] != null) {
            final ea = DateTime.tryParse(data['endsAt'].toString())?.toUtc();
            if (ea != null) _endsAt = ea;
          } else if (_endsAt == null && data['remainingSeconds'] != null) {
            final rem = (data['remainingSeconds'] as num).toInt();
            _endsAt = DateTime.now().toUtc().add(_clockOffset).add(Duration(seconds: rem));
          }
          _recomputeClock();
          setState(() {});
        }
      });

      // Listen for Socket.IO call:ended
      _callEndedSub = AppState.instance.onCallEnded.listen((data) {
        if (!mounted || _hasEnded) return;
        if (data['callId']?.toString() == widget.callId) {
          final reason = (data['reason'] ?? data['endReason'])?.toString() ?? 'COMPLETED';
          final billedCoins = (data['billedCoins'] ?? data['totalCoins']) as num?;
          final durSecs = (data['durationSecs'] ?? data['durationSeconds']) as num?;
          if (billedCoins != null) {
            _diamondsUsed = billedCoins.toInt();
          }
          if (durSecs != null) {
            _elapsedSeconds = durSecs.toInt();
          }
          AppState.instance.syncWalletFromBackend();
          AppState.instance.fetchCallHistory();
          _handleEndCall(
            fromRemote: true,
            endReason: reason,
            isAutoEnd: reason == 'BALANCE_EXHAUSTED',
            isTimeout: reason == 'MAX_DURATION',
          );
        }
      });

      // Listen for Socket.IO call:low_balance
      _lowBalanceSub = AppState.instance.onCallLowBalance.listen((data) {
        if (!mounted || _hasEnded) return;
        if (data['callId']?.toString() == widget.callId) {
          final msg = data['message']?.toString() ??
              'Low coin balance: less than 1 minute remaining.';
          setState(() {
            _serverLowBalanceWarning = true;
            _lowBalanceBannerText = msg;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                msg,
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
              ),
              backgroundColor: const Color(0xFFD97706),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      });

      // 5s fallback status poll
      _remoteStatusPollTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
        if (!mounted || _hasEnded) {
          timer.cancel();
          return;
        }
        await _syncServerStatus();
      });
    }

    // Server-authoritative 1s UI clock
    _callCountdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _hasEnded) {
        timer.cancel();
        return;
      }
      _recomputeClock();
      setState(() {
        if (_secondsRemaining % 20 == 0) {
          _pingMs = 38 + (_secondsRemaining % 15);
          _networkQuality = _pingMs > 50 ? NetworkQuality.fair : NetworkQuality.strong;
        }
      });
      if (_startedAt != null && _endsAt != null && _secondsRemaining <= 0) {
        _syncServerStatus();
      }
    });

    // Pulse animation controller
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _pulseScale = Tween<double>(begin: 1.0, end: 1.25).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOutCubic),
    );

    _pulseOpacity = Tween<double>(begin: 0.6, end: 0.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOutCubic),
    );
  }

  void _recomputeClock() {
    if (_startedAt == null) {
      // Call is still RINGING / connecting; do NOT tick elapsed seconds or bill coins.
      _elapsedSeconds = 0;
      _diamondsUsed = 0;
      _secondsRemaining = widget.initialDurationSeconds ?? 0;
      return;
    }

    final serverNowEst = DateTime.now().toUtc().add(_clockOffset);
    _elapsedSeconds = serverNowEst.difference(_startedAt!).inSeconds.clamp(0, 86400);

    if (_endsAt != null) {
      _secondsRemaining = _endsAt!.difference(serverNowEst).inSeconds.clamp(0, 86400);
    }
    final rate = widget.creator.effectiveRatePerMin > 0
        ? widget.creator.effectiveRatePerMin
        : widget.creator.diamondsPerMin;
    if (_elapsedSeconds > 0 && rate > 0) {
      final minsBilled = ((_elapsedSeconds - 1) ~/ 60) + 1;
      _diamondsUsed = minsBilled * rate;
    }
  }

  Future<void> _syncServerStatus() async {
    if (widget.callId == null || _hasEnded) return;
    try {
      final res = await ApiService.instance.getCallStatus(widget.callId!);
      if (!mounted || _hasEnded) return;
      if (res['success'] == true && res['data'] != null) {
        final d = res['data'] as Map<String, dynamic>;
        if (d['serverNow'] != null) {
          final sn = DateTime.tryParse(d['serverNow'].toString())?.toUtc();
          if (sn != null) _clockOffset = sn.difference(DateTime.now().toUtc());
        }
        if (d['startedAt'] != null) {
          final sa = DateTime.tryParse(d['startedAt'].toString())?.toUtc();
          if (sa != null) _startedAt = sa;
        }
        if (d['endsAt'] != null) {
          final ea = DateTime.tryParse(d['endsAt'].toString())?.toUtc();
          if (ea != null) _endsAt = ea;
        }
        final billedCoins = (d['billedCoins'] ?? d['totalCoins']) as num?;
        if (billedCoins != null) {
          _diamondsUsed = billedCoins.toInt();
        }
        _recomputeClock();
        if (mounted) setState(() {});

        final st = (d['status'] as String?)?.toUpperCase();
        if (st == 'COMPLETED' ||
            st == 'ENDED' ||
            st == 'REJECTED' ||
            st == 'NO_ANSWER' ||
            st == 'MISSED') {
          final reason = (d['endReason'] ?? d['reason'])?.toString() ?? st ?? 'COMPLETED';
          final dur = (d['durationSecs'] ?? d['durationSeconds']) as num?;
          if (dur != null) _elapsedSeconds = dur.toInt();
          AppState.instance.syncWalletFromBackend();
          AppState.instance.fetchCallHistory();
          _handleEndCall(
            fromRemote: true,
            endReason: reason,
            isAutoEnd: reason == 'BALANCE_EXHAUSTED',
            isTimeout: reason == 'MAX_DURATION',
          );
        }
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncServerStatus();
    }
  }

  void _goToHome() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _agora?.dispose();
    _remoteStatusPollTimer?.cancel();
    _callCountdownTimer?.cancel();
    _callEndedSub?.cancel();
    _callAcceptedSub?.cancel();
    _lowBalanceSub?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  String _formatDuration(int totalSecs) {
    final mins = (totalSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _describeEndReason(String reason, bool fromRemote) {
    final upper = reason.toUpperCase();
    if (upper == 'MAX_DURATION') {
      final scheduledMins = widget.initialDurationSeconds != null
          ? (widget.initialDurationSeconds! / 60).round()
          : (_elapsedSeconds > 0 ? (_elapsedSeconds / 60).round() : 3);
      return '$scheduledMins-min limit reached. Session ended automatically.';
    }
    if (upper == 'BALANCE_EXHAUSTED') {
      return 'Insufficient coins. Call ended automatically.';
    }
    if (upper == 'REJECTED' || upper == 'CREATOR_DECLINED') {
      return 'Call declined by ${widget.creator.name}.';
    }
    if (upper == 'NO_ANSWER' || upper == 'CALL_TIMEOUT') {
      return '${widget.creator.name} did not answer.';
    }
    if (upper == 'DISCONNECTED') {
      return 'Call disconnected due to network drop.';
    }
    if (fromRemote) {
      return '${widget.creator.name} ended the call.';
    }
    return 'Call ended.';
  }

  void _handleEndCall({
    bool isTimeout = false,
    bool isAutoEnd = false,
    bool fromRemote = false,
    String endReason = 'COMPLETED',
  }) {
    if (_hasEnded) return;
    _hasEnded = true;
    _remoteStatusPollTimer?.cancel();
    _callCountdownTimer?.cancel();
    _callEndedSub?.cancel();
    _callAcceptedSub?.cancel();
    _lowBalanceSub?.cancel();

    final effectiveReason = isAutoEnd
        ? 'BALANCE_EXHAUSTED'
        : (isTimeout ? 'MAX_DURATION' : endReason);

    // Notify backend
    if (!fromRemote && widget.callId != null) {
      final localEndReason = _startedAt == null ? 'CALLER_CANCELLED' : effectiveReason;
      ApiService.instance.endCall(
        callId: widget.callId!,
        durationSeconds: _elapsedSeconds,
        reason: localEndReason,
      ).then((_) {
        AppState.instance.syncWalletFromBackend();
        AppState.instance.fetchCallHistory();
      });
    }

    // Persist completed call record to AppState Call History if not already synced
    final upperReason = effectiveReason.toUpperCase();
    final CallType recordType = (upperReason == 'NO_ANSWER' || upperReason == 'CALL_TIMEOUT')
        ? CallType.missed
        : ((upperReason == 'REJECTED' || upperReason == 'CREATOR_DECLINED')
            ? CallType.rejected
            : CallType.completed);

    AppState.instance.addCallRecord(
      CallRecord(
        id: widget.callId ?? 'call_${DateTime.now().millisecondsSinceEpoch}',
        creatorId: widget.creator.id,
        name: widget.creator.name,
        age: widget.creator.age,
        photoUrl: widget.creator.photoUrl,
        type: recordType,
        timestamp: DateTime.now(),
        durationSeconds: _elapsedSeconds,
        coinsUsed: _diamondsUsed,
        isOnline: widget.creator.isOnline,
        isAvailableForCall: true,
        direction: widget.isCaller ? 'OUTGOING' : 'INCOMING',
        endReason: effectiveReason,
        status: recordType == CallType.missed
            ? 'NO_ANSWER'
            : (recordType == CallType.rejected ? 'REJECTED' : 'ENDED'),
      ),
    );

    if (mounted && (isTimeout || isAutoEnd || fromRemote)) {
      final msg = _describeEndReason(effectiveReason, fromRemote);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            msg,
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: isAutoEnd
              ? const Color(0xFFEF4444)
              : (isTimeout ? const Color(0xFF007A78) : const Color(0xFF1F2937)),
          duration: const Duration(seconds: 3),
        ),
      );
    }

    // If call never connected (cancelled/declined/missed while ringing), pop without review sheet
    if (_startedAt == null &&
        _elapsedSeconds == 0 &&
        (upperReason == 'CALLER_CANCELLED' ||
            upperReason == 'REJECTED' ||
            upperReason == 'CREATOR_DECLINED' ||
            upperReason == 'NO_ANSWER' ||
            upperReason == 'CALL_TIMEOUT')) {
      if (mounted) _goToHome();
      return;
    }

    if (!widget.isCaller) {
      if (!mounted) return;
      if (widget.callId != null && widget.callId!.isNotEmpty) {
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (ctx) => _CreatorRateFanSheet(
            fanName: widget.creator.name,
            fanUserId: widget.creator.userId ?? widget.creator.id,
            callId: widget.callId!,
            onDone: () {
              if (ctx.mounted) Navigator.of(ctx).pop();
              _goToHome();
            },
          ),
        );
      } else {
        _goToHome();
      }
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PostCallReviewSheet(
        creator: widget.creator,
        callId: widget.callId,
        endReason: effectiveReason,
        durationSeconds: _elapsedSeconds,
        diamondsUsed: _diamondsUsed,
        remainingBalance: AppState.instance.diamondBalance,
        isVideoCall: widget.isVideoCall,
        isTimeout: isTimeout,
        initialDurationSeconds: widget.initialDurationSeconds ?? _elapsedSeconds,
        onDone: () {
          if (ctx.mounted) Navigator.of(ctx).pop();
          _goToHome();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final topPadding = MediaQuery.of(context).padding.top;
    final pipOffset = _pipPosition ?? Offset(screenSize.width - 126.0, topPadding + 92.0);
    final isAgoraError = _agora?.hasError ?? false;
    final isPermBlocked = _agora?.permissionDeniedPermanently ?? false;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Background Video / Audio Feed
          Positioned.fill(
            child: _isVideoEnabled
                ? (_agora != null &&
                        _agora!.remoteVideoController != null &&
                        !_agora!.isRemoteVideoOff
                    ? AgoraVideoView(
                        key: ValueKey('remote_cam_${_agora!.remoteUid}'),
                        controller: _agora!.remoteVideoController!,
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          if (widget.creator.photoUrl.isNotEmpty)
                            AppImage(
                              path: widget.creator.photoUrl,
                              fit: BoxFit.cover,
                              errorWidget: Container(
                                color: const Color(0xFF1A1A24),
                                child: const Center(
                                  child: Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 48),
                                ),
                              ),
                            )
                          else
                            Container(
                              color: const Color(0xFF1A1A24),
                              child: const Center(
                                child: Icon(Icons.person, color: Colors.white54, size: 64),
                              ),
                            ),
                          Container(color: Colors.black.withValues(alpha: 0.5)),
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isAgoraError)
                                  const Icon(Icons.videocam_off_rounded, color: Color(0xFFEF4444), size: 42)
                                else
                                  const CircularProgressIndicator(color: Color(0xFF007A78)),
                                const SizedBox(height: 16),
                                Text(
                                  isAgoraError
                                      ? 'Camera / Connection Issue'
                                      : (_agora?.remoteUid == null
                                          ? 'Waiting for ${widget.creator.name}...'
                                          : 'Connecting Live Video...'),
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 28),
                                  child: Text(
                                    _agora?.connectionStatus ?? 'Initializing...',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white70,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (isAgoraError && _agora != null) ...[
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 10,
                                    children: [
                                      ElevatedButton.icon(
                                        onPressed: () => _agora?.retryConnection(),
                                        icon: const Icon(Icons.refresh_rounded, size: 18),
                                        label: Text(
                                          'Retry',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF007A78),
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                        ),
                                      ),
                                      if (isPermBlocked)
                                        OutlinedButton.icon(
                                          onPressed: () => openAppSettings(),
                                          icon: const Icon(Icons.settings_rounded, size: 18),
                                          label: Text(
                                            'App Settings',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            side: const BorderSide(color: Colors.white54),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ))
                : Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        colors: [Color(0xFF2A1530), Color(0xFF0F0B13)],
                        radius: 1.2,
                      ),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _pulseController,
                            builder: (context, child) {
                              return Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 140 * _pulseScale.value,
                                    height: 140 * _pulseScale.value,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFF007A78).withValues(alpha: _pulseOpacity.value),
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  CircleAvatar(
                                    radius: 60,
                                    backgroundColor: const Color(0xFF1E293B),
                                    backgroundImage: getAppImageProvider(widget.creator.photoUrl),
                                    child: getAppImageProvider(widget.creator.photoUrl) == null
                                        ? const Icon(Icons.person, color: Colors.white, size: 50)
                                        : null,
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 20),
                          Text(
                            widget.creator.name,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Encrypted Voice Call In Progress...',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),

          // 2. Top Status Bar Overlay (Network, Live Timer, Rate, Creator Name, Live Balance)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 8, 16, 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.85),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      // Creator Avatar
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: const Color(0xFF1E293B),
                        backgroundImage: getAppImageProvider(widget.creator.photoUrl),
                        child: getAppImageProvider(widget.creator.photoUrl) == null
                            ? const Icon(Icons.person, color: Colors.white70, size: 20)
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.creator.name,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Row(
                              children: [
                                const CoinIcon(size: 13),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _startedAt == null
                                        ? '${widget.creator.diamondsPerMin}/min • Waiting for answer...'
                                        : '${widget.creator.diamondsPerMin}/min • Live (${_formatDuration(_elapsedSeconds)})',
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _startedAt == null
                                          ? const Color(0xFFFCD34D)
                                          : const Color(0xFFFFD43B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Live Coin Balance Chip
                      AnimatedBuilder(
                        animation: AppState.instance,
                        builder: (context, _) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF0F7).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFF007A78).withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CoinIcon(size: 13),
                              const SizedBox(width: 4),
                              Text(
                                '${AppState.instance.availableCoins}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Timer & Network Quality Pill (Shows ringing or remaining countdown)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _startedAt == null
                              ? Colors.black54
                              : (_endsAt != null && _secondsRemaining <= 60
                                  ? const Color(0xFFDC2626).withValues(alpha: 0.85)
                                  : Colors.black54),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _startedAt != null && _endsAt != null && _secondsRemaining <= 60
                                ? const Color(0xFFEF4444)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: _startedAt == null
                                    ? const Color(0xFFF59E0B)
                                    : (_endsAt != null && _secondsRemaining <= 60
                                        ? Colors.white
                                        : (_networkQuality == NetworkQuality.strong
                                            ? const Color(0xFF22C55E)
                                            : const Color(0xFFF59E0B))),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Icon(
                              _startedAt == null ? Icons.ring_volume_rounded : Icons.timer_outlined,
                              size: 13,
                              color: _startedAt != null && _endsAt != null && _secondsRemaining <= 60
                                  ? Colors.white
                                  : const Color(0xFFFFD43B),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _startedAt == null
                                  ? 'Ringing...'
                                  : _formatDuration(_secondsRemaining),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // 1-minute auto-cut warning banner
                  if (_startedAt != null && _endsAt != null && _secondsRemaining <= 60)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x44DC2626),
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.timer_off_rounded, color: Colors.white, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            'Session ending in ${_secondsRemaining}s • Automatic Cut',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Low Balance Warning Banner (caller only, call:low_balance or balance < 1 min, Recharge without call cut)
                  if (widget.isCaller)
                    AnimatedBuilder(
                    animation: AppState.instance,
                    builder: (context, _) {
                      final balance = AppState.instance.diamondBalance;
                      final rate = widget.creator.effectiveRatePerMin > 0
                          ? widget.creator.effectiveRatePerMin
                          : widget.creator.diamondsPerMin;
                      final isLow = _serverLowBalanceWarning ||
                          (_startedAt != null && balance < rate);

                      if (!isLow) return const SizedBox.shrink();

                      return Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x44DC2626),
                              blurRadius: 8,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _lowBalanceBannerText ?? 'Low Coins (< 1 min left)! Recharge to stay connected.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () {
                                // Open recharge sheet without ending the call!
                                RechargePackagesSheet.show(context);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Recharge',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // 3. Draggable PIP Self-Preview (Video Call Only)
          if (_isVideoEnabled)
            Positioned(
              left: pipOffset.dx,
              top: pipOffset.dy,
              child: GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    final next = pipOffset + details.delta;
                    _pipPosition = Offset(
                      next.dx.clamp(16.0, screenSize.width - 126.0),
                      next.dy.clamp(topPadding + 84.0, screenSize.height - 240.0),
                    );
                  });
                },
                child: Container(
                  width: 110,
                  height: 150,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF007A78), width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_agora != null && _agora!.localVideoController != null && !_agora!.isVideoOff)
                          AgoraVideoView(
                            key: ValueKey('local_cam_${widget.callId}'),
                            controller: _agora!.localVideoController!,
                            onAgoraVideoViewCreated: (_) {
                              _agora?.ensureLocalPreviewStarted();
                            },
                          )
                        else
                          Container(
                            color: const Color(0xFF1E293B),
                            child: const Center(
                              child: Icon(Icons.person, color: Colors.white54, size: 40),
                            ),
                          ),
                        Positioned(
                          bottom: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _isFrontCamera ? 'Front Cam' : 'Back Cam',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 9,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 4. Bottom Call Controls (Mute, Toggle Video, Flip Cam, Speaker, End Call)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 20, 16, MediaQuery.of(context).padding.bottom + 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.88),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Mute Audio
                  _buildCallBtn(
                    icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: _isMuted ? 'Unmute' : 'Mute',
                    isActive: _isMuted,
                    onTap: () {
                      setState(() => _isMuted = !_isMuted);
                      _agora?.toggleMute();
                    },
                  ),

                  // Toggle Video
                  _buildCallBtn(
                    icon: _isVideoEnabled ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                    label: _isVideoEnabled ? 'Stop Video' : 'Start Video',
                    isActive: !_isVideoEnabled,
                    onTap: () {
                      setState(() => _isVideoEnabled = !_isVideoEnabled);
                      _agora?.toggleVideo();
                    },
                  ),

                  // Flip Camera
                  if (_isVideoEnabled)
                    _buildCallBtn(
                      icon: Icons.flip_camera_ios_rounded,
                      label: 'Flip',
                      isActive: false,
                      onTap: () {
                        setState(() => _isFrontCamera = !_isFrontCamera);
                        _agora?.switchCamera();
                      },
                    ),

                  // Speaker Toggle
                  _buildCallBtn(
                    icon: _isSpeakerOn ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                    label: 'Speaker',
                    isActive: _isSpeakerOn,
                    onTap: () {
                      setState(() => _isSpeakerOn = !_isSpeakerOn);
                      _agora?.setSpeakerphone(_isSpeakerOn);
                    },
                  ),

                  // End Call (Vibrant Red)
                  GestureDetector(
                    onTap: () => _handleEndCall(),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        color: Color(0xFFE53935),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x66E53935),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.call_end_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallBtn({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: isActive ? const Color(0xFF007A78) : Colors.white24,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

// Post-Call Review & Summary Sheet (Duration, Coins Used, Remaining Balance, Rating, Report)
class _PostCallReviewSheet extends StatefulWidget {
  final CreatorModel creator;
  final String? callId;
  final String endReason;
  final int durationSeconds;
  final int diamondsUsed;
  final int remainingBalance;
  final bool isVideoCall;
  final bool isTimeout;
  final int initialDurationSeconds;
  final VoidCallback onDone;

  const _PostCallReviewSheet({
    required this.creator,
    this.callId,
    this.endReason = 'COMPLETED',
    required this.durationSeconds,
    required this.diamondsUsed,
    required this.remainingBalance,
    this.isVideoCall = true,
    this.isTimeout = false,
    this.initialDurationSeconds = 600,
    required this.onDone,
  });

  @override
  State<_PostCallReviewSheet> createState() => _PostCallReviewSheetState();
}

class _PostCallReviewSheetState extends State<_PostCallReviewSheet> {
  int _selectedRating = 5;
  final Set<String> _selectedCompliments = {};
  final TextEditingController _feedbackController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    AppState.instance.syncWalletFromBackend();
    AppState.instance.fetchCallHistory();
  }

  String _formatDuration(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _submitReview() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final note = _feedbackController.text.trim();
    final combinedComment = <String>[
      ..._selectedCompliments,
      if (note.isNotEmpty) note,
    ].join(' • ');

    if (widget.callId != null && widget.callId!.isNotEmpty) {
      Map<String, dynamic> res;
      try {
        res = await ApiService.instance
            .submitCreatorReview(
              callId: widget.callId!,
              rating: _selectedRating,
              comment: combinedComment,
            )
            .timeout(const Duration(seconds: 5));
      } on TimeoutException {
        res = {'success': true, 'queued': true};
      } catch (e) {
        res = {'success': false, 'error': e.toString()};
      }

      if (!mounted) return;
      if (res['success'] != true && res['statusCode'] != 409) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res['error']?.toString() ?? 'Could not submit review. Please try again.',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
        return;
      }
      // Refresh creators, wallet & call history in background without blocking return to Home
      unawaited(AppState.instance.syncCreatorsFromBackend(silent: true));
      unawaited(AppState.instance.syncWalletFromBackend());
      unawaited(AppState.instance.fetchCallHistory());
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Thank you for your review! $_selectedRating stars submitted.',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
        ),
        backgroundColor: const Color(0xFF10B981),
        duration: const Duration(seconds: 2),
      ),
    );
    widget.onDone();
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final avatarProvider = getAppImageProvider(widget.creator.photoUrl);
    final upperReason = widget.endReason.toUpperCase();

    return Container(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            CircleAvatar(
              radius: 34,
              backgroundColor: const Color(0xFFE5F7F4),
              backgroundImage: avatarProvider,
              child: avatarProvider == null
                  ? Text(
                      widget.creator.name.isNotEmpty ? widget.creator.name[0].toUpperCase() : 'C',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF007A78),
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 10),
            Text(
              'Call Ended with ${widget.creator.name}',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF111111),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              upperReason == 'BALANCE_EXHAUSTED'
                  ? 'Ended due to insufficient coin balance'
                  : (widget.isTimeout
                      ? 'Session limit reached • Auto-Cut'
                      : 'Call Summary & Review'),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            if (widget.isTimeout) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F4EA),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF34A853)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_rounded, color: Color(0xFF34A853), size: 14),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        '${(widget.initialDurationSeconds / 60).round()}-Minute Session Completed • Auto-Cut',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF137333),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),

            // Call Summary Metrics Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      Text(
                        _formatDuration(widget.durationSeconds),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF111111),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Duration',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                  Container(width: 1, height: 28, color: const Color(0xFFE5E7EB)),
                  Column(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CoinIcon(size: 14),
                          const SizedBox(width: 3),
                          Text(
                            '${widget.diamondsUsed}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF007A78),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Used',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                  Container(width: 1, height: 28, color: const Color(0xFFE5E7EB)),
                  Column(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CoinIcon(size: 14),
                          const SizedBox(width: 3),
                          Text(
                            '${widget.remainingBalance}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Remaining',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Escrow Commission Split Breakdown (PRD Requirement G - Step 9 & 10)
            Builder(
              builder: (context) {
                final creatorCoins = (widget.diamondsUsed * 0.70).round();
                final platformCoins = widget.diamondsUsed - creatorCoins;

                return Container(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FAF8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFCEF1EB)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.pie_chart_outline_rounded, size: 16, color: Color(0xFF007A78)),
                          const SizedBox(width: 6),
                          Text(
                            'Session Commission Split',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F2B32),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCEF1EB)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Creator (70%)',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF6B7280),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$creatorCoins Coins',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF007A78),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCEF1EB)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Platform Fee (30%)',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF6B7280),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$platformCoins Coins',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF4A6B74),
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
                );
              },
            ),

            const SizedBox(height: 16),

            // Rating Stars
            Text(
              'How was your conversation with ${widget.creator.name}?',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF374151),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (index) {
                final star = index + 1;
                return IconButton(
                  onPressed: () => setState(() => _selectedRating = star),
                  icon: Icon(
                    star <= _selectedRating ? Icons.star_rounded : Icons.star_outline_rounded,
                    color: const Color(0xFFFFD43B),
                    size: 32,
                  ),
                );
              }),
            ),

            // Quick Compliment Chips (Optional)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                'Super Friendly',
                'Great Advice',
                'High Quality',
                'Quick Response',
              ].map((chip) {
                final isSelected = _selectedCompliments.contains(chip);
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _selectedCompliments.remove(chip);
                      } else {
                        _selectedCompliments.add(chip);
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF007A78).withValues(alpha: 0.14)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? const Color(0xFF007A78) : const Color(0xFFE5E7EB),
                      ),
                    ),
                    child: Text(
                      chip,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? const Color(0xFF007A78) : const Color(0xFF4B5563),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 12),

            // Optional Feedback TextField
            TextField(
              controller: _feedbackController,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: 'Leave a sweet note or feedback (optional)...',
                hintStyle: GoogleFonts.plusJakartaSans(fontSize: 13, color: const Color(0xFF9CA3AF)),
                filled: true,
                fillColor: const Color(0xFFF9FAFB),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Submit & Close Button
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submitReview,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF007A78),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 2,
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.4,
                        ),
                      )
                    : Text(
                        'Submit & Close',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _isSubmitting ? null : widget.onDone,
              child: Text(
                'Skip',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatorRateFanSheet extends StatefulWidget {
  final String fanName;
  final String fanUserId;
  final String callId;
  final VoidCallback onDone;

  const _CreatorRateFanSheet({
    required this.fanName,
    required this.fanUserId,
    required this.callId,
    required this.onDone,
  });

  @override
  State<_CreatorRateFanSheet> createState() => _CreatorRateFanSheetState();
}

class _CreatorRateFanSheetState extends State<_CreatorRateFanSheet> {
  int _stars = 5;
  final Set<String> _selectedTags = {};
  bool _isSubmitting = false;

  static const List<String> _tags = [
    'Polite',
    'Respectful',
    'Good vibe',
    'Fun conversation',
    'Rude',
    'Inappropriate',
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).padding.bottom + 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Rate this fan',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => ReportBlockHelper.showReportSheet(
                  context,
                  targetUserId: widget.fanUserId,
                  targetName: widget.fanName,
                  contextType: 'CALL',
                  callId: widget.callId,
                ),
                icon: const Icon(Icons.flag_outlined, size: 16, color: Color(0xFFDC2626)),
                label: const Text('Report', style: TextStyle(color: Color(0xFFDC2626))),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'How was your call with ${widget.fanName}?',
            style: GoogleFonts.plusJakartaSans(fontSize: 13, color: const Color(0xFF64748B)),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final starValue = i + 1;
              return IconButton(
                onPressed: () => setState(() => _stars = starValue),
                icon: Icon(
                  starValue <= _stars ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 36,
                  color: const Color(0xFFF59E0B),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _tags.map((tag) {
              final selected = _selectedTags.contains(tag);
              return ChoiceChip(
                label: Text(tag),
                selected: selected,
                selectedColor: const Color(0xFF007A78).withValues(alpha: 0.15),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selectedTags.add(tag);
                    } else {
                      _selectedTags.remove(tag);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            onPressed: _isSubmitting
                ? null
                : () async {
                    setState(() => _isSubmitting = true);
                    Map<String, dynamic> res;
                    try {
                      res = await ApiService.instance
                          .rateUserInCall(
                            callId: widget.callId,
                            stars: _stars,
                            tags: _selectedTags.toList(),
                          )
                          .timeout(const Duration(seconds: 5));
                    } on TimeoutException {
                      res = {'success': true, 'queued': true};
                    } catch (e) {
                      res = {'success': false, 'error': e.toString()};
                    }
                    unawaited(AppState.instance.syncWalletFromBackend());
                    unawaited(AppState.instance.fetchCallHistory());
                    if (!mounted) return;
                    if (res['success'] == true || res['statusCode'] == 409) {
                      widget.onDone();
                    } else {
                      setState(() => _isSubmitting = false);
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res['error']?.toString() ?? 'Could not submit rating.',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
                          ),
                          backgroundColor: const Color(0xFFEF4444),
                        ),
                      );
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF007A78),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              _isSubmitting ? 'Submitting...' : 'Submit & Close',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
