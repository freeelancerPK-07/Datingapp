import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:version1/models/admin_settings_model.dart';
import 'package:version1/models/call_record_model.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/models/notification_models.dart';
import 'package:version1/models/user_profile_model.dart';
import 'package:version1/models/wallet_model.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/call_notification_service.dart';

class CallCheckResult {
  final bool isAllowed;
  final String? errorMessage;
  final bool isInsufficientBalance;

  const CallCheckResult({
    required this.isAllowed,
    this.errorMessage,
    this.isInsufficientBalance = false,
  });
}

class AppState extends ChangeNotifier {
  static final AppState instance = AppState._internal();
  factory AppState() => instance;
  AppState._internal() {
    loadAppConfig();
    _loadCachedCreators();
    syncCreatorsFromBackend();
    startIncomingCallListener();
  }

  Future<void> _loadCachedCreators() async {
    try {
      final raw = await _storage.read(key: 'creators_cache_v1');
      if (raw != null && raw.isNotEmpty && _allCreators.isEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final cached = decoded
              .whereType<Map>()
              .map((e) => CreatorModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (cached.isNotEmpty && _allCreators.isEmpty) {
            _allCreators.addAll(cached);
            notifyListeners();
          }
        }
      }
    } catch (_) {}
  }

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: true,
    ),
  );

  String? _backendUserId;
  String? get backendUserId => _backendUserId;

  // Socket.IO & Call Event Streams
  io.Socket? _socket;
  final StreamController<Map<String, dynamic>> _callEndedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callAcceptedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callLowBalanceController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _callRequestController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onCallEnded => _callEndedController.stream;
  Stream<Map<String, dynamic>> get onCallAccepted => _callAcceptedController.stream;
  Stream<Map<String, dynamic>> get onCallLowBalance => _callLowBalanceController.stream;
  Stream<Map<String, dynamic>> get onCallRequest => _callRequestController.stream;

  void _connectSocket(String userId) {
    if (userId.isEmpty) return;
    if (_socket != null && _socket!.connected) {
      _socket!.emit('user:join', userId);
      return;
    }
    _socket?.dispose();
    final baseOrigin = ApiService.instance.baseUrl.replaceAll('/api/v1', '');
    _socket = io.io(
      baseOrigin,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .build(),
    );
    _socket!.onConnect((_) {
      _socket!.emit('user:join', userId);
    });
    _socket!.on('call:incoming', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final callId = map['callId']?.toString() ?? '';
        if (callId.isNotEmpty) {
          setIncomingCall({
            'callId': callId,
            'callType': map['callType']?.toString() ?? 'VIDEO',
            'ratePerMin': int.tryParse('${map['ratePerMin'] ?? 50}') ?? 50,
            'rateLabel': '${map['ratePerMin'] ?? 50} Coins/min',
            'readyToCall': true,
            'vibrate': true,
            'agoraChannel': map['agoraChannel']?.toString() ?? '',
            'isCreatorInvite': map['isCreatorInvite'] == true,
            'caller': {
              'id': map['callerId']?.toString() ?? 'caller',
              'name': map['callerName']?.toString() ?? 'LinkUp Member',
              'age': int.tryParse('${map['callerAge'] ?? 22}') ?? 22,
              'photoUrl': CreatorModel.sanitizeImageUrl(
                map['callerAvatar']?.toString() ?? map['callerPhoto']?.toString() ?? '',
              ),
            },
          });
        }
      }
    });
    _socket!.on('call:request', (data) {
      refreshUnreadNotifications();
      if (data is Map) {
        _callRequestController.add(Map<String, dynamic>.from(data));
      } else {
        _callRequestController.add({});
      }
    });
    _socket!.on('config:updated', (data) {
      if (data is Map && data['settings'] is Map) {
        _appConfig = {
          ..._appConfig,
          ...Map<String, dynamic>.from(data['settings'] as Map),
        };
        notifyListeners();
      }
      syncCreatorsFromBackend();
    });
    _socket!.on('wallet:update', (data) {
      if (data is Map && data['balance'] != null) {
        final bal = (data['balance'] as num?)?.toInt();
        if (bal != null) {
          _availableCoins = bal;
          notifyListeners();
        }
      }
    });
    _socket!.on('call:ended', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final callId = map['callId']?.toString();
        if (callId != null && callId.isNotEmpty) {
          dismissIncomingCall(callId: callId);
        }
        _callEndedController.add(map);
      }
    });
    _socket!.on('call:accepted', (data) {
      if (data is Map) {
        _callAcceptedController.add(Map<String, dynamic>.from(data));
      }
    });
    _socket!.on('call:low_balance', (data) {
      if (data is Map) {
        _callLowBalanceController.add(Map<String, dynamic>.from(data));
      }
    });
    _socket!.connect();
  }

  void joinCallRoom(String callId) {
    if (callId.isEmpty) return;
    _socket?.emit('call:join', callId);
  }

  // Server Economy Config & Coin Packs (cached locally)
  List<Map<String, dynamic>> _coinPacks = [];
  Map<String, dynamic> _appConfig = {
    'creatorSharePercent': 70,
    'commissionPercent': 30,
    'withdrawRateInrPerCoin': 1.0,
    'minWithdrawInr': 500,
    'minCallRate': 10,
    'maxCallRate': 100,
    'minBalanceMinutes': 2,
    'maxCallDurationMinutes': 60,
    'inviteExpirySeconds': 120,
    'creatorFeeMonthlyInr': 299,
    'creatorFeeYearlyInr': 2499,
    'boostDurationMinutes': 30,
    'boostCooldownHours': 6,
    'boostMaxPerDay': 3,
    'boostCostCoins': 0,
    'happyHourDiscountPercent': 20,
    'happyHourDurationMinutes': 60,
    'happyHourMaxPerDay': 2,
  };

  List<Map<String, dynamic>> get coinPacks => List.unmodifiable(_coinPacks);
  Map<String, dynamic> get appConfig => Map.unmodifiable(_appConfig);
  double get withdrawRateInrPerCoin => (_appConfig['withdrawRateInrPerCoin'] as num?)?.toDouble() ?? 1.0;
  int get minWithdrawInr => (_appConfig['minWithdrawInr'] as num?)?.toInt() ?? 500;
  int get minCallRate => (_appConfig['minCallRate'] as num?)?.toInt() ?? 10;
  int get maxCallRate => (_appConfig['maxCallRate'] as num?)?.toInt() ?? 100;
  int get minBalanceMinutes => (_appConfig['minBalanceMinutes'] as num?)?.toInt() ?? 2;
  int get maxCallDurationMinutes => (_appConfig['maxCallDurationMinutes'] as num?)?.toInt() ?? 60;
  int get inviteExpirySeconds => (_appConfig['inviteExpirySeconds'] as num?)?.toInt() ?? 120;
  int get creatorFeeMonthlyInr => (_appConfig['creatorFeeMonthlyInr'] as num?)?.toInt() ?? 299;
  int get creatorFeeYearlyInr => (_appConfig['creatorFeeYearlyInr'] as num?)?.toInt() ?? 2499;
  int get boostDurationMinutes => (_appConfig['boostDurationMinutes'] as num?)?.toInt() ?? 30;
  int get boostCostCoins => (_appConfig['boostCostCoins'] as num?)?.toInt() ?? 0;
  int get happyHourDiscountPercent => (_appConfig['happyHourDiscountPercent'] as num?)?.toInt() ?? 20;
  int get happyHourDurationMinutes => (_appConfig['happyHourDurationMinutes'] as num?)?.toInt() ?? 60;

  Future<void> loadAppConfig() async {
    try {
      final cached = await _storage.read(key: 'app_config_cache');
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is Map) {
          if (decoded['packs'] is List) {
            _coinPacks = (decoded['packs'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (decoded['settings'] is Map) {
            _appConfig = {
              ..._appConfig,
              ...Map<String, dynamic>.from(decoded['settings'] as Map),
            };
          }
          notifyListeners();
        }
      }
    } catch (_) {}

    try {
      final res = await ApiService.instance.fetchAppConfig();
      if (res['success'] == true) {
        if (res['packs'] is List) {
          _coinPacks = (res['packs'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (res['settings'] is Map) {
          _appConfig = {
            ..._appConfig,
            ...Map<String, dynamic>.from(res['settings'] as Map),
          };
        }
        await _storage.write(
          key: 'app_config_cache',
          value: jsonEncode({'packs': _coinPacks, 'settings': _appConfig}),
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  // Real-time Incoming Call State
  Map<String, dynamic>? _incomingCall;
  Map<String, dynamic>? get incomingCall => _incomingCall;
  final Set<String> _handledCallIds = {};
  Timer? _incomingCallPollTimer;

  void startIncomingCallListener() {
    _incomingCallPollTimer?.cancel();
    _incomingCallPollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
      final uid = _backendUserId;
      if (uid == null) return;
      try {
        final res = await ApiService.instance.checkIncomingCall(userId: uid);
        if (res['success'] == true) {
          final inc = res['incomingCall'];
          if (inc != null) {
            final incId = inc['callId']?.toString() ?? '';
            if (incId.isNotEmpty && _handledCallIds.contains(incId)) {
              return;
            }
            if (_incomingCall == null || _incomingCall!['callId'] != incId) {
              _incomingCall = Map<String, dynamic>.from(inc);
              notifyListeners();
            }
          } else if (_incomingCall != null) {
            _incomingCall = null;
            notifyListeners();
          }
        }
      } catch (_) {}
    });
  }

  void setIncomingCall(Map<String, dynamic> call) {
    final callId = call['callId']?.toString() ?? '';
    if (callId.isNotEmpty && _handledCallIds.contains(callId)) return;
    _incomingCall = Map<String, dynamic>.from(call);
    notifyListeners();
  }

  void dismissIncomingCall({String? callId}) {
    final id = callId ?? _incomingCall?['callId']?.toString();
    if (id != null && id.isNotEmpty) {
      _handledCallIds.add(id);
    }
    _incomingCall = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> initiateCallToCreator({
    required String creatorId,
    String callType = 'VIDEO',
  }) async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) {
      return {'success': false, 'error': 'Please login first'};
    }
    return await ApiService.instance.initiateCall(
      callerId: uid,
      creatorId: creatorId,
      callType: callType,
    );
  }

  void setBackendUserId(String id) {
    _backendUserId = id;
    _connectSocket(id);
    syncWalletFromBackend();
    startIncomingCallListener();
    CallNotificationService.instance.registerTokenForUser(id);
    loadNotificationPrefs();
    refreshUnreadNotifications();
  }

  // Notification Prefs & Unread Count
  NotificationPrefs _notificationPrefs = const NotificationPrefs();
  NotificationPrefs get notificationPrefs => _notificationPrefs;

  int _unreadNotificationCount = 0;
  int get unreadNotificationCount => _unreadNotificationCount;

  bool _batteryCardDismissed = false;
  bool get batteryCardDismissed => _batteryCardDismissed;

  Future<void> loadNotificationPrefs() async {
    if (_backendUserId == null) return;
    try {
      final dismissed = await _storage.read(key: 'battery_card_dismissed');
      _batteryCardDismissed = dismissed == 'true';
    } catch (_) {}
    final res = await ApiService.instance.fetchNotificationPrefs();
    if (res['success'] == true && res['prefs'] is Map) {
      _notificationPrefs = NotificationPrefs.fromJson(
        Map<String, dynamic>.from(res['prefs'] as Map),
      );
      notifyListeners();
    }
  }

  Future<bool> updateNotificationPrefs(NotificationPrefs next) async {
    final prev = _notificationPrefs;
    _notificationPrefs = next;
    notifyListeners();
    final res = await ApiService.instance.updateNotificationPrefs(next.toJson());
    if (res['success'] == true && res['prefs'] is Map) {
      _notificationPrefs = NotificationPrefs.fromJson(
        Map<String, dynamic>.from(res['prefs'] as Map),
      );
      notifyListeners();
      return true;
    }
    _notificationPrefs = prev;
    notifyListeners();
    return false;
  }

  Future<void> refreshUnreadNotifications() async {
    if (_backendUserId == null) return;
    final count = await ApiService.instance.fetchUnreadNotificationCount();
    if (count != _unreadNotificationCount) {
      _unreadNotificationCount = count;
      notifyListeners();
    }
  }

  void setUnreadNotificationCount(int count) {
    _unreadNotificationCount = count;
    notifyListeners();
  }

  Future<void> dismissBatteryCard() async {
    _batteryCardDismissed = true;
    notifyListeners();
    try {
      await _storage.write(key: 'battery_card_dismissed', value: 'true');
    } catch (_) {}
  }

  Future<void> saveUserSession({
    required String token,
    required String userId,
    required bool isProfileCompleted,
    String? email,
    String? name,
    String? phone,
    Map<String, dynamic>? profile,
  }) async {
    _backendUserId = userId;
    setProfileCompleted(isProfileCompleted); 
    ApiService.instance.setAuthToken(token);
    _connectSocket(userId);
    startIncomingCallListener();
    CallNotificationService.instance.registerTokenForUser(userId);
    loadNotificationPrefs();
    refreshUnreadNotifications();
    if (name != null && name.isNotEmpty) _userName = name;
    if (phone != null && phone.isNotEmpty) _userPhone = phone;
    if (profile != null) restoreUserProfileFromDb(profile);

    try {
      await _storage.write(key: 'user_token', value: token);
      await _storage.write(key: 'user_id', value: userId);
      await _storage.write(key: 'is_profile_completed', value: isProfileCompleted ? 'true' : 'false');
      if (email != null) await _storage.write(key: 'user_email', value: email);
      if (name != null) await _storage.write(key: 'user_name', value: name);
      if (phone != null) await _storage.write(key: 'user_phone', value: phone);
    } catch (e) {
      debugPrint('[AppState] Secure storage write error: $e');
    }

    syncWalletFromBackend();
    syncCreatorsFromBackend();
    notifyListeners();
  }

  void restoreUserProfileFromDb(Map<String, dynamic> profileMap) {
    final name = profileMap['name'] as String?;
    final avatar = profileMap['avatarUrl'] as String?;
    final bio = profileMap['bio'] as String?;
    final city = profileMap['city'] as String?;
    final state = profileMap['state'] as String?;
    final country = profileMap['country'] as String?;
    final work = profileMap['work'] as String?;
    final lookingFor = profileMap['lookingFor'] as String?;
    final parsedAge = profileMap['age'] is int
        ? profileMap['age'] as int
        : int.tryParse(profileMap['age']?.toString() ?? '');
    final isCompleted = profileMap['isCompleted'] == true;

    final gallery = profileMap['galleryPhotos'] != null
        ? List<String>.from(profileMap['galleryPhotos'])
        : <String>[];
    final interests = profileMap['interests'] != null
        ? List<String>.from(profileMap['interests'])
        : <String>[];
    final languages = profileMap['languages'] != null
        ? List<String>.from(profileMap['languages'])
        : <String>[];

    final List<Map<String, String>> parsedPrompts = [];
    if (profileMap['prompts'] is List) {
      for (final item in (profileMap['prompts'] as List)) {
        if (item is Map) {
          final q = item['question']?.toString().trim() ?? '';
          final a = item['answer']?.toString().trim() ?? '';
          if (q.isNotEmpty && a.isNotEmpty) {
            parsedPrompts.add({'question': q, 'answer': a});
          }
        }
      }
    }

    final education = profileMap['education'] as String?;
    final heightCm = (profileMap['heightCm'] as num?)?.toInt();
    final hideCity = profileMap['hideCity'] as bool?;
    final hideOnlineStatus = profileMap['hideOnlineStatus'] as bool?;
    final completeness = (profileMap['profileCompleteness'] as num?)?.toInt();
    final completenessHint = profileMap['completenessHint'] as String?;
    final phoneVerified = profileMap['phoneVerified'] as bool?;
    final photoVerified = profileMap['photoVerified'] as bool?;
    final photoCount = (profileMap['photoCount'] as num?)?.toInt();
    final isPublished = profileMap['isPublished'] as bool?;
    final lastActiveAt = profileMap['lastActiveAt'] != null
        ? DateTime.tryParse(profileMap['lastActiveAt'].toString())
        : null;

    _userProfile = _userProfile.copyWith(
      name: (name != null && name.isNotEmpty) ? name : _userProfile.name,
      explicitAge: (parsedAge != null && parsedAge >= 18) ? parsedAge : _userProfile.explicitAge,
      photoUrl: (avatar != null && avatar.isNotEmpty) ? avatar : _userProfile.photoUrl,
      bio: (bio != null && bio.isNotEmpty) ? bio : _userProfile.bio,
      work: (work != null && work.isNotEmpty) ? work : _userProfile.work,
      job: (work != null && work.isNotEmpty) ? work : _userProfile.job,
      education: (education != null && education.isNotEmpty) ? education : _userProfile.education,
      heightCm: heightCm ?? _userProfile.heightCm,
      lookingFor: (lookingFor != null && lookingFor.isNotEmpty) ? lookingFor : _userProfile.lookingFor,
      prompts: parsedPrompts.isNotEmpty ? parsedPrompts : _userProfile.prompts,
      city: (city != null && city.isNotEmpty) ? city : _userProfile.city,
      state: (state != null && state.isNotEmpty) ? state : _userProfile.state,
      country: (country != null && country.isNotEmpty) ? country : _userProfile.country,
      galleryPhotos: gallery.isNotEmpty ? gallery : _userProfile.galleryPhotos,
      interests: interests.isNotEmpty ? interests : _userProfile.interests,
      languages: languages.isNotEmpty ? languages : _userProfile.languages,
      hideCity: hideCity ?? _userProfile.hideCity,
      hideOnlineStatus: hideOnlineStatus ?? _userProfile.hideOnlineStatus,
      profileCompleteness: completeness ?? _userProfile.profileCompleteness,
      completenessHint: completenessHint ?? _userProfile.completenessHint,
      phoneVerified: phoneVerified ?? _userProfile.phoneVerified,
      photoVerified: photoVerified ?? _userProfile.photoVerified,
      photoCount: photoCount ?? (gallery.isNotEmpty ? gallery.length : _userProfile.photoCount),
      isPublished: isPublished ?? _userProfile.isPublished,
      lastActiveAt: lastActiveAt ?? _userProfile.lastActiveAt,
      profileCompleted: isCompleted,
    );

    if (name != null && name.isNotEmpty) _userName = name;
    if (bio != null && bio.isNotEmpty) _userBio = bio;
    if (city != null && city.isNotEmpty) _userCity = city;
    notifyListeners();
  }

  Future<void> logout() async {
    await CallNotificationService.instance.unregisterCurrentToken();
    _incomingCallPollTimer?.cancel();
    _unreadNotificationCount = 0;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _incomingCall = null;
    _handledCallIds.clear();
    _backendUserId = null;
    _isCreator = false;
    _userName = '';
    _userPhone = '';
    _userCity = '';
    _userBio = '';
    _availableCoins = 0;
    _lockedCoins = 0;
    _likedCreatorIds.clear();
    _followedCreatorIds.clear();
    _savedCreatorIds.clear();
    _creatorFansActivity.clear();
    _creatorLikeCounts.clear();
    _creatorFollowerCounts.clear();
    _userProfile = const UserProfile(
      name: '',
      photoUrl: '',
      galleryPhotos: [],
      bio: '',
      city: '',
      state: '',
      country: 'India',
      interests: [],
      languages: [],
      profileCompleted: false,
      currentStep: 1,
    );
    ApiService.instance.clearAuthToken();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    try {
      await _storage.deleteAll();
    } catch (_) {}
    notifyListeners();
  }

  bool _isSyncingCreators = false;
  bool get isSyncingCreators => _isSyncingCreators;

  bool _creatorsSyncFailed = false;
  bool get creatorsSyncFailed => _creatorsSyncFailed;

  bool _isSyncingProfile = false;
  bool get isSyncingProfile => _isSyncingProfile;

  Future<void> syncUserProfileFromBackend() async {
    if (_backendUserId == null || _isSyncingProfile) return;
    _isSyncingProfile = true;
    notifyListeners();
    try {
      final meRes = await ApiService.instance
          .getMe(userId: _backendUserId!)
          .timeout(const Duration(seconds: 8));
      if (meRes['success'] == true && meRes['user'] != null) {
        final userMap = meRes['user'] as Map<String, dynamic>;
        final profile = userMap['profile'] as Map<String, dynamic>?;
        if (profile != null) {
          restoreUserProfileFromDb(profile);
        }
        if (userMap['isCreator'] == true) {
          _isCreator = true;
        }
      }
    } catch (_) {}
    _isSyncingProfile = false;
    notifyListeners();
  }

  Future<void> syncCreatorsFromBackend() async {
    _isSyncingCreators = true;
    _creatorsSyncFailed = false;
    notifyListeners();
    try {
      final live = await ApiService.instance.fetchCreators();
      _creatorsSyncFailed = ApiService.instance.lastCreatorsFetchFailed;
      if (!_creatorsSyncFailed) {
        _allCreators.clear();
        _allCreators.addAll(live);
        _storage
            .write(
              key: 'creators_cache_v1',
              value: jsonEncode(live.map((c) => c.toJson()).toList()),
            )
            .catchError((_) {});
      }

      if (_backendUserId != null) {
        final appStatus = await ApiService.instance.getCreatorApplicationStatus(_backendUserId!);
        if (appStatus['status'] == 'APPROVED') {
          _isCreator = true;
        }
        final interactions = await ApiService.instance.fetchMyInteractions();
        _likedCreatorIds
          ..clear()
          ..addAll(interactions['likedCreatorIds'] ?? const []);
        _followedCreatorIds
          ..clear()
          ..addAll(interactions['followedCreatorIds'] ?? const []);
      }
    } catch (_) {
      _creatorsSyncFailed = true;
    } finally {
      _isSyncingCreators = false;
      notifyListeners();
    }
  }

  void setCreatorStatus(bool val) {
    _isCreator = val;
    notifyListeners();
  }

  String get userPhoto => _userProfile.photoUrl;

  Future<void> syncWalletFromBackend() async {
    if (_backendUserId == null) return;
    try {
      final bal = await ApiService.instance.fetchWalletBalance(_backendUserId!);
      if (bal != null) {
        _availableCoins = bal;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool _isCreator = false;
  bool get isCreator => _isCreator || _allCreators.any((c) => _backendUserId != null && c.userId == _backendUserId);

  // User Profile & Onboarding State
  UserProfile _userProfile = const UserProfile(
    name: '',
    photoUrl: '',
    galleryPhotos: [],
    bio: '',
    city: '',
    state: '',
    country: 'India',
    interests: [],
    languages: [],
    profileCompleted: false,
    currentStep: 1,
  );
  UserProfile get userProfile => _userProfile;
  bool get isProfileCompleted => _userProfile.profileCompleted;

  String _userName = '';
  String get userName => _userProfile.name.isNotEmpty ? _userProfile.name : (_userName.isNotEmpty ? _userName : 'User');
  String _userPhone = '';
  String get userPhone => _userPhone;
  String _userCity = '';
  String get userCity => _userProfile.city.isNotEmpty
      ? '${_userProfile.city}${_userProfile.state.isNotEmpty ? ', ${_userProfile.state}' : ''}'
      : _userCity;
  String _userBio = '';
  String get userBio => _userProfile.bio.isNotEmpty ? _userProfile.bio : _userBio;

  void saveOnboardingDraft(UserProfile draft) {
    _userProfile = draft;
    notifyListeners();
  }

  Future<bool> completeProfileSetup(UserProfile finalProfile) async {
    _userProfile = finalProfile.copyWith(
      profileCompleted: true,
      currentStep: 10,
    );
    _userName = _userProfile.name;
    _userCity = '${_userProfile.city}, ${_userProfile.state}';
    _userBio = _userProfile.bio;
    notifyListeners();

    bool syncSuccess = true;
    if (_backendUserId != null) {
      final res = await syncProfileWithResult(publish: _userProfile.galleryPhotos.length == 6);
      syncSuccess = res['success'] == true;
    }

    try {
      await _storage.write(key: 'is_profile_completed', value: 'true');
    } catch (e) {
      debugPrint('[AppState] Error saving profile completion flag: $e');
    }

    return syncSuccess;
  }

  Future<bool> becomeCreator({
    required String profession,
    required int videoCallPrice,
    int voiceCallPrice = 300,
    int photoPrice = 200,
    String? bio,
    List<String>? tags,
    List<String>? languages,
    String tier = 'VIP',
  }) async {
    if (_backendUserId == null) return false;
    final success = await ApiService.instance.registerAsCreator(
      userId: _backendUserId!,
      profession: profession,
      videoCallPrice: videoCallPrice,
      voiceCallPrice: voiceCallPrice,
      photoPrice: photoPrice,
      bio: bio ?? _userProfile.bio,
      tags: tags,
      languages: languages,
      tier: tier,
    );
    if (success) {
      _isCreator = true;
      await syncCreatorsFromBackend();
      notifyListeners();
    }
    return success;
  }

  void setProfileCompleted(bool completed) {
    _userProfile = _userProfile.copyWith(profileCompleted: completed);
    notifyListeners();
  }

  void addGalleryPhoto(String url) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (list.length < 6) {
      list.add(url);
      _userProfile = _userProfile.copyWith(galleryPhotos: list);
      notifyListeners();
    }
  }

  void removeGalleryPhoto(int index) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (index >= 0 && index < list.length && list.length > 1) {
      list.removeAt(index);
      _userProfile = _userProfile.copyWith(
        galleryPhotos: list,
        photoUrl: index == 0 && list.isNotEmpty ? list.first : _userProfile.photoUrl,
      );
      notifyListeners();
    }
  }

  void setMainGalleryPhoto(int index) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (index > 0 && index < list.length) {
      final selected = list.removeAt(index);
      list.insert(0, selected);
      _userProfile = _userProfile.copyWith(
        galleryPhotos: list,
        photoUrl: selected,
      );
      notifyListeners();
    }
  }

  void reorderGalleryPhotos(int oldIndex, int newIndex) {
    final list = List<String>.from(_userProfile.galleryPhotos);
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    _userProfile = _userProfile.copyWith(
      galleryPhotos: list,
      photoUrl: list.isNotEmpty ? list.first : _userProfile.photoUrl,
    );
    notifyListeners();
  }

  void updatePrivacySettings({
    bool? hideOnlineStatus,
    bool? hideDistance,
    String? appLanguage,
  }) {
    _userProfile = _userProfile.copyWith(
      hideOnlineStatus: hideOnlineStatus,
      hideDistance: hideDistance,
      appLanguage: appLanguage,
    );
    notifyListeners();
  }

  void blockUser(String name) {
    final list = List<String>.from(_userProfile.blockedUsers);
    if (!list.contains(name)) {
      list.add(name);
      _userProfile = _userProfile.copyWith(blockedUsers: list);
      notifyListeners();
    }
  }

  void unblockUser(String name) {
    final list = List<String>.from(_userProfile.blockedUsers);
    list.remove(name);
    _userProfile = _userProfile.copyWith(blockedUsers: list);
    notifyListeners();
  }

  Future<bool> deleteUserAccount() async {
    final userId = _backendUserId;
    if (userId != null && userId.isNotEmpty) {
      try {
        await ApiService.instance.deleteAccount(userId);
      } catch (e) {
        debugPrint('[AppState] Error during remote deleteAccount: $e');
      }
    }
    await logout();
    return true;
  }

  void updateUserProfile({
    String? name,
    String? phone,
    String? city,
    String? state,
    String? bio,
    DateTime? dob,
    String? gender,
    String? photoUrl,
    List<String>? interests,
    List<String>? languages,
  }) {
    if (name != null) _userName = name;
    if (phone != null) _userPhone = phone;
    if (city != null) _userCity = city;
    if (bio != null) _userBio = bio;
    _userProfile = _userProfile.copyWith(
      name: name,
      city: city,
      state: state,
      bio: bio,
      dob: dob,
      gender: gender,
      photoUrl: photoUrl,
      interests: interests,
      languages: languages,
    );
    notifyListeners();
  }

  void updateFullProfile({
    String? name,
    DateTime? dob,
    int? explicitAge,
    String? gender,
    String? bio,
    String? city,
    String? state,
    String? height,
    int? heightCm,
    String? job,
    String? work,
    String? education,
    String? instagram,
    String? lookingFor,
    List<String>? galleryPhotos,
    List<String>? interests,
    List<String>? languages,
    List<Map<String, String>>? prompts,
    bool? hideCity,
    bool? hideOnlineStatus,
  }) {
    if (name != null && name.isNotEmpty) _userName = name;
    if (city != null && city.isNotEmpty) _userCity = city;
    if (bio != null) _userBio = bio;
    _userProfile = _userProfile.copyWith(
      name: name,
      dob: dob,
      explicitAge: explicitAge,
      gender: gender,
      bio: bio,
      city: city,
      state: state,
      height: height,
      heightCm: heightCm,
      job: work ?? job,
      work: work ?? job,
      education: education,
      instagram: instagram,
      lookingFor: lookingFor,
      galleryPhotos: galleryPhotos,
      photoUrl: (galleryPhotos != null && galleryPhotos.isNotEmpty) ? galleryPhotos.first : _userProfile.photoUrl,
      interests: interests,
      languages: languages,
      prompts: prompts,
      hideCity: hideCity,
      hideOnlineStatus: hideOnlineStatus,
    );
    notifyListeners();
  }

  Future<Map<String, dynamic>> syncProfileWithResult({bool publish = false}) async {
    final uid = _backendUserId;
    if (uid == null || uid.isEmpty) {
      return {'success': false, 'error': 'Please login first'};
    }

    final payload = <String, dynamic>{
      'userId': uid,
      'name': _userProfile.name,
      if (_userProfile.age >= 18 && _userProfile.age <= 99) 'age': _userProfile.age,
      'bio': _userProfile.bio,
      'work': _userProfile.work.isNotEmpty ? _userProfile.work : _userProfile.job,
      'education': _userProfile.education,
      'heightCm': _userProfile.heightCm,
      'lookingFor': _userProfile.lookingFor,
      'prompts': _userProfile.prompts,
      'city': _userProfile.city,
      'state': _userProfile.state,
      'country': _userProfile.country,
      'avatarUrl': _userProfile.photoUrl,
      'galleryPhotos': _userProfile.galleryPhotos,
      'interests': _userProfile.interests,
      'languages': _userProfile.languages,
      'hideCity': _userProfile.hideCity,
      'hideOnlineStatus': _userProfile.hideOnlineStatus,
      'isCompleted': true,
      'currentStep': 10,
      if (publish) 'publish': true,
    };

    final res = await ApiService.instance.updateProfile(payload);
    if (res['success'] == true) {
      final p = res['profile'];
      if (p is Map<String, dynamic>) {
        restoreUserProfileFromDb({
          ...p,
          'profileCompleteness': res['profileCompleteness'] ?? p['profileCompleteness'],
          'completenessHint': res['completenessHint'] ?? p['completenessHint'],
          'photoCount': res['photoCount'] ?? p['photoCount'],
          'isPublished': res['isPublished'] ?? p['isPublished'],
        });
      }
      notifyListeners();
    }
    return res;
  }

  Future<bool> syncProfileToBackend() async {
    final res = await syncProfileWithResult();
    return res['success'] == true;
  }

  // LinkUp Coins Unified Wallet State (V1 Single Virtual Currency)
  int _availableCoins = 0; // Available Coins ready to spend
  int get availableCoins => _availableCoins;

  int _lockedCoins = 0; // Locked Coins for ongoing sessions
  int get lockedCoins => _lockedCoins;
  int get reservedCoins => _lockedCoins;

  int get totalCoins => _availableCoins + _lockedCoins; // 1,100 Total Coins

  // Backward-compatibility getters
  int get diamondBalance => _availableCoins;
  double get walletBalance => _availableCoins.toDouble();
  double get reservedBalance => _lockedCoins.toDouble();
  double _creatorEarnings = 0.0;
  double get creatorEarnings => _creatorEarnings;

  final Set<String> _processedTransactionIds = {};

  final List<WalletTransaction> _transactions = [];
  List<WalletTransaction> get transactions => List.unmodifiable(_transactions);

  // Active Conversations & Messages for Chat Tab
  final List<Map<String, dynamic>> _conversations = [];
  List<Map<String, dynamic>> get conversations => List.unmodifiable(_conversations);

  final Map<String, List<Map<String, dynamic>>> _messagesByConv = {};

  List<Map<String, dynamic>> getMessages(String convId) {
    return _messagesByConv[convId] ?? [
      {
        'id': 'init_1',
        'isMe': false,
        'text': 'Hello! Excited to connect with you on LinkUp!',
        'time': 'Just now',
        'status': 'read',
      }
    ];
  }

  void addMessage({required String convId, required String text, required bool isMe}) {
    if (!_messagesByConv.containsKey(convId)) {
      _messagesByConv[convId] = [];
    }
    _messagesByConv[convId]!.add({
      'id': 'msg_${DateTime.now().millisecondsSinceEpoch}',
      'isMe': isMe,
      'text': text,
      'time': 'Just now',
      'status': 'delivered',
    });

    final idx = _conversations.indexWhere((c) => c['id'] == convId);
    if (idx != -1) {
      _conversations[idx]['lastMessage'] = text;
      _conversations[idx]['time'] = 'Just now';
      if (!isMe) {
        _conversations[idx]['unread'] = (_conversations[idx]['unread'] as int? ?? 0) + 1;
      }
    }
    notifyListeners();
  }

  void markConversationRead(String convId) {
    final idx = _conversations.indexWhere((c) => c['id'] == convId);
    if (idx != -1) {
      _conversations[idx]['unread'] = 0;
      notifyListeners();
    }
  }

  // Admin Settings
  AdminSettingsModel _adminSettings = const AdminSettingsModel();
  AdminSettingsModel get adminSettings => _adminSettings;

  void updateAdminSettings(AdminSettingsModel settings) {
    _adminSettings = settings;
    notifyListeners();
  }

  // Video Call History State
  final List<CallRecord> _callHistory = [];

  List<CallRecord> get callHistory => List.unmodifiable(_callHistory);

  void addCallRecord(CallRecord record) {
    _callHistory.insert(0, record);
    notifyListeners();
  }

  void clearCallHistory() {
    _callHistory.clear();
    notifyListeners();
  }

  void deleteCallRecord(String id) {
    _callHistory.removeWhere((c) => c.id == id);
    notifyListeners();
  }

  // Creators Listing
  final List<CreatorModel> _allCreators = [];
  List<CreatorModel> get activeCreators =>
      _allCreators.where((c) => c.isActive).toList();
  List<CreatorModel> get allCreators => _allCreators;

  // Global Liked, Followed & Saved Creators State (Instagram-Style Favorites & Bookmarks)
  final Set<String> _likedCreatorIds = {};
  final Set<String> _savedCreatorIds = {};
  final Set<String> _followedCreatorIds = {};
  final Map<String, int> _creatorLikeCounts = {};
  final Map<String, int> _creatorFollowerCounts = {};

  Set<String> get likedCreatorIds => _likedCreatorIds;
  Set<String> get savedCreatorIds => _savedCreatorIds;
  Set<String> get followedCreatorIds => _followedCreatorIds;

  int get likedCount => _likedCreatorIds.length;
  int get savedCount => _savedCreatorIds.length;
  int get followedCount => _followedCreatorIds.length;

  bool isCreatorLiked(String id) => _likedCreatorIds.contains(id);
  bool isCreatorSaved(String id) => _savedCreatorIds.contains(id);
  bool isCreatorFollowed(String id) => _followedCreatorIds.contains(id);

  int getCreatorLikeCount(String id, {int initialCount = 0}) {
    return _creatorLikeCounts[id] ?? initialCount;
  }

  void setCreatorLikeCount(String id, int count) {
    _creatorLikeCounts[id] = count;
    notifyListeners();
  }

  final List<Map<String, dynamic>> _creatorFansActivity = [];
  List<Map<String, dynamic>> get creatorFansActivity => _creatorFansActivity;

  void addFanActivity({
    required String creatorId,
    required String action,
    String? fanName,
    String? fanPhoto,
    String? fanCity,
    String? fanBio,
  }) {
    final name = fanName ?? (userName.isNotEmpty ? userName : 'LinkUp Member');
    final photo = fanPhoto ?? userPhoto;
    final city = fanCity ?? (userCity.isNotEmpty ? userCity : 'Chennai');
    final bio = fanBio ?? (userBio.isNotEmpty ? userBio : 'Active on LinkUp looking for 1-on-1 video calls!');
    final type = action == 'follow' ? 'Started Following you' : 'Liked your profile';
    final uid = backendUserId ?? 'user_me';

    _creatorFansActivity.removeWhere((item) =>
        item['userId'] == uid &&
        item['action'] == action &&
        item['creatorId'] == creatorId);

    _creatorFansActivity.insert(0, {
      'id': 'fan_${DateTime.now().millisecondsSinceEpoch}',
      'userId': uid,
      'creatorId': creatorId,
      'name': name,
      'age': _userProfile.age > 0 ? _userProfile.age : 22,
      'avatar': photo,
      'city': city,
      'bio': bio,
      'work': _userProfile.work.isNotEmpty ? _userProfile.work : _userProfile.job,
      'lookingFor': _userProfile.lookingFor,
      'prompts': List<Map<String, String>>.from(_userProfile.prompts),
      'type': type,
      'action': action,
      'galleryPhotos': List<String>.from(_userProfile.galleryPhotos),
      'interests': List<String>.from(_userProfile.interests),
      'languages': List<String>.from(_userProfile.languages),
      'time': 'Just now',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    notifyListeners();
  }

  Future<void> toggleLikeCreator(String id) async {
    final bool wasLiked = _likedCreatorIds.contains(id);
    final int previousCount = _creatorLikeCounts[id] ?? (wasLiked ? 1 : 0);
    final bool nowLiked = !wasLiked;

    if (nowLiked) {
      _likedCreatorIds.add(id);
      _creatorLikeCounts[id] = previousCount + 1;
      addFanActivity(creatorId: id, action: 'like');
    } else {
      _likedCreatorIds.remove(id);
      _creatorLikeCounts[id] = previousCount > 0 ? previousCount - 1 : 0;
      _creatorFansActivity.removeWhere((item) =>
          item['userId'] == (backendUserId ?? 'user_me') &&
          item['action'] == 'like' &&
          item['creatorId'] == id);
    }
    notifyListeners();

    final uid = _backendUserId;
    if (uid != null && uid.isNotEmpty) {
      final res = await ApiService.instance.interactWithCreator(
        creatorId: id,
        userId: uid,
        action: 'like',
        active: nowLiked,
      );
      if (res['success'] != true) {
        // Roll back optimistic update on failure
        if (wasLiked) {
          _likedCreatorIds.add(id);
        } else {
          _likedCreatorIds.remove(id);
        }
        _creatorLikeCounts[id] = previousCount;
        notifyListeners();
      } else if (res['likesCount'] is int) {
        _creatorLikeCounts[id] = res['likesCount'] as int;
        notifyListeners();
      }
    }
  }

  int getCreatorFollowerCount(String id, {int initialCount = 0}) {
    return _creatorFollowerCounts[id] ?? initialCount;
  }

  void setCreatorFollowerCount(String id, int count) {
    _creatorFollowerCounts[id] = count;
    notifyListeners();
  }

  Future<void> toggleFollowCreator(String id) async {
    final bool wasFollowed = _followedCreatorIds.contains(id);
    final int previousCount = _creatorFollowerCounts[id] ?? (wasFollowed ? 1 : 0);
    final bool nowFollowed = !wasFollowed;

    if (nowFollowed) {
      _followedCreatorIds.add(id);
      _creatorFollowerCounts[id] = previousCount + 1;
      addFanActivity(creatorId: id, action: 'follow');
    } else {
      _followedCreatorIds.remove(id);
      _creatorFollowerCounts[id] = previousCount > 0 ? previousCount - 1 : 0;
      _creatorFansActivity.removeWhere((item) =>
          item['userId'] == (backendUserId ?? 'user_me') &&
          item['action'] == 'follow' &&
          item['creatorId'] == id);
    }
    notifyListeners();

    final uid = _backendUserId;
    if (uid != null && uid.isNotEmpty) {
      final res = await ApiService.instance.interactWithCreator(
        creatorId: id,
        userId: uid,
        action: 'follow',
        active: nowFollowed,
      );
      if (res['success'] != true) {
        // Roll back optimistic update on failure
        if (wasFollowed) {
          _followedCreatorIds.add(id);
        } else {
          _followedCreatorIds.remove(id);
        }
        _creatorFollowerCounts[id] = previousCount;
        notifyListeners();
      } else if (res['followers'] != null) {
        final serverFollowers = int.tryParse(res['followers'].toString());
        if (serverFollowers != null) {
          _creatorFollowerCounts[id] = serverFollowers;
          notifyListeners();
        }
      }
    }
  }

  void toggleSaveCreator(String id) {
    if (_savedCreatorIds.contains(id)) {
      _savedCreatorIds.remove(id);
    } else {
      _savedCreatorIds.add(id);
    }
    notifyListeners();
  }

  List<CreatorModel> get likedCreators =>
      _allCreators.where((c) => _likedCreatorIds.contains(c.id)).toList();

  List<CreatorModel> get savedCreators =>
      _allCreators.where((c) => _savedCreatorIds.contains(c.id)).toList();

  List<CreatorModel> get followedCreators =>
      _allCreators.where((c) => _followedCreatorIds.contains(c.id)).toList();

  CreatorModel? getCreatorById(String id) {
    try {
      return _allCreators.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // LinkUp Coins Purchase Flow (Razorpay UPI / Card / Netbanking with Signature Check)
  // ---------------------------------------------------------------------------
  bool purchaseCoins({
    required CoinPackage package,
    required String transactionId,
    String paymentMethod = 'UPI',
  }) {
    // Prevent duplicate wallet credits for the same transaction (PRD Requirement)
    if (_processedTransactionIds.contains(transactionId)) {
      return false;
    }

    _processedTransactionIds.add(transactionId);
    _availableCoins += package.coins;

    _transactions.insert(
      0,
      WalletTransaction(
        id: transactionId,
        description: 'LinkUp Coins Purchase (${package.coins} Coins)',
        coins: package.coins,
        amountInr: package.priceInr.toDouble(),
        isCredit: true,
        type: TransactionType.purchase,
        status: 'Completed',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();

    if (_backendUserId != null) {
      ApiService.instance.rechargeWallet(
        userId: _backendUserId!,
        coins: package.coins,
        amountInr: package.priceInr.toDouble(),
      );
    }
    return true;
  }

  // Diamond Recharge Flow (Backward-compatible adapter)
  bool rechargeDiamonds({
    required DiamondPackage package,
    required String transactionId,
  }) {
    return purchaseCoins(package: package, transactionId: transactionId);
  }

  // Call Pre-Check (Section 5 & 10)
  CallCheckResult canStartVideoCall(CreatorModel creator) {
    // 1. Admin Video Control check (PRD Section 6B)
    if (!_adminSettings.isVideoConnectionEnabled) {
      return const CallCheckResult(
        isAllowed: false,
        errorMessage: 'Video connections are temporarily disabled by the administrator.',
      );
    }

    // 2. Admin Wallet Freeze check (PRD Section 6A)
    if (_adminSettings.isFreezeBalance) {
      return const CallCheckResult(
        isAllowed: false,
        errorMessage: 'Your diamond balance is currently frozen per administrative restrictions.',
      );
    }

    // 3. Insufficient balance check (PRD Section 5 & 14)
    if (_availableCoins < creator.diamondsPerMin) {
      return const CallCheckResult(
        isAllowed: false,
        errorMessage: 'Your coin balance is too low to start this connection.',
        isInsufficientBalance: true,
      );
    }

    return const CallCheckResult(isAllowed: true);
  }

  // Deduct coins for ongoing call
  bool deductDiamonds(int amount, String creatorName) {
    if (_adminSettings.isFreezeBalance) return false;
    if (_availableCoins < amount) return false;

    _availableCoins -= amount;
    _transactions.insert(
      0,
      WalletTransaction(
        id: 'CALL-${DateTime.now().millisecondsSinceEpoch}',
        description: 'Video Call with $creatorName',
        coins: amount,
        amountInr: amount.toDouble(),
        isCredit: false,
        type: TransactionType.callUsage,
        status: 'Completed',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
    return true;
  }

  // ---------------------------------------------------------------------------
  // G. Booking Workflow — Escrow Engine Methods (PDF order)
  // ---------------------------------------------------------------------------

  /// Step 4: Coins reserved -> Deducts from available coins, moves to locked bucket
  bool reserveBooking({
    required String serviceName,
    required double amount,
    required String creatorName,
  }) {
    final coinAmount = amount.round();
    if (_availableCoins < coinAmount) return false;

    _availableCoins -= coinAmount;
    _lockedCoins += coinAmount;

    _transactions.insert(
      0,
      WalletTransaction(
        id: 'HOLD-${DateTime.now().millisecondsSinceEpoch}',
        description: 'Session Hold – $serviceName ($creatorName)',
        coins: coinAmount,
        amountInr: amount,
        isCredit: false,
        type: TransactionType.sessionHold,
        status: 'Reserved',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
    return true;
  }

  /// Step 5 Refund: Creator declines or 30s timeout -> 100% refund to available coins
  void refundReservedBooking({
    required String serviceName,
    required double amount,
    String reason = 'Timeout / Declined',
  }) {
    final coinAmount = amount.round();
    _lockedCoins = (_lockedCoins - coinAmount).clamp(0, 99999999);
    _availableCoins += coinAmount;

    _transactions.insert(
      0,
      WalletTransaction(
        id: 'REFUND-${DateTime.now().millisecondsSinceEpoch}',
        description: '100% Refund – $serviceName ($reason)',
        coins: coinAmount,
        amountInr: amount,
        isCredit: true,
        type: TransactionType.refund,
        status: 'Refunded',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
  }

  /// Step 9 & 10: Session completed -> Commission split (70% creator, 30% platform) & wallet update
  Map<String, double> completeBookingSettlement({
    required String serviceName,
    required double amount,
    double creatorSharePercent = 0.70, // 70% Creator, 30% Platform
  }) {
    final coinAmount = amount.round();

    // Release any unused escrow locked coins back to available coins
    if (_lockedCoins > 0) {
      final refundRemainder = (_lockedCoins - coinAmount).clamp(0, 99999999);
      _lockedCoins = 0;
      if (refundRemainder > 0) {
        _availableCoins += refundRemainder;
      }
    }

    final creatorPayout = amount * creatorSharePercent;
    final platformCommission = amount * (1.0 - creatorSharePercent);
    _creatorEarnings += creatorPayout;

    _transactions.insert(
      0,
      WalletTransaction(
        id: 'SETTLED-${DateTime.now().millisecondsSinceEpoch}',
        description: 'Completed – $serviceName ($coinAmount Coins)',
        coins: coinAmount,
        amountInr: amount,
        isCredit: false,
        type: serviceName.contains('Photo') ? TransactionType.photoPurchase : TransactionType.callUsage,
        status: 'Completed',
        timestamp: DateTime.now(),
      ),
    );

    notifyListeners();
    return {
      'total': amount,
      'creatorPayout': creatorPayout,
      'platformCommission': platformCommission,
    };
  }

  /// Step 11: Rating & Review recorded for Creator
  void addRatingAndReview({
    required String creatorId,
    required int rating,
    required String review,
    List<String> tags = const [],
  }) {
    // In production, syncs with backend API
    notifyListeners();
  }
}
