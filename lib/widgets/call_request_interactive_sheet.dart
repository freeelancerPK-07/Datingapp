import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/recharge_packages_sheet.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';

enum _CallRequestPhase { sending, waiting, accepted, declined, error }

class CallRequestInteractiveSheet extends StatefulWidget {
  final CreatorModel creator;
  final int durationMinutes;
  final void Function(String? requestId)? onRequestSent;
  final VoidCallback? onCancelled;

  const CallRequestInteractiveSheet({
    super.key,
    required this.creator,
    required this.durationMinutes,
    this.onRequestSent,
    this.onCancelled,
  });

  static Future<void> show(
    BuildContext context, {
    required CreatorModel creator,
    required int durationMinutes,
    void Function(String? requestId)? onRequestSent,
    VoidCallback? onCancelled,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CallRequestInteractiveSheet(
        creator: creator,
        durationMinutes: durationMinutes,
        onRequestSent: onRequestSent,
        onCancelled: onCancelled,
      ),
    );
  }

  @override
  State<CallRequestInteractiveSheet> createState() =>
      _CallRequestInteractiveSheetState();
}

class _CallRequestInteractiveSheetState
    extends State<CallRequestInteractiveSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  _CallRequestPhase _phase = _CallRequestPhase.sending;
  String? _requestId;
  String _errorMessage = '';
  int _elapsedSeconds = 0;
  bool _isCancelling = false;
  Timer? _elapsedTimer;
  StreamSubscription<Map<String, dynamic>>? _callRequestSub;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          (_phase == _CallRequestPhase.sending ||
              _phase == _CallRequestPhase.waiting)) {
        setState(() => _elapsedSeconds++);
      }
    });

    _callRequestSub = AppState.instance.callRequestEventStream.listen((data) {
      if (!mounted) return;
      final cid = data['creatorId']?.toString() ?? '';
      if (cid.isNotEmpty &&
          cid != widget.creator.id &&
          cid != widget.creator.userId) {
        return;
      }
      final status = (data['status']?.toString() ?? '').toUpperCase();
      if (status == 'ACCEPTED') {
        setState(() => _phase = _CallRequestPhase.accepted);
        Future.delayed(const Duration(milliseconds: 700), () {
          if (mounted) Navigator.of(context).pop();
        });
      } else if (status == 'DECLINED' ||
          status == 'CANCELLED' ||
          status == 'EXPIRED') {
        final reason = data['reason']?.toString() ?? '';
        setState(() {
          _phase = _CallRequestPhase.declined;
          _errorMessage = reason == 'INSUFFICIENT_COINS'
              ? 'Request cancelled: insufficient coins.'
              : '${widget.creator.name} is unavailable right now. Try another creator!';
        });
      }
    });

    _sendRequest();
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _callRequestSub?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  String _formatElapsed(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _sendRequest() async {
    setState(() {
      _phase = _CallRequestPhase.sending;
      _errorMessage = '';
      _elapsedSeconds = 0;
    });

    final res = await ApiService.instance.requestCreatorCall(
      widget.creator.id,
      durationMinutes: widget.durationMinutes,
    );
    if (!mounted) return;

    if (res['sent'] == true || res['success'] == true) {
      HapticFeedback.lightImpact();
      final reqId = res['requestId']?.toString();
      widget.onRequestSent?.call(reqId);
      setState(() {
        _requestId = reqId;
        _phase = _CallRequestPhase.waiting;
        _elapsedSeconds = 0;
      });
    } else if (res['statusCode'] == 402 || res['code'] == 'INSUFFICIENT_COINS') {
      final messenger = ScaffoldMessenger.of(context);
      final nav = Navigator.of(context);
      final navContext = nav.context;
      nav.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res['error']?.toString() ?? 'Insufficient coins to request a call.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      if (navContext.mounted) {
        RechargePackagesSheet.show(navContext);
      }
    } else if (res['statusCode'] == 429) {
      final secs = (res['retryAfterSeconds'] as num?)?.toInt() ?? 0;
      final mins = (secs / 60).ceil();
      setState(() {
        _phase = _CallRequestPhase.error;
        _errorMessage = mins > 0
            ? 'You already requested ${widget.creator.name}. Please wait ~$mins min before requesting again.'
            : (res['error']?.toString() ?? 'Request limit reached.');
      });
    } else {
      setState(() {
        _phase = _CallRequestPhase.error;
        _errorMessage =
            res['error']?.toString() ?? 'Could not send request. Please retry.';
      });
    }
  }

  Future<void> _cancelRequest() async {
    if (_isCancelling) return;
    HapticFeedback.lightImpact();
    setState(() => _isCancelling = true);
    if (_requestId != null && _requestId!.isNotEmpty) {
      await ApiService.instance.cancelCreatorCallRequest(_requestId!);
    }
    if (!mounted) return;
    widget.onCancelled?.call();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Call request cancelled.',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
        ),
        backgroundColor: LinkUpTheme.darkSlate,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avatarProvider = getAppImageProvider(widget.creator.photoUrl);

    return Container(
      padding: EdgeInsets.fromLTRB(
        22,
        14,
        22,
        MediaQuery.of(context).padding.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE5E7EB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              final scale = (_phase == _CallRequestPhase.sending ||
                      _phase == _CallRequestPhase.waiting)
                  ? 1.0 + (_pulseController.value * 0.14)
                  : 1.0;
              final ringColor = _phase == _CallRequestPhase.error ||
                      _phase == _CallRequestPhase.declined
                  ? const Color(0xFFF59E0B)
                  : LinkUpTheme.primaryTeal;

              return Stack(
                alignment: Alignment.center,
                children: [
                  Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 86,
                      height: 86,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ringColor.withValues(
                          alpha: 0.14 - (_pulseController.value * 0.06),
                        ),
                      ),
                    ),
                  ),
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: const Color(0xFFE5F7F4),
                    backgroundImage: avatarProvider,
                    child: avatarProvider == null
                        ? Text(
                            widget.creator.name.isNotEmpty
                                ? widget.creator.name[0].toUpperCase()
                                : 'C',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: LinkUpTheme.primaryTeal,
                            ),
                          )
                        : null,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            _titleText(),
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: LinkUpTheme.darkSlate,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _subtitleText(),
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: const Color(0xFF64748B),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (_phase == _CallRequestPhase.sending ||
              _phase == _CallRequestPhase.waiting)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FAF8),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFCEF1EB)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_phase == _CallRequestPhase.sending)
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: LinkUpTheme.primaryTeal,
                      ),
                    )
                  else
                    const Icon(
                      Icons.notifications_active_rounded,
                      size: 14,
                      color: LinkUpTheme.primaryTeal,
                    ),
                  const SizedBox(width: 6),
                  Text(
                    _phase == _CallRequestPhase.sending
                        ? 'Connecting • ${_formatElapsed(_elapsedSeconds)}'
                        : 'Waiting • ${_formatElapsed(_elapsedSeconds)} • ${widget.durationMinutes} Mins',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: LinkUpTheme.primaryTeal,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          if (_phase == _CallRequestPhase.waiting) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(context).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: LinkUpTheme.primaryTeal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  'Keep Browsing',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                onPressed: _isCancelling ? null : _cancelRequest,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  _isCancelling ? 'Cancelling...' : 'Cancel Request',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ),
            ),
          ] else if (_phase == _CallRequestPhase.sending) ...[
            SizedBox(
              width: double.infinity,
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Hide & Continue Browsing',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: LinkUpTheme.primaryTeal,
                  ),
                ),
              ),
            ),
          ] else if (_phase == _CallRequestPhase.error) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _sendRequest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LinkUpTheme.primaryTeal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  'Try Again',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Close',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF64748B),
                ),
              ),
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: LinkUpTheme.primaryTeal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  'Got It',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _titleText() {
    switch (_phase) {
      case _CallRequestPhase.sending:
        return 'Sending ${widget.durationMinutes}-Min Request...';
      case _CallRequestPhase.waiting:
        return 'Waiting for ${widget.creator.name}';
      case _CallRequestPhase.accepted:
        return '${widget.creator.name} Accepted!';
      case _CallRequestPhase.declined:
        return 'Creator Unavailable';
      case _CallRequestPhase.error:
        return 'Could Not Send Request';
    }
  }

  String _subtitleText() {
    switch (_phase) {
      case _CallRequestPhase.sending:
        return _elapsedSeconds >= 2
            ? 'Waking up server & notifying ${widget.creator.name}, almost there...'
            : 'Notifying ${widget.creator.name} for a ${widget.durationMinutes}-minute video call.';
      case _CallRequestPhase.waiting:
        return 'You can keep browsing freely — your phone will ring as soon as ${widget.creator.name} accepts!';
      case _CallRequestPhase.accepted:
        return 'Connecting your live video call now...';
      case _CallRequestPhase.declined:
      case _CallRequestPhase.error:
        return _errorMessage;
    }
  }
}
