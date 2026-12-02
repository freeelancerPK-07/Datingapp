class NotificationPrefs {
  final bool callsEnabled;
  final bool followsEnabled;
  final bool likesEnabled;
  final bool callRequestsEnabled;
  final bool payoutsEnabled;
  final bool walletEnabled;
  final bool vibrate;
  final bool quietHoursEnabled;
  final int quietStartMinute;
  final int quietEndMinute;

  const NotificationPrefs({
    this.callsEnabled = true,
    this.followsEnabled = true,
    this.likesEnabled = true,
    this.callRequestsEnabled = true,
    this.payoutsEnabled = true,
    this.walletEnabled = true,
    this.vibrate = true,
    this.quietHoursEnabled = false,
    this.quietStartMinute = 1380,
    this.quietEndMinute = 420,
  });

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) {
    return NotificationPrefs(
      callsEnabled: json['callsEnabled'] != false,
      followsEnabled: json['followsEnabled'] != false,
      likesEnabled: json['likesEnabled'] != false,
      callRequestsEnabled: json['callRequestsEnabled'] != false,
      payoutsEnabled: json['payoutsEnabled'] != false,
      walletEnabled: json['walletEnabled'] != false,
      vibrate: json['vibrate'] != false,
      quietHoursEnabled: json['quietHoursEnabled'] == true,
      quietStartMinute: (json['quietStartMinute'] as num?)?.toInt() ?? 1380,
      quietEndMinute: (json['quietEndMinute'] as num?)?.toInt() ?? 420,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'callsEnabled': callsEnabled,
      'followsEnabled': followsEnabled,
      'likesEnabled': likesEnabled,
      'callRequestsEnabled': callRequestsEnabled,
      'payoutsEnabled': payoutsEnabled,
      'walletEnabled': walletEnabled,
      'vibrate': vibrate,
      'quietHoursEnabled': quietHoursEnabled,
      'quietStartMinute': quietStartMinute,
      'quietEndMinute': quietEndMinute,
    };
  }

  NotificationPrefs copyWith({
    bool? callsEnabled,
    bool? followsEnabled,
    bool? likesEnabled,
    bool? callRequestsEnabled,
    bool? payoutsEnabled,
    bool? walletEnabled,
    bool? vibrate,
    bool? quietHoursEnabled,
    int? quietStartMinute,
    int? quietEndMinute,
  }) {
    return NotificationPrefs(
      callsEnabled: callsEnabled ?? this.callsEnabled,
      followsEnabled: followsEnabled ?? this.followsEnabled,
      likesEnabled: likesEnabled ?? this.likesEnabled,
      callRequestsEnabled: callRequestsEnabled ?? this.callRequestsEnabled,
      payoutsEnabled: payoutsEnabled ?? this.payoutsEnabled,
      walletEnabled: walletEnabled ?? this.walletEnabled,
      vibrate: vibrate ?? this.vibrate,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartMinute: quietStartMinute ?? this.quietStartMinute,
      quietEndMinute: quietEndMinute ?? this.quietEndMinute,
    );
  }

  bool isQuietHoursNow() {
    if (!quietHoursEnabled || quietStartMinute == quietEndMinute) return false;
    final now = DateTime.now();
    final cur = now.hour * 60 + now.minute;
    if (quietStartMinute < quietEndMinute) {
      return cur >= quietStartMinute && cur < quietEndMinute;
    }
    return cur >= quietStartMinute || cur < quietEndMinute;
  }
}

class AppNotification {
  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final String? actorUserId;
  final DateTime? readAt;
  final DateTime createdAt;

  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.data = const {},
    this.actorUserId,
    this.readAt,
    required this.createdAt,
  });

  bool get isUnread => readAt == null;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'SYSTEM',
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      data: json['data'] is Map
          ? Map<String, dynamic>.from(json['data'] as Map)
          : const {},
      actorUserId: json['actorUserId']?.toString(),
      readAt: json['readAt'] != null ? DateTime.tryParse(json['readAt'].toString()) : null,
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  AppNotification copyWith({DateTime? readAt}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      data: data,
      actorUserId: actorUserId,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt,
    );
  }
}
