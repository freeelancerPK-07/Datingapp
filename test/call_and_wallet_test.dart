import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/models/user_profile_model.dart';
import 'package:version1/screens/active_call_screen.dart';
import 'package:version1/screens/creator_studio_screen.dart';
import 'package:version1/screens/home_screen.dart';
import 'package:version1/screens/notification_settings_screen.dart';
import 'package:version1/screens/phone_auth_screen.dart';
import 'package:version1/screens/profile_self_screen.dart';
import 'package:version1/screens/video_calls_screen.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/call_request_interactive_sheet.dart';

class _TestHttpOverrides extends HttpOverrides {
  final FutureOr<String> Function(Uri uri, String method) responder;
  _TestHttpOverrides(this.responder);

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FakeHttpClient(responder);
  }
}

class _FakeHttpClient implements HttpClient {
  final FutureOr<String> Function(Uri uri, String method) responder;
  _FakeHttpClient(this.responder);

  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeHttpClientRequest(url, method, responder);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  final Uri url;
  @override
  final String method;
  final FutureOr<String> Function(Uri uri, String method) responder;
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();

  _FakeHttpClientRequest(this.url, this.method, this.responder);

  @override
  HttpHeaders get headers => _headers;

  @override
  Encoding encoding = utf8;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  bool bufferOutput = true;

  @override
  int contentLength = -1;

