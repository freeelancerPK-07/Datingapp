import 'package:version1/models/creator_model.dart';

enum CallType {
  incoming,
  outgoing,
  missed,
  rejected,
  completed,
}

class CallRecord {
  final String id;
  final String creatorId;
  final String name;
  final int age;
  final String photoUrl;
  final CallType type;
  final DateTime timestamp;
  final int durationSeconds;
  final int coinsUsed;
  final bool isOnline;
  final bool isAvailableForCall;
  final String direction;
  final String endReason;
  final String status;
  final String durationFormatted;

  const CallRecord({
    required this.id,
    required this.creatorId,
    required this.name,
    this.age = 23,
    required this.photoUrl,
    required this.type,
    required this.timestamp,
    this.durationSeconds = 0,
    this.coinsUsed = 500,
    this.isOnline = true,
    this.isAvailableForCall = true,
    this.direction = 'OUTGOING',
    this.endReason = '',
    this.status = '',
    this.durationFormatted = '',
  });

  factory CallRecord.fromJson(Map<String, dynamic> json) {
    final rawDirection = (json['direction']?.toString() ?? 'OUTGOING').toUpperCase();
    final rawStatus = (json['status'] ?? json['type'])?.toString() ?? '';
    final statusUpper = rawStatus.toUpperCase();
    final rawEndReason = json['endReason']?.toString() ?? '';
    final endReasonUpper = rawEndReason.toUpperCase();
    final durSecs = (json['durationSecs'] as num?)?.toInt() ??
        (json['durationSeconds'] as num?)?.toInt() ??
        0;
    final coins = (json['coins'] as num?)?.toInt() ??
        (json['coinsUsed'] as num?)?.toInt() ??
        (json['totalCoins'] as num?)?.toInt() ??
        0;
    final rawPhoto =
        (json['otherUserPhoto'] ?? json['photoUrl'])?.toString() ?? '';
    final rawName =
        (json['otherUserName'] ?? json['name'])?.toString().trim() ?? '';

    CallType parsedType;
    if (statusUpper == 'NO_ANSWER' ||
        statusUpper == 'MISSED' ||
        endReasonUpper == 'NO_ANSWER') {
      parsedType = CallType.missed;
    } else if (statusUpper == 'REJECTED' ||
        statusUpper == 'DECLINED' ||
        endReasonUpper == 'REJECTED' ||
        endReasonUpper.contains('DECLINED')) {
      parsedType = CallType.rejected;
    } else if (statusUpper == 'ENDED' ||
        statusUpper == 'COMPLETED' ||
        durSecs > 0) {
      parsedType = CallType.completed;
    } else if (rawDirection == 'INCOMING') {
      parsedType = CallType.incoming;
    } else {
      parsedType = CallType.outgoing;
    }

    return CallRecord(
      id: json['id']?.toString() ?? '',
      creatorId: json['creatorId']?.toString() ?? '',
      name: rawName.isNotEmpty ? rawName : 'LinkUp Member',
      age: (json['age'] as num?)?.toInt() ?? 23,
      photoUrl: CreatorModel.sanitizeImageUrl(rawPhoto),
      type: parsedType,
      timestamp: DateTime.tryParse(
            (json['createdAt'] ?? json['timestamp'])?.toString() ?? '',
          ) ??
          DateTime.now(),
      durationSeconds: durSecs,
      coinsUsed: coins,
      isOnline: json['isOnline'] == true,
      isAvailableForCall: json['isAvailableForCall'] != false,
      direction: rawDirection,
      endReason: rawEndReason,
      status: rawStatus,
      durationFormatted: json['durationFormatted']?.toString() ?? '',
    );
  }

  String get durationText {
    if (durationFormatted.isNotEmpty) return durationFormatted;
    if (durationSeconds <= 0) return '0s';
    final mins = durationSeconds ~/ 60;
    final secs = durationSeconds % 60;
    if (mins > 0) {
      return '${mins}m ${secs}s';
    }
    return '${secs}s';
  }

  String get timeFormatted {
    final now = DateTime.now();
    final difference = now.difference(timestamp);
    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays == 1) {
      return 'Yesterday';
    } else {
      return '${timestamp.day}/${timestamp.month}';
    }
  }
}
