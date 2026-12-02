import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/models/call_record_model.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class CallingScreen extends StatefulWidget {
  final CreatorModel creator;
  final bool isVideoCall;
  final String? callId;
  final int durationMinutes;

  const CallingScreen({
    super.key,
    required this.creator,
    this.callId,
    this.isVideoCall = true,
    this.durationMinutes = 5,
  });

  @override
  State<CallingScreen> createState() => _CallingScreenState();
}

class _CallingScreenState extends State<CallingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  Timer? _statusPollTimer;
  StreamSubscription<Map<String, dynamic>>? _acceptedSub;
  StreamSubscription<Map<String, dynamic>>? _endedSub;
  String? _activeCallId;
  String _statusText = 'Connecting...';
  bool _isMuted = false;
  bool _isSpeaker = true;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _activeCallId = widget.callId;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.28).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    if (_activeCallId != null && _activeCallId!.isNotEmpty) {
      // Pre-initiated call: start ringing immediately
      Timer(const Duration(milliseconds: 250), () {
        if (mounted) setState(() => _statusText = 'Ringing...');
      });
      _startStatusPolling();
    } else {
      // Auto-initiate call directly from this screen
      _statusText = 'Connecting...';
      _initiateCall();
    }
  }

  Future<void> _initiateCall() async {
    try {
      final res = await AppState.instance.initiateCallToCreator(
        creatorId: widget.creator.id,
        callType: widget.isVideoCall ? 'VIDEO' : 'VOICE',
      );
      if (!mounted) return;

      if (res['success'] == true && res['callId'] != null) {
        _activeCallId = res['callId'] as String;
        setState(() => _statusText = 'Ringing...');
        _startStatusPolling();
      } else {
        final err = res['error']?.toString() ?? 'Unable to connect call.';
        setState(() => _statusText = 'Connection Failed');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600)),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 3),
          ),
        );
        Future.delayed(const Duration(milliseconds: 1800), () {
          if (mounted) Navigator.of(context).pop();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusText = 'Connection Error');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      Future.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  void _navigateToActiveCall(Map<String, dynamic> data) {
    if (_hasNavigated || !mounted || _activeCallId == null) return;
    _hasNavigated = true;
    _statusPollTimer?.cancel();
    _acceptedSub?.cancel();
    _endedSub?.cancel();

    final startedAt = data['startedAt'] != null ? DateTime.tryParse(data['startedAt'].toString()) : null;
    final endsAt = data['endsAt'] != null ? DateTime.tryParse(data['endsAt'].toString()) : null;
    final serverNow = data['serverNow'] != null ? DateTime.tryParse(data['serverNow'].toString()) : null;
    final remaining = (data['remainingSeconds'] as num?)?.toInt();

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ActiveCallScreen(
          creator: widget.creator,
          isVideoCall: widget.isVideoCall,
          callId: _activeCallId!,
          isCaller: true,
          initialDurationSeconds: remaining,
          startedAt: startedAt,
          endsAt: endsAt,
          serverNow: serverNow,
        ),
      ),
    );
  }

  void _startStatusPolling() {
    if (_activeCallId == null) return;
    AppState.instance.joinCallRoom(_activeCallId!);

    _acceptedSub?.cancel();
    _acceptedSub = AppState.instance.onCallAccepted.listen((data) {
      if (data['callId']?.toString() == _activeCallId) {
        _navigateToActiveCall(data);
      }
    });

    _endedSub?.cancel();
    _endedSub = AppState.instance.onCallEnded.listen((data) {
      if (_hasNavigated || !mounted) return;
      if (data['callId']?.toString() == _activeCallId) {
        _hasNavigated = true;
        _statusPollTimer?.cancel();
        setState(() => _statusText = 'Call Declined');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${widget.creator.name} declined or missed the call.',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 3),
          ),
        );
        Navigator.pop(context);
      }
    });

    _statusPollTimer?.cancel();
    _statusPollTimer = Timer.periodic(const Duration(milliseconds: 600), (timer) async {
      if (!mounted || _activeCallId == null || _hasNavigated) {
        timer.cancel();
        return;
      }
      try {
        final res = await ApiService.instance.getCallStatus(_activeCallId!);
        if (res['success'] == true && res['data'] != null) {
          final data = Map<String, dynamic>.from(res['data'] as Map);
          final status = data['status'] as String?;
          if (status == 'CONNECTED' || status == 'ACTIVE') {
            timer.cancel();
            _navigateToActiveCall(data);
          } else if (status == 'REJECTED' || status == 'ENDED' || status == 'COMPLETED') {
            timer.cancel();
            if (!mounted || _hasNavigated) return;
            _hasNavigated = true;
            setState(() => _statusText = 'Call Declined');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '${widget.creator.name} declined or missed the call.',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
                ),
                backgroundColor: const Color(0xFFEF4444),
                duration: const Duration(seconds: 3),
              ),
            );
            Navigator.pop(context);
          }
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _statusPollTimer?.cancel();
    _acceptedSub?.cancel();
    _endedSub?.cancel();
    super.dispose();
  }

  void _cancelCall() {
    _statusPollTimer?.cancel();
    if (_activeCallId != null && _activeCallId!.isNotEmpty) {
      ApiService.instance.rejectCall(_activeCallId!, reason: 'USER_CANCELLED');
    }

    // Record cancelled/declined call in Call History
    AppState.instance.addCallRecord(
      CallRecord(
        id: 'call_${DateTime.now().millisecondsSinceEpoch}',
        creatorId: widget.creator.id,
        name: widget.creator.name,
        age: widget.creator.age,
        photoUrl: widget.creator.photoUrl,
        type: CallType.rejected,
        timestamp: DateTime.now(),
        durationSeconds: 0,
        coinsUsed: 0,
        isOnline: widget.creator.isOnline,
        isAvailableForCall: true,
      ),
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Call cancelled • 0 Coins deducted',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
        ),
        backgroundColor: const Color(0xFF111111),
        duration: const Duration(seconds: 2),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final creator = widget.creator;

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background photo with heavy dark blur
          if (creator.photoUrl.isNotEmpty && !creator.photoUrl.startsWith('blob:') && creator.photoUrl.startsWith('http'))
            Image.network(
              creator.photoUrl,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(color: const Color(0xFF0F172A)),
            )
          else
            Container(color: const Color(0xFF0F172A)),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF0F172A).withValues(alpha: 0.92),
                  const Color(0xFF0F172A).withValues(alpha: 0.82),
                  const Color(0xFF0F172A).withValues(alpha: 0.95),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                children: [
                  const SizedBox(height: 20),

                  // Call Type Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.isVideoCall ? Icons.videocam_rounded : Icons.call_rounded,
                          color: const Color(0xFF007A78),
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.isVideoCall ? 'Encrypted Video Connection' : 'Voice Call',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 2),

                  // Radar Pulsing Avatar
                  AnimatedBuilder(
                    animation: _pulseAnimation,
                    builder: (context, child) {
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 140 * _pulseAnimation.value,
                            height: 140 * _pulseAnimation.value,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF007A78).withValues(
                                alpha: (1.3 - _pulseAnimation.value).clamp(0.0, 0.4),
                              ),
                            ),
                          ),
                          Container(
                            width: 120,
                            height: 120,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFF007A78), width: 3),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66FF3D9A),
                                  blurRadius: 24,
                                  offset: Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: (creator.photoUrl.isNotEmpty &&
                                      !creator.photoUrl.startsWith('blob:') &&
                                      creator.photoUrl.startsWith('http'))
                                  ? Image.network(
                                      creator.photoUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) => Container(
                                        color: const Color(0xFF1E293B),
                                        child: const Icon(Icons.person, color: Colors.white54, size: 50),
                                      ),
                                    )
                                  : Container(
                                      color: const Color(0xFF1E293B),
                                      child: const Icon(Icons.person, color: Colors.white54, size: 50),
                                    ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 28),

                  // Creator Name
                  Text(
                    creator.name,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Location
                  Text(
                    creator.location,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white60,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Status Text (Calling... / Ringing...)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      _statusText,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFFFFD43B),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),

                  const Spacer(flex: 3),

                  // Call in-progress rate info
                  Text(
                    'Rate: ${creator.diamondsPerMin} / minute',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Diamonds deducted only after call connects',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white38,
                      fontSize: 11.5,
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Bottom Controls (Mute, Cancel Call, Speaker)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      // Mute Button
                      GestureDetector(
                        onTap: () => setState(() => _isMuted = !_isMuted),
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: _isMuted
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                            color: _isMuted ? const Color(0xFF0F172A) : Colors.white,
                            size: 24,
                          ),
                        ),
                      ),

                      // Red End / Cancel Call Button
                      GestureDetector(
                        onTap: _cancelCall,
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                            color: Color(0xFFDC2626),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x66DC2626),
                                blurRadius: 20,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.call_end_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                      ),

                      // Speaker Button
                      GestureDetector(
                        onTap: () => setState(() => _isSpeaker = !_isSpeaker),
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: _isSpeaker
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isSpeaker ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                            color: _isSpeaker ? const Color(0xFF0F172A) : Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