  @override
  void add(List<int> data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<HttpClientResponse> close() async {
    final body = await responder(url, method);
    return _FakeHttpClientResponse(utf8.encode(body));
  }

  @override
  Future<HttpClientResponse> get done => close();

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final List<int> _bytes;
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();

  _FakeHttpClientResponse(this._bytes);

  @override
  int get statusCode => 200;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _bytes.length;

  @override
  HttpHeaders get headers => _headers;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    AppState.instance;

    // Mock permission_handler & flutter_secure_storage channels cleanly in widget tests
    const permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permChannel, (MethodCall call) async {
      if (call.method == 'checkPermissionStatus') return 0; // denied
      if (call.method == 'requestPermissions') {
        return <int, int>{1: 0, 7: 0};
      }
      return null;
    });
  });

  tearDown(() {
    AppState.instance.allCreators.clear();
    AppState.instance.clearCallHistory();
    AppState.instance.handleSocketEventForTest('wallet:update', {'balance': 0});
  });

  testWidgets('VideoCallsScreen renders [3, 5, 10] min chips (no 15 min) and updates duration copy dynamically',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    AppState.instance.allCreators
      ..clear()
      ..add(
        const CreatorModel(
          id: 'vc_creator_1',
          name: 'Diya Nair',
          age: 24,
          photoUrl: '',
          isOnline: true,
          isBusy: false,
          diamondsPerMin: 50,
          effectiveRatePerMin: 50,
        ),
      );
    AppState.instance.handleSocketEventForTest('wallet:update', {'balance': 0});

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: VideoCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the online creator card's video call button
    final videoBtn = find.descendant(
      of: find.byType(ElevatedButton),
      matching: find.byIcon(Icons.videocam_rounded),
    );
    expect(videoBtn, findsWidgets);
    await tester.tap(videoBtn.first);
    await tester.pumpAndSettle();

    // Verify [3, 5, 10] Mins chips and NO 15 Mins chip
    expect(find.text('3 Mins'), findsOneWidget);
    expect(find.text('5 Mins'), findsOneWidget);
    expect(find.text('10 Mins'), findsOneWidget);
    expect(find.text('15 Mins'), findsNothing);

    // Initial selection is 3 Mins -> 150 Coins
    expect(find.text('Request 3-Min Call (150 Coins)'), findsOneWidget);

    // Select 5 Mins -> dynamically updates copy to 250 Coins
    await tester.tap(find.text('5 Mins'));
    await tester.pumpAndSettle();
    expect(find.text('Request 5-Min Call (250 Coins)'), findsOneWidget);

    // Select 10 Mins -> dynamically updates copy to 500 Coins
    await tester.tap(find.text('10 Mins'));
    await tester.pumpAndSettle();
    expect(find.text('Request 10-Min Call (500 Coins)'), findsOneWidget);

    // Tap CTA with 0 coins -> insufficient balance sheet reflects dynamic 10-Minute copy
    await tester.tap(find.text('Request 10-Min Call (500 Coins)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10-Minute live HD video call with Diya Nair requires 500 LinkUp Coins'), findsOneWidget);
  });

  testWidgets('ActiveCallScreen ringing state shows Waiting for answer / Ringing without premature ticking and handles MAX_DURATION',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const creator = CreatorModel(
      id: 'ac_creator_1',
      name: 'Meera Rao',
      age: 24,
      photoUrl: '',
      diamondsPerMin: 50,
      effectiveRatePerMin: 50,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: ActiveCallScreen(
          creator: creator,
          isVideoCall: true,
          callId: 'call_ring_1',
          isCaller: true,
          initialDurationSeconds: 180,
          startedAt: null,
        ),
      ),
    );
    await tester.pump();

    // Verify ringing state UI with no premature elapsed timer
    expect(find.textContaining('Waiting for answer...'), findsOneWidget);
    expect(find.text('Ringing...'), findsOneWidget);
    expect(find.textContaining('Live (00:'), findsNothing);

    // Advance 3 seconds while still ringing -> still waiting, no elapsed timer
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('Waiting for answer...'), findsOneWidget);
    expect(find.text('Ringing...'), findsOneWidget);
    expect(find.textContaining('Live (00:'), findsNothing);

    // Simulate server auto-cut MAX_DURATION event via AppState
    AppState.instance.handleSocketEventForTest('call:ended', {
      'callId': 'call_ring_1',
      'reason': 'MAX_DURATION',
      'endReason': 'MAX_DURATION',
      'durationSecs': 180,
      'durationSeconds': 180,
      'billedCoins': 150,
      'totalCoins': 150,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Verify Post-Call sheet opens with MAX_DURATION auto-cut banner & interactive optional chips
    expect(find.textContaining('Session limit reached • Auto-Cut'), findsOneWidget);
    expect(find.textContaining('3-Minute Session Completed • Auto-Cut'), findsOneWidget);
    expect(find.text('Super Friendly'), findsOneWidget);

    // Clean unmount
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Post-Call review submits with stars only (optional comment/chips) and pops straight to root Home',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final prevOverrides = HttpOverrides.current;
    String? postedPath;
    HttpOverrides.global = _TestHttpOverrides((uri, method) {
      if (uri.path.contains('/rate-creator')) {
        postedPath = uri.path;
        return jsonEncode({'success': true, 'rating': 5.0, 'reviewCount': 1});
      }
      return jsonEncode({'success': true, 'data': []});
    });
    addTearDown(() {
      HttpOverrides.global = prevOverrides;
    });

    const creator = CreatorModel(
      id: 'ac_creator_review_1',
      name: 'Meera Rao',
      age: 24,
      photoUrl: '',
      diamondsPerMin: 50,
      effectiveRatePerMin: 50,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    ctx,
                    MaterialPageRoute(
                      builder: (_) => const ActiveCallScreen(
                        creator: creator,
                        isVideoCall: true,
                        callId: 'call_review_fast_1',
                        isCaller: true,
                        initialDurationSeconds: 180,
                        startedAt: null,
                      ),
                    ),
                  );
                },
                child: const Text('HomeRoot'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('HomeRoot'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    AppState.instance.handleSocketEventForTest('call:ended', {
      'callId': 'call_review_fast_1',
      'reason': 'COMPLETED',
      'durationSecs': 60,
      'billedCoins': 50,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Scroll to & tap optional compliment chip + Submit & Close without entering any text note
    await tester.tap(find.text('Super Friendly'));
    await tester.pump();
    await tester.ensureVisible(find.text('Submit & Close'));
    await tester.tap(find.text('Submit & Close'));
    await tester.pumpAndSettle();

    expect(postedPath, contains('/calls/call_review_fast_1/rate-creator'));
    expect(find.byType(ActiveCallScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('CreatorStudioScreen preserves 2-tab layout without Rates tab',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = _TestHttpOverrides((uri, method) {
      final path = uri.path;
      if (path.contains('/creators/studio-stats')) {
        return jsonEncode({
          'success': true,
          'data': {
            'creatorId': 'c_studio_1',
            'userId': 'creator_user_test_1',
            'name': 'Studio Creator',
            'profession': 'Artist',
            'isOnline': true,
            'rates': {'videoCallPrice': 50, 'voiceCallPrice': 30, 'photoPrice': 100},
            'stats': {
              'totalCalls': 2,
              'completedCalls': 2,
              'creatorCoinsEarned': 210,
              'availableBalance': 210,
              'totalEarningsInr': '210.00',
              'profileLikes': 5,
              'reviewCount': 1,
              'rating': 5.0,
            },
            'recentCallers': [],
            'recentFans': [],
          },
        });
      }
      if (path.contains('/creators/me-status')) {
        return jsonEncode({
          'success': true,
          'isBoosted': false,
          'boostRemainingSeconds': 0,
          'happyHourRemainingSeconds': 0,
        });
      }
      if (path.contains('/creators/withdrawals')) {
        return jsonEncode({'success': true, 'withdrawals': []});
      }
      if (path.contains('/creators/call-requests')) {
        return jsonEncode({'success': true, 'requests': []});
      }
      return jsonEncode({'success': true});
    });
    addTearDown(() async {
      HttpOverrides.global = prevOverrides;
      await AppState.instance.logout();
    });

    await tester.runAsync(() async {
      AppState.instance.setBackendUserId('creator_user_test_1');
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: CreatorStudioScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(TabBar), findsOneWidget);
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.tabs.length, 2);
    expect(find.text('Calls'), findsOneWidget);
    expect(find.text('Fans & Likes'), findsOneWidget);
    expect(find.text('Rates'), findsNothing);
    expect(find.text('Preview as Fan'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await AppState.instance.logout();
    });
    await tester.pump();
  });

  testWidgets('PhoneAuthScreen renders cleanly inside 320x640 viewport with zero RenderFlex overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
    };
    addTearDown(() {
      FlutterError.onError = prevOnError;
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: PhoneAuthScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PhoneAuthScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('send_otp_btn')), findsOneWidget);
    expect(
      errors.where((e) => e.toString().contains('RenderFlex overflowed')),
      isEmpty,
    );
  });

  testWidgets('ProfileSelfScreen -> Settings & Preferences -> Notification Settings opens NotificationSettingsScreen with battery helper & test push',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    AppState.instance.saveOnboardingDraft(
      const UserProfile(
        name: 'Pradeep',
        gender: 'Male',
        city: 'Chennai',
        state: 'Tamil Nadu',
        interests: ['Music', 'Travel', 'Fitness'],
        languages: ['English'],
        profileCompleted: true,
        currentStep: 10,
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileSelfScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll down to Settings & Preferences -> Notification Settings
    await tester.scrollUntilVisible(
      find.text('Notification Settings'),
      300.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings & Preferences'), findsOneWidget);
    expect(find.text('Notification Settings'), findsOneWidget);

    await tester.tap(find.text('Notification Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(NotificationSettingsScreen), findsOneWidget);

    // Scroll to Call Reliability card
    await tester.scrollUntilVisible(
      find.text('Auto-Start Settings'),
      300.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Call Reliability'), findsOneWidget);
    expect(find.text('Reliable Call Ringing'), findsOneWidget);
    expect(find.text('Auto-Start Settings'), findsOneWidget);
    expect(find.text('Send Test Notification'), findsNothing);
  });

  testWidgets('CallRequestInteractiveSheet shows sending stage, transitions to waiting with Keep Browsing & Cancel Request, and cancels cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final sendCompleter = Completer<String>();
    final requestedUrls = <String>[];
    String? sentRequestId;
    bool cancelledCallbackCalled = false;

    const creator = CreatorModel(
      id: 'creator_interactive_1',
      name: 'Nila Verma',
      age: 24,
      photoUrl: '',
      isOnline: true,
      isBusy: false,
      diamondsPerMin: 50,
      effectiveRatePerMin: 50,
    );

    await HttpOverrides.runZoned(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      CallRequestInteractiveSheet.show(
                        context,
                        creator: creator,
                        durationMinutes: 3,
                        onRequestSent: (id) => sentRequestId = id,
                        onCancelled: () => cancelledCallbackCalled = true,
                      );
                    },
                    child: const Text('Open Request Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Request Sheet'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // 1. Sending phase visible immediately
        expect(find.text('Sending 3-Min Request...'), findsOneWidget);
        expect(find.text('Hide & Continue Browsing'), findsOneWidget);

        // 2. Complete the /request-call HTTP call -> transitions to interactive waiting phase
        sendCompleter.complete(
          jsonEncode({
            'sent': true,
            'success': true,
            'requestId': 'req_interactive_123',
            'expiresAt': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          }),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(sentRequestId, 'req_interactive_123');
        expect(find.text('Waiting for Nila Verma'), findsOneWidget);
        expect(find.text('Keep Browsing'), findsOneWidget);
        expect(find.text('Cancel Request'), findsOneWidget);

        // 3. Tap Cancel Request -> calls /cancel and closes sheet
        await tester.tap(find.text('Cancel Request'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(cancelledCallbackCalled, isTrue);
        expect(requestedUrls.any((u) => u.contains('/creators/creator_interactive_1/request-call')), isTrue);
        expect(requestedUrls.any((u) => u.contains('/creators/call-requests/req_interactive_123/cancel')), isTrue);
      },
      createHttpClient: (_) => _FakeHttpClient((uri, method) {
        requestedUrls.add('$method ${uri.path}');
        if (uri.path.endsWith('/request-call')) {
          return sendCompleter.future;
        }
        if (uri.path.endsWith('/cancel')) {
          return jsonEncode({'cancelled': true, 'success': true});
        }
        return jsonEncode({'success': true});
      }),
    );
  });
}
