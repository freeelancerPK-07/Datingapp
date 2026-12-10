import 'package:flutter_test/flutter_test.dart';
import 'package:version1/models/admin_settings_model.dart';
import 'package:version1/models/call_record_model.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/services/app_state.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    AppState.instance;
  });

  tearDown(() {
    final appState = AppState.instance;
    appState.allCreators.clear();
    appState.setUnreadNotificationCount(0);
    appState.updateAdminSettings(
      const AdminSettingsModel(
        isVideoConnectionEnabled: true,
        isFreezeBalance: false,
      ),
    );
    appState.handleSocketEventForTest('wallet:update', {'balance': 0});
  });

  group('CreatorModel.fromJson', () {
    test('parses gender, isBusy, isOnline, and isAvailable accurately', () {
      final busyCreator = CreatorModel.fromJson({
        'id': 'c_busy',
        'userId': 'u_busy',
        'name': 'Riya',
        'age': 24,
        'photoUrl': 'https://example.com/riya.jpg',
        'gender': 'Female',
        'isOnline': true,
        'isAvailable': false,
        'isBusy': true,
        'videoCallPrice': 60,
      });

      expect(busyCreator.gender, 'Female');
      expect(busyCreator.isOnline, isTrue);
      expect(busyCreator.isBusy, isTrue);
      expect(busyCreator.statusText, 'Busy');

      // Also derives isBusy from isOnline && !isAvailable when isBusy is omitted
      final derivedBusy = CreatorModel.fromJson({
        'id': 'c_derived',
        'name': 'Arjun',
        'age': 26,
        'photoUrl': '',
        'gender': 'Male',
        'isOnline': true,
        'isAvailable': false,
      });
      expect(derivedBusy.gender, 'Male');
      expect(derivedBusy.isBusy, isTrue);
      expect(derivedBusy.statusText, 'Busy');

      final onlineAvail = CreatorModel.fromJson({
        'id': 'c_online',
        'name': 'Maya',
        'age': 22,
        'photoUrl': '',
        'gender': 'Female',
        'isOnline': true,
        'isAvailable': true,
        'isBusy': false,
      });
      expect(onlineAvail.isOnline, isTrue);
      expect(onlineAvail.isBusy, isFalse);
      expect(onlineAvail.statusText, 'Online');

      final offline = CreatorModel.fromJson({
        'id': 'c_offline',
        'name': 'Kabir',
        'age': 27,
        'photoUrl': '',
        'gender': 'Male',
        'isOnline': false,
        'isAvailable': true,
      });
      expect(offline.isOnline, isFalse);
      expect(offline.isBusy, isFalse);
      expect(offline.statusText, 'Offline');
    });
  });

  group('CallRecord.fromJson', () {
    test('parses direction, endReason, status, durationFormatted, and coins', () {
      final incomingCompleted = CallRecord.fromJson({
        'id': 'call_1',
        'creatorId': 'c1',
        'otherUserName': 'Ananya',
        'otherUserPhoto': 'https://example.com/a.jpg',
        'direction': 'INCOMING',
        'status': 'ENDED',
        'endReason': 'MAX_DURATION',
        'durationSecs': 180,
        'durationFormatted': '3m 0s',
        'coins': 150,
      });

      expect(incomingCompleted.direction, 'INCOMING');
      expect(incomingCompleted.endReason, 'MAX_DURATION');
      expect(incomingCompleted.status, 'ENDED');
      expect(incomingCompleted.durationFormatted, '3m 0s');
      expect(incomingCompleted.durationText, '3m 0s');
      expect(incomingCompleted.coinsUsed, 150);
      expect(incomingCompleted.durationSeconds, 180);
      expect(incomingCompleted.type, CallType.completed);

      final missed = CallRecord.fromJson({
        'id': 'call_2',
        'creatorId': 'c2',
        'name': 'Rohan',
        'direction': 'OUTGOING',
        'status': 'ENDED',
        'endReason': 'NO_ANSWER',
        'durationSecs': 0,
        'durationFormatted': '0m 0s',
        'coins': 0,
      });
      expect(missed.direction, 'OUTGOING');
      expect(missed.endReason, 'NO_ANSWER');
      expect(missed.type, CallType.missed);
    });
  });

  group('AppState real-time socket handling', () {
    test('handleSocketEventForTest updates creator:status_change (isOnline, isBusy)', () {
      final appState = AppState.instance;
      appState.allCreators
        ..clear()
        ..add(
          const CreatorModel(
            id: 'creator_rt_1',
            userId: 'user_rt_1',
            name: 'Live Creator',
            age: 23,
            photoUrl: '',
            isOnline: false,
            isBusy: false,
            statusText: 'Offline',
          ),
        );

      appState.handleSocketEventForTest('creator:status_change', {
        'creatorId': 'creator_rt_1',
        'isOnline': true,
        'isAvailable': true,
        'isBusy': false,
      });
      expect(appState.allCreators.first.isOnline, isTrue);
      expect(appState.allCreators.first.isBusy, isFalse);
      expect(appState.allCreators.first.statusText, 'Online');

      appState.handleSocketEventForTest('creator:status_change', {
        'creatorId': 'creator_rt_1',
        'isOnline': true,
        'isAvailable': false,
        'isBusy': true,
      });
      expect(appState.allCreators.first.isOnline, isTrue);
      expect(appState.allCreators.first.isBusy, isTrue);
      expect(appState.allCreators.first.statusText, 'Busy');
    });

    test('handleSocketEventForTest emits on call_request, notification, wallet, and call:ended streams', () async {
      final appState = AppState.instance;

      final reqEvents = <Map<String, dynamic>>[];
      final notifEvents = <Map<String, dynamic>>[];
      final walletEvents = <Map<String, dynamic>>[];
      final endedEvents = <Map<String, dynamic>>[];

      final sub1 = appState.callRequestEventStream.listen(reqEvents.add);
      final sub2 = appState.notificationEventStream.listen(notifEvents.add);
      final sub3 = appState.walletUpdateStream.listen(walletEvents.add);
      final sub4 = appState.callEndedStream.listen(endedEvents.add);

      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
        await sub3.cancel();
        await sub4.cancel();
      });

      appState.handleSocketEventForTest('call_request:new', {
        'id': 'req_1',
        'creatorId': 'c1',
        'durationMinutes': 5,
      });
      appState.handleSocketEventForTest('call_request:updated', {
        'requestId': 'req_1',
        'status': 'ACCEPTED',
        'callId': 'call_99',
      });
      appState.handleSocketEventForTest('notification:new', {
        'id': 'notif_1',
        'type': 'CALL_REQUEST',
        'title': 'New call request',
        'unreadCount': 4,
      });
      appState.handleSocketEventForTest('wallet:update', {
        'balance': 750,
        'delta': 250,
        'reason': 'RECHARGE',
      });
      appState.setIncomingCall({'callId': 'call_99'});
      appState.handleSocketEventForTest('call:ended', {
        'callId': 'call_99',
        'reason': 'MAX_DURATION',
        'endReason': 'MAX_DURATION',
        'durationSecs': 180,
        'durationSeconds': 180,
        'billedCoins': 150,
        'totalCoins': 150,
      });

      await Future<void>.delayed(Duration.zero);

      expect(reqEvents.length, 2);
      expect(reqEvents[0]['id'], 'req_1');
      expect(reqEvents[1]['status'], 'ACCEPTED');

      expect(notifEvents.length, 1);
      expect(notifEvents.first['type'], 'CALL_REQUEST');
      expect(appState.unreadNotificationCount, 4);

      expect(walletEvents.length, 1);
      expect(walletEvents.first['balance'], 750);
      expect(appState.availableCoins, 750);

      expect(endedEvents.length, 1);
      expect(endedEvents.first['reason'], 'MAX_DURATION');
      expect(appState.incomingCall, isNull);
    });
  });

  group('AppState.canStartVideoCall', () {
    test('enforces minBalanceMinutes, isVideoConnectionEnabled, and !isFreezeBalance', () {
      final appState = AppState.instance;
      const creator = CreatorModel(
        id: 'c_check',
        name: 'Check Creator',
        age: 24,
        photoUrl: '',
        diamondsPerMin: 50,
        effectiveRatePerMin: 50,
      );

      // Default minBalanceMinutes is 2 -> requires 100 coins
      appState.handleSocketEventForTest('wallet:update', {'balance': 99});
      final lowBal = appState.canStartVideoCall(creator);
      expect(lowBal.isAllowed, isFalse);
      expect(lowBal.isInsufficientBalance, isTrue);

      // Sufficient balance (100 coins >= 50 * 2)
      appState.handleSocketEventForTest('wallet:update', {'balance': 100});
      final okBal = appState.canStartVideoCall(creator);
      expect(okBal.isAllowed, isTrue);

      // Explicit minMinutes (3 mins -> 150 coins required)
      final lowFor3 = appState.canStartVideoCall(creator, minMinutes: 3);
      expect(lowFor3.isAllowed, isFalse);
      expect(lowFor3.isInsufficientBalance, isTrue);

      // Admin freezes balance
      appState.updateAdminSettings(
        const AdminSettingsModel(
          isVideoConnectionEnabled: true,
          isFreezeBalance: true,
        ),
      );
      appState.handleSocketEventForTest('wallet:update', {'balance': 500});
      final frozenRes = appState.canStartVideoCall(creator);
      expect(frozenRes.isAllowed, isFalse);
      expect(frozenRes.errorMessage, contains('frozen'));

      // Admin disables video connections
      appState.updateAdminSettings(
        const AdminSettingsModel(
          isVideoConnectionEnabled: false,
          isFreezeBalance: false,
        ),
      );
      final disabledRes = appState.canStartVideoCall(creator);
      expect(disabledRes.isAllowed, isFalse);
      expect(disabledRes.errorMessage, contains('disabled'));
    });
  });

  group('AppState discoveryCreators & durable likes', () {
    test('discoveryCreators excludes own creator userId while keeping other creators visible', () async {
      final appState = AppState.instance;
      appState.setBackendUserId('user_self_1');
      appState.allCreators
        ..clear()
        ..addAll([
          const CreatorModel(
            id: 'c_self',
            userId: 'user_self_1',
            name: 'Self Creator',
            age: 24,
            photoUrl: '',
            likesCount: 7,
          ),
          const CreatorModel(
            id: 'c_other',
            userId: 'user_other_2',
            name: 'Other Creator',
            age: 25,
            photoUrl: '',
            likesCount: 19,
          ),
        ]);

      final discovery = appState.discoveryCreators;
      expect(discovery.map((c) => c.id).toList(), ['c_other']);
      expect(appState.activeCreators.map((c) => c.id).toList(), ['c_other']);
      expect(appState.isCreator, isTrue);

      final parsed = CreatorModel.fromJson({
        'id': 'c_parsed_likes',
        'name': 'Parsed',
        'likesCount': 42,
      });
      expect(parsed.likesCount, 42);

      await appState.logout();
    });

    test('toggleLikeCreator updates count optimistically from creator.likesCount and persists state', () async {
      final appState = AppState.instance;
      appState.allCreators
        ..clear()
        ..add(
          const CreatorModel(
            id: 'c_like_persist',
            userId: 'u_like_persist',
            name: 'Like Target',
            age: 23,
            photoUrl: '',
            likesCount: 12,
          ),
        );

      await appState.toggleLikeCreator('c_like_persist');
      expect(appState.isCreatorLiked('c_like_persist'), isTrue);
      expect(appState.getCreatorLikeCount('c_like_persist', initialCount: 12), 13);

      await appState.logout();
      expect(appState.isCreatorLiked('c_like_persist'), isFalse);
    });
  });
}
