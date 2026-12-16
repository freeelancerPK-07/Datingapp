import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/creator_model.dart';

class ApiService {
  static final ApiService instance = ApiService._internal();
  factory ApiService() => instance;
  ApiService._internal();

  String _resolvedBaseUrl = productionUrl;
  String? _authToken;
  String? _currentUserId;

  String? get authToken => _authToken;

  void setCurrentUserId(String? userId) {
    _currentUserId = (userId != null && userId.isNotEmpty) ? userId : null;
  }

  void setAuthToken(String token) {
    _authToken = token;
    if (kDebugMode) {
      debugPrint('[ApiService] Auth token updated: ${_authToken != null && _authToken!.length > 10 ? _authToken!.substring(0, 10) : ''}...');
    }
  }

  void clearAuthToken() {
    _authToken = null;
    _currentUserId = null;
    if (kDebugMode) {
      debugPrint('[ApiService] Auth token cleared.');
    }
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_authToken != null && _authToken!.isNotEmpty) 'Authorization': 'Bearer $_authToken',
  };

  static const String productionUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://linkup-jwzs.onrender.com/api/v1',
  );

  dynamic _safeJsonDecode(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  Map<String, dynamic> _safeJsonMap(http.Response res) {
    final decoded = _safeJsonDecode(res.body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return <String, dynamic>{
      'success': res.statusCode >= 200 && res.statusCode < 300,
      'statusCode': res.statusCode,
    };
  }

  void _log(String msg) {
    if (kDebugMode) {
      debugPrint(msg);
    }
  }

  /// Returns appropriate base URL based on platform & connectivity
  String get baseUrl {
    if (_resolvedBaseUrl.isNotEmpty) return _resolvedBaseUrl;
    return productionUrl;
  }

  /// Instantly binds to production backend and pre-warms Render container in the background
  Future<void> probeBackendUrl() async {
    _resolvedBaseUrl = productionUrl;
    // Fire-and-forget background ping to wake Render server immediately without blocking UI
    unawaited(
      http
          .get(Uri.parse('$productionUrl/creators'))
          .timeout(const Duration(seconds: 4))
          .catchError((_) => http.Response('', 500)),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Creators API
  // ---------------------------------------------------------------------------
  bool lastCreatorsFetchFailed = false;

  Future<List<CreatorModel>> fetchCreators() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/creators'), headers: _headers).timeout(
            const Duration(seconds: 6),
          );
      if (res.statusCode == 200) {
        final data = _safeJsonMap(res);
        if (data['success'] == true && data['data'] is List) {
          lastCreatorsFetchFailed = false;
          final list = data['data'] as List;
          return list
              .whereType<Map>()
              .map((c) => CreatorModel.fromJson(Map<String, dynamic>.from(c)))
              .toList();
        }
      }
      lastCreatorsFetchFailed = true;
    } catch (e) {
      lastCreatorsFetchFailed = true;
      _log('[ApiService] Failed to fetch creators from backend: $e');
    }
    return [];
  }

  // ---------------------------------------------------------------------------
  // 2. Auth API (Phone OTP & Email Auth)
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> sendPhoneOtp(String phone) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/phone/send-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'phone': phone}),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Send OTP error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Resend phone OTP via MSG91 Widget
  Future<Map<String, dynamic>> resendPhoneOtp(String requestId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/phone/resend-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'requestId': requestId}),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Resend OTP error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> verifyPhoneOtp(String phone, String requestId, String otp) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/phone/verify-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'phone': phone, 'requestId': requestId, 'otp': otp}),
      );
      final data = _safeJsonMap(res);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      _log('[ApiService] Verify OTP error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> loginWithMsg91Token({
    required String phone,
    required String accessToken,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/phone/msg91-login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'phone': phone,
          'accessToken': accessToken,
        }),
      );
      final data = _safeJsonMap(res);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      _log('[ApiService] MSG91 login error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> registerEmail({
    required String email,
    required String password,
    String? name,
    String? phone,
  }) async {
    try {
      final payload = <String, dynamic>{
        'email': email,
        'password': password,
      };
      if (name != null && name.isNotEmpty) payload['name'] = name;
      if (phone != null && phone.isNotEmpty) payload['phone'] = phone;

      final res = await http.post(
        Uri.parse('$baseUrl/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );
      final data = _safeJsonMap(res);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      _log('[ApiService] Register error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> loginEmail({
    required String email,
    required String password,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'password': password,
        }),
      );
      final data = _safeJsonMap(res);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      _log('[ApiService] Login error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> syncFirebaseUser({
    required String email,
    String? name,
    String? avatarUrl,
    String? idToken,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/auth/firebase-sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              if (name != null && name.isNotEmpty) 'name': name,
              if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
              if (idToken != null && idToken.isNotEmpty) 'idToken': idToken,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final data = _safeJsonMap(res);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      _log('[ApiService] Firebase sync error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getMe({String? userId}) async {
    try {
      final uri = Uri.parse('$baseUrl/auth/me${userId != null ? '?userId=$userId' : ''}');
      final res = await http.get(uri, headers: _headers);
      if (res.statusCode == 200) {
        final data = _safeJsonMap(res);
        data['statusCode'] = res.statusCode;
        return data;
      }
      return {'success': false, 'statusCode': res.statusCode, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      _log('[ApiService] getMe error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Wallet & Recharge API (Simulated Instant Top-up)
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>?> fetchWalletStatus(String userId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/wallet/balance?userId=$userId'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        return _safeJsonMap(res);
      }
    } catch (e) {
      _log('[ApiService] Fetch wallet status error: $e');
    }
    return null;
  }

  Future<int?> fetchWalletBalance(String userId) async {
    final data = await fetchWalletStatus(userId);
    return (data?['balance'] as num?)?.toInt();
  }

  Future<Map<String, dynamic>> claimWelcomeBonus() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/wallet/claim-welcome-bonus'),
        headers: _headers,
      );
      final data = _safeJsonMap(res);
      if (res.statusCode >= 200 && res.statusCode < 300 && data['success'] == true) {
        return data;
      }
      return {
        'success': false,
        'statusCode': res.statusCode,
        'error': data['error']?.toString() ?? 'Could not claim welcome bonus.',
      };
    } catch (e) {
      _log('[ApiService] Claim welcome bonus error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<List<Map<String, dynamic>>> fetchWalletTransactions({
    String? userId,
    String period = 'all',
    int limit = 200,
  }) async {
    try {
      final effectiveUid = (userId != null && userId.isNotEmpty) ? userId : _currentUserId;
      final params = <String, String>{
        'period': period,
        'limit': '$limit',
        if (effectiveUid != null && effectiveUid.isNotEmpty) 'userId': effectiveUid,
      };
      final uri = Uri.parse('$baseUrl/wallet/transactions').replace(queryParameters: params);
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final decoded = _safeJsonMap(res);
        final rawList = decoded['data'] ?? decoded['transactions'];
        if (rawList is List) {
          return rawList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      } else {
        _log('[ApiService] fetchWalletTransactions HTTP ${res.statusCode}');
      }
    } catch (e) {
      _log('[ApiService] fetchWalletTransactions error: $e');
    }
    return [];
  }

  Future<Map<String, dynamic>> rechargeWallet({
    required String userId,
    required int coins,
    required double amountInr,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/wallet/recharge'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'coins': coins,
          'amountInr': amountInr,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Recharge error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Calling API
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> initiateCall({
    required String callerId,
    required String creatorId,
    String callType = 'VIDEO',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/initiate'),
        headers: _headers,
        body: jsonEncode({
          'callerId': callerId,
          'creatorId': creatorId,
          'callType': callType,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Initiate call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> checkIncomingCall({String? userId, String? creatorId}) async {
    try {
      final id = (userId != null && userId.isNotEmpty) ? userId : (creatorId ?? '');
      final query = 'userId=$id&creatorId=$id';
      final res = await http.get(
        Uri.parse('$baseUrl/calls/incoming?$query'),
        headers: _headers,
      ).timeout(const Duration(seconds: 4));
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Check incoming call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<List<Map<String, dynamic>>> fetchCallHistory({String? userId}) async {
    try {
      final effectiveUid = (userId != null && userId.isNotEmpty) ? userId : _currentUserId;
      final uri = (effectiveUid != null && effectiveUid.isNotEmpty)
          ? Uri.parse('$baseUrl/calls/history?userId=$effectiveUid')
          : Uri.parse('$baseUrl/calls/history');
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = _safeJsonMap(res);
        final rawList = decoded['calls'] ?? decoded['data'];
        if (rawList is List) {
          return rawList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (e) {
      _log('[ApiService] fetchCallHistory error: $e');
    }
    return [];
  }

  Future<Map<String, dynamic>> getCallStatus(String callId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/calls/$callId/status'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Get call status error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> inviteUserToCall({
    required String creatorUserId,
    required String targetUserId,
    String callType = 'VIDEO',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/invite-user'),
        headers: _headers,
        body: jsonEncode({
          'creatorUserId': creatorUserId,
          'targetUserId': targetUserId,
          'callType': callType,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Invite user to call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> updateFcmToken({
    required String userId,
    required String fcmToken,
  }) async {
    try {
      final res = await http.put(
        Uri.parse('$baseUrl/profile/fcm-token'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'fcmToken': fcmToken,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Update FCM token error: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> fetchMyInteractions() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/my-interactions'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final data = _safeJsonMap(res);
        if (data['success'] == true) {
          final liked = (data['likedCreatorIds'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
          final followed = (data['followedCreatorIds'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
          return {
            'success': true,
            'likedCreatorIds': liked,
            'followedCreatorIds': followed,
          };
        }
      }
    } catch (e) {
      _log('[ApiService] Fetch my interactions error: $e');
    }
    return {
      'success': false,
      'likedCreatorIds': <String>[],
      'followedCreatorIds': <String>[],
    };
  }

  Future<Map<String, dynamic>> interactWithCreator({
    required String creatorId,
    required String userId,
    required String action,
    required bool active,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/$creatorId/interact'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'action': action,
          'active': active,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Creator interact error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> acceptCall(String callId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/accept'),
        headers: _headers,
      );
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } catch (e) {
      _log('[ApiService] Accept call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> rejectCall(String callId, {String reason = 'CREATOR_DECLINED'}) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/reject'),
        headers: _headers,
        body: jsonEncode({'reason': reason}),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Reject call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> endCall({
    required String callId,
    required int durationSeconds,
    String reason = 'USER_HANGUP',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/end'),
        headers: _headers,
        body: jsonEncode({
          'durationSeconds': durationSeconds,
          'endReason': reason,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] End call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getAgoraCallCredentials(String callId) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/calls/$callId/agora-credentials'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] getAgoraCallCredentials error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 5. Profile Sync & Creator Registration
  // ---------------------------------------------------------------------------
  Future<bool> registerAsCreator({
    required String userId,
    required String profession,
    required int videoCallPrice,
    int voiceCallPrice = 300,
    int photoPrice = 200,
    String? bio,
    List<String>? tags,
    List<String>? languages,
    String tier = 'VIP',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/register'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'profession': profession,
          'videoCallPrice': videoCallPrice,
          'voiceCallPrice': voiceCallPrice,
          'photoPrice': photoPrice,
          'bio': bio,
          'tags': tags ?? ['Creator', 'Lifestyle'],
          'languages': languages ?? ['English', 'Tamil'],
          'tier': tier,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Register creator error: $e');
      return false;
    }
  }

  Future<bool> syncProfileOnboarding(String userId, Map<String, dynamic> profileData) async {
    try {
      final res = await http.put(
        Uri.parse('$baseUrl/profile/onboarding'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          ...profileData,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Sync profile error: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> applyForCreator({
    required String userId,
    required String legalName,
    required int age,
    required String profession,
    required int videoCallPrice,
    int voiceCallPrice = 300,
    String? bio,
    String? photoUrl,
    List<String>? galleryPhotos,
    String govtIdType = 'Aadhaar Card',
    String? socialHandle,
    String? payoutUpiId,
    List<String>? tags,
    List<String>? languages,
    String subscriptionPlan = 'MONTHLY_299',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/apply'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'legalName': legalName,
          'age': age,
          'profession': profession,
          'videoCallPrice': videoCallPrice,
          'voiceCallPrice': voiceCallPrice,
          'bio': bio,
          'photoUrl': photoUrl,
          'galleryPhotos': galleryPhotos ?? [],
          'govtIdType': govtIdType,
          'socialHandle': socialHandle,
          'payoutUpiId': payoutUpiId,
          'tags': tags ?? ['Lifestyle', 'Creator'],
          'languages': languages ?? ['English', 'Tamil'],
          'subscriptionPlan': subscriptionPlan,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] Apply creator error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getCreatorApplicationStatus(String userId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/application-status?userId=$userId'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        return _safeJsonMap(res);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      _log('[ApiService] Get application status error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> toggleCreatorOnlineStatus(String userId, bool isOnline) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/toggle-online'),
        headers: _headers,
        body: jsonEncode({
          'userId': userId,
          'isOnline': isOnline,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Toggle online error: $e');
      return false;
    }
  }

  Future<bool> updateCreatorRates({
    required String userId,
    int? videoCallPrice,
    int? voiceCallPrice,
    int? photoPrice,
  }) async {
    try {
      final Map<String, dynamic> body = {'userId': userId};
      if (videoCallPrice != null) body['videoCallPrice'] = videoCallPrice;
      if (voiceCallPrice != null) body['voiceCallPrice'] = voiceCallPrice;
      if (photoPrice != null) body['photoPrice'] = photoPrice;

      final res = await http.put(
        Uri.parse('$baseUrl/creators/rates'),
        headers: _headers,
        body: jsonEncode(body),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Update rates error: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> fetchCreatorStudioStats(String userId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/studio-stats?userId=$userId'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        return _safeJsonMap(res);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      _log('[ApiService] Fetch studio stats error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Permanently deletes user account and all associated data from PostgreSQL database
  Future<bool> deleteAccount(String userId) async {
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/profile/delete-account'),
        headers: _headers,
        body: jsonEncode({'userId': userId}),
      );
      return res.statusCode == 200;
    } catch (e) {
      _log('[ApiService] Delete account error: $e');
      return false;
    }
  }

  /// Uploads a local image file to backend server and returns the accessible URL
  Future<String?> uploadImage(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        _log('[ApiService] File does not exist at $filePath');
        return null;
      }
      final bytes = await file.readAsBytes();
      final base64Image = base64Encode(bytes);
      final filename = filePath.split(Platform.pathSeparator).last;

      final res = await http.post(
        Uri.parse('$baseUrl/upload/image'),
        headers: _headers,
        body: jsonEncode({
          'image': base64Image,
          'filename': filename,
        }),
      );

      if (res.statusCode == 200) {
        final data = _safeJsonMap(res);
        if (data['success'] == true) {
          final serverUrl = data['url'] as String?;
          final relativeUrl = data['relativeUrl'] as String?;
          if (serverUrl != null && serverUrl.startsWith('http')) {
            return serverUrl;
          }
          final rootBase = baseUrl.replaceAll('/api/v1', '');
          return '$rootBase$relativeUrl';
        }
      }
      _log('[ApiService] Upload failed with status: ${res.statusCode} ${res.body}');
      return null;
    } catch (e) {
      _log('[ApiService] Upload image error: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 6. Economy Config, Razorpay Payments, Withdrawals, Boost & Happy Hour
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> fetchAppConfig() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/config'),
        headers: _headers,
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        return _safeJsonMap(res);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      _log('[ApiService] fetchAppConfig error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> createPaymentOrder({
    String? packId,
    String? plan,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/payments/orders'),
        headers: _headers,
        body: jsonEncode({
          'packId': ?packId,
          'plan': ?plan,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] createPaymentOrder error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> verifyPayment({
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/payments/verify'),
        headers: _headers,
        body: jsonEncode({
          'razorpay_order_id': razorpayOrderId,
          'razorpay_payment_id': razorpayPaymentId,
          'razorpay_signature': razorpaySignature,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] verifyPayment error: $e');
      return {'success': false, 'error': e.toString(), 'networkError': true};
    }
  }

  Future<Map<String, dynamic>> getPaymentOrderStatus(String orderId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/payments/orders/${Uri.encodeComponent(orderId)}'),
        headers: _headers,
      ).timeout(const Duration(seconds: 10));
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] getPaymentOrderStatus error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required int coins,
    required String upiId,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/withdraw'),
        headers: _headers,
        body: jsonEncode({'coins': coins, 'upiId': upiId}),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] requestWithdrawal error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchWithdrawals() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/withdrawals'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] fetchWithdrawals error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> toggleCreatorBoost() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/boost'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] toggleCreatorBoost error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> toggleCreatorHappyHour() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/happy-hour'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] toggleCreatorHappyHour error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchCreatorMeStatus() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/me/status'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] fetchCreatorMeStatus error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 7. Profiles, Block/Report & Fan Behavior Rating
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> payload) async {
    try {
      final res = await http.put(
        Uri.parse('$baseUrl/profile'),
        headers: _headers,
        body: jsonEncode(payload),
      );
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } catch (e) {
      _log('[ApiService] updateProfile error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchUserProfile(String targetId, {bool preview = false}) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/users/$targetId/profile${preview ? '?preview=true' : ''}'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 8));
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } catch (e) {
      _log('[ApiService] fetchUserProfile error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> blockUser(String targetUserId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/users/$targetUserId/block'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] blockUser error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> unblockUser(String targetUserId) async {
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/users/$targetUserId/block'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] unblockUser error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchBlockedUsers() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/users/blocked'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] fetchBlockedUsers error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getBlockedUsers() => fetchBlockedUsers();

  Future<Map<String, dynamic>> reportUser({
    required String targetUserId,
    required String reason,
    String note = '',
    String context = 'PROFILE',
    String? callId,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/users/$targetUserId/report'),
        headers: _headers,
        body: jsonEncode({
          'reason': reason,
          'note': note,
          'context': context,
          'callId': ?callId,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] reportUser error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> rateUserInCall({
    required String callId,
    required int stars,
    List<String> tags = const [],
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/rate-user'),
        headers: _headers,
        body: jsonEncode({
          'stars': stars,
          'tags': tags,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] rateUserInCall error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> submitCreatorReview({
    required String callId,
    required int rating,
    String? comment,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/rate-creator'),
        headers: _headers,
        body: jsonEncode({
          'rating': rating,
          if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
        }),
      );
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } catch (e) {
      _log('[ApiService] submitCreatorReview error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 8. Notifications, Prefs, Device Tokens & Request-a-Call
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> fetchNotificationPrefs() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/notifications/prefs'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] fetchNotificationPrefs error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> updateNotificationPrefs(Map<String, dynamic> prefs) async {
    try {
      final res = await http.put(
        Uri.parse('$baseUrl/notifications/prefs'),
        headers: _headers,
        body: jsonEncode(prefs),
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] updateNotificationPrefs error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchNotifications({String? cursor, int limit = 20}) async {
    try {
      final q = cursor != null && cursor.isNotEmpty
          ? '?cursor=$cursor&limit=$limit'
          : '?limit=$limit';
      final res = await http.get(
        Uri.parse('$baseUrl/notifications$q'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] fetchNotifications error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<int> fetchUnreadNotificationCount() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/notifications/unread-count'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final data = _safeJsonMap(res);
        return (data['unreadCount'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
    return 0;
  }

  Future<Map<String, dynamic>> markNotificationsRead({List<String>? ids, bool all = false}) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/notifications/read'),
        headers: _headers,
        body: jsonEncode({
          'ids': ?ids,
          if (all) 'all': true,
        }),
      );
      return _safeJsonMap(res);
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> sendTestNotification() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/notifications/test'),
        headers: _headers,
      );
      return _safeJsonMap(res);
    } catch (e) {
      _log('[ApiService] sendTestNotification error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> registerDeviceToken({
    required String token,
    String platform = 'android',
    String appVersion = '1.0.0',
    required int tzOffsetMinutes,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/devices'),
        headers: _headers,
        body: jsonEncode({
          'token': token,
          'platform': platform,
          'appVersion': appVersion,
          'tzOffsetMinutes': tzOffsetMinutes,
        }),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteDeviceToken(String token) async {
    try {
      await http.delete(
        Uri.parse('$baseUrl/devices/${Uri.encodeComponent(token)}'),
        headers: _headers,
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> requestCreatorCall(String creatorId, {int durationMinutes = 3}) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/creators/$creatorId/request-call'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'durationMinutes': durationMinutes}),
          )
          .timeout(const Duration(seconds: 10));
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } on TimeoutException {
      return {
        'success': false,
        'timedOut': true,
        'error': 'Request timed out. Please try again.',
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> cancelCreatorCallRequest(String requestId) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/creators/call-requests/$requestId/cancel'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 10));
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } on TimeoutException {
      return {'success': false, 'error': 'Cancel timed out. Please try again.'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<List<Map<String, dynamic>>> fetchCreatorCallRequests() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/call-requests'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final decoded = _safeJsonMap(res);
        if (decoded['requests'] is List) {
          return (decoded['requests'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>> acceptCreatorCallRequest(String requestId, {int? durationMinutes}) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/creators/call-requests/$requestId/accept'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: durationMinutes != null ? jsonEncode({'durationMinutes': durationMinutes}) : null,
          )
          .timeout(const Duration(seconds: 10));
      final decoded = _safeJsonMap(res);
      decoded['statusCode'] = res.statusCode;
      if (!decoded.containsKey('success')) {
        decoded['success'] = res.statusCode >= 200 && res.statusCode < 300;
      }
      return decoded;
    } on TimeoutException {
      return {'success': false, 'error': 'Accept timed out. Please try again.'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> declineCreatorCallRequest(String requestId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/call-requests/$requestId/decline'),
        headers: _headers,
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
