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

  String? get authToken => _authToken;

  void setAuthToken(String token) {
    _authToken = token;
    debugPrint('[ApiService] Auth token updated: ${_authToken != null && _authToken!.length > 10 ? _authToken!.substring(0, 10) : ''}...');
  }

  void clearAuthToken() {
    _authToken = null;
    debugPrint('[ApiService] Auth token cleared.');
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_authToken != null && _authToken!.isNotEmpty) 'Authorization': 'Bearer $_authToken',
  };

  static const String productionUrl = 'https://linkup-jwzs.onrender.com/api/v1';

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
        final data = jsonDecode(res.body);
        if (data['success'] == true && data['data'] != null) {
          lastCreatorsFetchFailed = false;
          final list = data['data'] as List;
          return list.map((c) => CreatorModel.fromJson(c)).toList();
        }
      }
      lastCreatorsFetchFailed = true;
    } catch (e) {
      lastCreatorsFetchFailed = true;
      debugPrint('[ApiService] Failed to fetch creators from backend: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Send OTP error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> verifyPhoneOtp(String phone, String otp) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/phone/verify-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'phone': phone, 'otp': otp}),
      );
      final data = jsonDecode(res.body);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      debugPrint('[ApiService] Verify OTP error: $e');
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
      final data = jsonDecode(res.body);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      debugPrint('[ApiService] MSG91 login error: $e');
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
      final data = jsonDecode(res.body);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      debugPrint('[ApiService] Register error: $e');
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
      final data = jsonDecode(res.body);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      debugPrint('[ApiService] Login error: $e');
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
      final data = jsonDecode(res.body);
      if (data['success'] == true && data['token'] != null) {
        setAuthToken(data['token'].toString());
      }
      return data;
    } catch (e) {
      debugPrint('[ApiService] Firebase sync error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getMe({String? userId}) async {
    try {
      final uri = Uri.parse('$baseUrl/auth/me${userId != null ? '?userId=$userId' : ''}');
      final res = await http.get(uri, headers: _headers);
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      debugPrint('[ApiService] getMe error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Wallet & Recharge API (Simulated Instant Top-up)
  // ---------------------------------------------------------------------------
  Future<int?> fetchWalletBalance(String userId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/wallet/balance?userId=$userId'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return data['balance'] as int?;
      }
    } catch (e) {
      debugPrint('[ApiService] Fetch balance error: $e');
    }
    return null;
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Recharge error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Initiate call error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Check incoming call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getCallStatus(String callId) async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/calls/$callId/status'),
        headers: _headers,
      );
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Get call status error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Invite user to call error: $e');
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
      debugPrint('[ApiService] Update FCM token error: $e');
      return false;
    }
  }

  Future<Map<String, List<String>>> fetchMyInteractions() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/my-interactions'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['success'] == true) {
          final liked = (data['likedCreatorIds'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
          final followed = (data['followedCreatorIds'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
          return {
            'likedCreatorIds': liked,
            'followedCreatorIds': followed,
          };
        }
      }
    } catch (e) {
      debugPrint('[ApiService] Fetch my interactions error: $e');
    }
    return {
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Creator interact error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> acceptCall(String callId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/calls/$callId/accept'),
        headers: _headers,
      );
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        decoded['statusCode'] = res.statusCode;
        return decoded;
      }
      return {'success': false, 'statusCode': res.statusCode};
    } catch (e) {
      debugPrint('[ApiService] Accept call error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Reject call error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] End call error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> getAgoraCallCredentials(String callId) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/calls/$callId/agora-credentials'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] getAgoraCallCredentials error: $e');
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
      debugPrint('[ApiService] Register creator error: $e');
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
      debugPrint('[ApiService] Sync profile error: $e');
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
      return jsonDecode(res.body);
    } catch (e) {
      debugPrint('[ApiService] Apply creator error: $e');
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
        return jsonDecode(res.body);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      debugPrint('[ApiService] Get application status error: $e');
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
      debugPrint('[ApiService] Toggle online error: $e');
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
      debugPrint('[ApiService] Update rates error: $e');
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
        return jsonDecode(res.body);
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      debugPrint('[ApiService] Fetch studio stats error: $e');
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
      debugPrint('[ApiService] Delete account error: $e');
      return false;
    }
  }

  /// Uploads a local image file to backend server and returns the accessible URL
  Future<String?> uploadImage(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        debugPrint('[ApiService] File does not exist at $filePath');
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
        final data = jsonDecode(res.body);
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
      debugPrint('[ApiService] Upload failed with status: ${res.statusCode} ${res.body}');
      return null;
    } catch (e) {
      debugPrint('[ApiService] Upload image error: $e');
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
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
      return {'success': false, 'error': 'Status ${res.statusCode}'};
    } catch (e) {
      debugPrint('[ApiService] fetchAppConfig error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] createPaymentOrder error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] verifyPayment error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] requestWithdrawal error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchWithdrawals() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/withdrawals'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchWithdrawals error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> toggleCreatorBoost() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/boost'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] toggleCreatorBoost error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> toggleCreatorHappyHour() async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/creators/happy-hour'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] toggleCreatorHappyHour error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchCreatorMeStatus() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/creators/me/status'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchCreatorMeStatus error: $e');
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
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        decoded['statusCode'] = res.statusCode;
        return decoded;
      }
      return {'success': res.statusCode == 200, 'statusCode': res.statusCode};
    } catch (e) {
      debugPrint('[ApiService] updateProfile error: $e');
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
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        decoded['statusCode'] = res.statusCode;
        return decoded;
      }
      return {'success': false, 'statusCode': res.statusCode};
    } catch (e) {
      debugPrint('[ApiService] fetchUserProfile error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> blockUser(String targetUserId) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/users/$targetUserId/block'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] blockUser error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> unblockUser(String targetUserId) async {
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/users/$targetUserId/block'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] unblockUser error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> fetchBlockedUsers() async {
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/users/blocked'),
        headers: _headers,
      );
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchBlockedUsers error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] reportUser error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] rateUserInCall error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchNotificationPrefs error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] updateNotificationPrefs error: $e');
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchNotifications error: $e');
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
        final data = jsonDecode(res.body);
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
      return jsonDecode(res.body) as Map<String, dynamic>;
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
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[ApiService] sendTestNotification error: $e');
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
      final res = await http.post(
        Uri.parse('$baseUrl/creators/$creatorId/request-call'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'durationMinutes': durationMinutes}),
      );
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        decoded['statusCode'] = res.statusCode;
        return decoded;
      }
      return {'success': false, 'statusCode': res.statusCode};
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
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['requests'] is List) {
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
      final res = await http.post(
        Uri.parse('$baseUrl/creators/call-requests/$requestId/accept'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: durationMinutes != null ? jsonEncode({'durationMinutes': durationMinutes}) : null,
      );
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        decoded['statusCode'] = res.statusCode;
        return decoded;
      }
      return {'success': false, 'statusCode': res.statusCode};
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
