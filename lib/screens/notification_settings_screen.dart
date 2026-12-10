import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/notification_models.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _devicePowerChannel =
      MethodChannel('com.example.version1/device_power');

  bool? _isIgnoringBatteryOptimizations;
  bool _checkingPower = false;
  bool _sendingTest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppState.instance.loadNotificationPrefs();
    _checkBatteryOptimizationStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkBatteryOptimizationStatus();
    }
  }

  Future<void> _checkBatteryOptimizationStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (mounted) setState(() => _checkingPower = true);
    try {
      final result = await _devicePowerChannel
          .invokeMethod<bool>('isIgnoringBatteryOptimizations');
      if (mounted) {
        setState(() => _isIgnoringBatteryOptimizations = result ?? false);
      }
    } catch (_) {
      // Channel may not be available in widget tests or non-Android hosts
    } finally {
      if (mounted) setState(() => _checkingPower = false);
    }
  }

  Future<void> _requestIgnoreBatteryOptimizations() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _devicePowerChannel
          .invokeMethod('requestIgnoreBatteryOptimizations');
      await Future.delayed(const Duration(milliseconds: 500));
      await _checkBatteryOptimizationStatus();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open battery settings: $e')),
        );
      }
    }
  }

  Future<void> _openAutoStartSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _devicePowerChannel.invokeMethod('openAutoStartSettings');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open auto-start settings: $e')),
        );
      }
    }
  }

  Future<void> _sendTestNotification() async {
    if (_sendingTest) return;
    setState(() => _sendingTest = true);
    final res = await ApiService.instance.sendTestNotification();
    if (!mounted) return;
    setState(() => _sendingTest = false);
    final ok = res['success'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Test alert sent! Check your notification shade or lock screen.'
              : (res['error']?.toString() ?? 'Could not send test notification.'),
        ),
        backgroundColor: ok ? LinkUpTheme.primaryTeal : const Color(0xFFDC2626),
      ),
    );
  }

  Future<void> _openAndroidSoundSettings() async {
    if (kIsWeb) return;
    try {
      const intent = AndroidIntent(action: 'android.settings.SOUND_SETTINGS');
      await intent.launch();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Open your phone Sound Settings to change ringtone ($e)')),
        );
      }
    }
  }

  Future<void> _openAndroidAppSettings() async {
    if (kIsWeb) return;
    try {
      const intent = AndroidIntent(
        action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
        data: 'package:com.example.version1',
      );
      await intent.launch();
    } catch (_) {
      try {
        const fallback = AndroidIntent(action: 'android.settings.SETTINGS');
        await fallback.launch();
      } catch (_) {}
    }
  }

  String _formatMinute(int totalMinutes) {
    final h = (totalMinutes ~/ 60) % 24;
    final m = totalMinutes % 60;
    final period = h >= 12 ? 'PM' : 'AM';
    final hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '$hour12:${m.toString().padLeft(2, '0')} $period';
  }

  Future<void> _pickQuietTime({required bool isStart, required NotificationPrefs prefs}) async {
    final initialMin = isStart ? prefs.quietStartMinute : prefs.quietEndMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initialMin ~/ 60, minute: initialMin % 60),
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    final next = isStart
        ? prefs.copyWith(quietStartMinute: minutes)
        : prefs.copyWith(quietEndMinute: minutes);
    await _savePref(next);
  }

  Future<void> _savePref(NotificationPrefs next) async {
    final ok = await AppState.instance.updateNotificationPrefs(next);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save notification preference. Reverted.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final appState = AppState.instance;
        final prefs = appState.notificationPrefs;
        final isCreator = appState.isCreator;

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
              'Notification Settings',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              await Future.wait([
                AppState.instance.loadNotificationPrefs(),
                _checkBatteryOptimizationStatus(),
              ]);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.all(16),
            children: [
              if (!appState.batteryCardDismissed) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFCEF1EB), width: 1.4),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.battery_saver_rounded, color: LinkUpTheme.primaryTeal, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Calls not ringing when the app is closed?',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: LinkUpTheme.darkSlate,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => appState.dismissBatteryCard(),
                            icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF94A3B8)),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '1. Tap below to open App Settings.\n'
                        '2. Open Battery and choose Unrestricted / No restrictions.\n'
                        '3. Enable Autostart / Background activity (especially on Xiaomi, Oppo, Vivo, Realme, and Samsung devices).',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          height: 1.45,
                          color: const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openAndroidAppSettings,
                          icon: const Icon(Icons.settings_outlined, size: 18, color: LinkUpTheme.primaryTeal),
                          label: Text(
                            'Allow background activity',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700,
                              color: LinkUpTheme.primaryTeal,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: LinkUpTheme.primaryTeal),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              _sectionHeader('Calls'),
              const SizedBox(height: 8),
              _card(
                children: [
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('Incoming calls', style: _titleStyle()),
                    value: prefs.callsEnabled,
                    onChanged: (v) => _savePref(prefs.copyWith(callsEnabled: v)),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  ListTile(
                    leading: const Icon(Icons.music_note_rounded, color: LinkUpTheme.primaryTeal),
                    title: Text('Call ringtone', style: _titleStyle()),
                    subtitle: Text(
                      'Phone default — Change it in your phone\'s sound settings',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF64748B)),
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: Color(0xFF94A3B8)),
                    onTap: _openAndroidSoundSettings,
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('Vibrate', style: _titleStyle()),
                    value: prefs.vibrate,
                    onChanged: (v) => _savePref(prefs.copyWith(vibrate: v)),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('Quiet hours', style: _titleStyle()),
                    subtitle: Text(
                      'Mute ringtone and social alerts during scheduled hours',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF64748B)),
                    ),
                    value: prefs.quietHoursEnabled,
                    onChanged: (v) => _savePref(prefs.copyWith(quietHoursEnabled: v)),
                  ),
                  if (prefs.quietHoursEnabled) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _pickQuietTime(isStart: true, prefs: prefs),
                              child: Text('From ${_formatMinute(prefs.quietStartMinute)}'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _pickQuietTime(isStart: false, prefs: prefs),
                              child: Text('To ${_formatMinute(prefs.quietEndMinute)}'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Uses your phone\'s ringer volume. In silent mode calls will only show on screen.',
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF64748B)),
                ),
              ),

              const SizedBox(height: 20),
              _sectionHeader('Activity'),
              const SizedBox(height: 8),
              _card(
                children: [
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('New followers', style: _titleStyle()),
                    value: prefs.followsEnabled,
                    onChanged: (v) => _savePref(prefs.copyWith(followsEnabled: v)),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('Likes', style: _titleStyle()),
                    value: prefs.likesEnabled,
                    onChanged: (v) => _savePref(prefs.copyWith(likesEnabled: v)),
                  ),
                  if (isCreator) ...[
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    SwitchListTile.adaptive(
                      activeTrackColor: LinkUpTheme.primaryTeal,
                      title: Text('Call requests', style: _titleStyle()),
                      value: prefs.callRequestsEnabled,
                      onChanged: (v) => _savePref(prefs.copyWith(callRequestsEnabled: v)),
                    ),
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    SwitchListTile.adaptive(
                      activeTrackColor: LinkUpTheme.primaryTeal,
                      title: Text('Payouts', style: _titleStyle()),
                      value: prefs.payoutsEnabled,
                      onChanged: (v) => _savePref(prefs.copyWith(payoutsEnabled: v)),
                    ),
                  ],
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  SwitchListTile.adaptive(
                    activeTrackColor: LinkUpTheme.primaryTeal,
                    title: Text('Wallet & low balance', style: _titleStyle()),
                    value: prefs.walletEnabled,
                    onChanged: (v) => _savePref(prefs.copyWith(walletEnabled: v)),
                  ),
                ],
              ),

              const SizedBox(height: 20),
              _sectionHeader('Background & Lock-Screen Delivery'),
              const SizedBox(height: 8),
              _buildBackgroundDeliveryCard(),
              const SizedBox(height: 24),
            ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBackgroundDeliveryCard() {
    final bool isUnrestricted = _isIgnoringBatteryOptimizations == true;
    final String statusText;
    final Color statusColor;
    final IconData statusIcon;

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      statusText = 'Available on Android devices';
      statusColor = const Color(0xFF64748B);
      statusIcon = Icons.info_outline_rounded;
    } else if (_checkingPower && _isIgnoringBatteryOptimizations == null) {
      statusText = 'Checking battery optimization status...';
      statusColor = const Color(0xFF64748B);
      statusIcon = Icons.hourglass_top_rounded;
    } else if (isUnrestricted) {
      statusText = 'Unrestricted — Background calls & alerts allowed';
      statusColor = const Color(0xFF0F766E);
      statusIcon = Icons.verified_rounded;
    } else {
      statusText = 'Battery optimized — Calls may be delayed when locked';
      statusColor = const Color(0xFFD97706);
      statusIcon = Icons.warning_amber_rounded;
    }

    return _card(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(statusIcon, size: 20, color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      statusText,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Allow LinkUp to run unrestricted in the background so incoming calls ring even when the screen is locked.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  height: 1.45,
                  color: const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: isUnrestricted
                          ? _checkBatteryOptimizationStatus
                          : _requestIgnoreBatteryOptimizations,
                      icon: Icon(
                        isUnrestricted
                            ? Icons.refresh_rounded
                            : Icons.bolt_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isUnrestricted
                            ? 'Refresh Status'
                            : 'Allow Background Calls',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: LinkUpTheme.primaryTeal,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openAutoStartSettings,
                      icon: const Icon(
                        Icons.settings_applications_rounded,
                        size: 18,
                        color: LinkUpTheme.darkSlate,
                      ),
                      label: Text(
                        'Auto-Start Settings',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: LinkUpTheme.darkSlate,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sendingTest ? null : _sendTestNotification,
                      icon: _sendingTest
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: LinkUpTheme.primaryTeal,
                              ),
                            )
                          : const Icon(
                              Icons.notifications_active_outlined,
                              size: 18,
                              color: LinkUpTheme.primaryTeal,
                            ),
                      label: Text(
                        _sendingTest ? 'Sending...' : 'Send Test Notification',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: LinkUpTheme.primaryTeal,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: LinkUpTheme.primaryTeal),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(String title) {
    return Text(
      title,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 14,
        fontWeight: FontWeight.w800,
        color: const Color(0xFF475569),
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(children: children),
    );
  }

  TextStyle _titleStyle() => GoogleFonts.plusJakartaSans(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: LinkUpTheme.darkSlate,
      );
}
