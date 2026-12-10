import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import express from 'express';
import jwt from 'jsonwebtoken';

import { prisma } from '../dist/lib/prisma.js';
import { JWT_SECRET, requireAuth, invalidateAppSettingsCache } from '../dist/lib/settings.js';
import { authRouter } from '../dist/routes/auth.routes.js';
import { walletRouter } from '../dist/routes/wallet.routes.js';
import { profileRouter } from '../dist/routes/profile.routes.js';
import { creatorRouter } from '../dist/routes/creator.routes.js';
import { usersRouter } from '../dist/routes/users.routes.js';
import { notificationsRouter } from '../dist/routes/notifications.routes.js';
import { devicesRouter } from '../dist/routes/devices.routes.js';
import { callRouter } from '../dist/routes/call.routes.js';
import { callBillingManager } from '../dist/services/call-billing.manager.js';

function createTestApp() {
  const app = express();
  app.use(express.json());
  app.use('/api/v1/auth', authRouter);
  app.use('/api/v1/wallet', walletRouter);
  app.use('/api/v1/profile', profileRouter);
  app.use('/api/v1/creators', creatorRouter);
  app.use('/api/v1/users', usersRouter);
  app.use('/api/v1/notifications', notificationsRouter);
  app.use('/api/v1/devices', devicesRouter);
  app.use('/api/v1/calls', callRouter);
  return app;
}

async function requestApp(app, method, path, { headers = {}, body } = {}) {
  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  try {
    const res = await fetch(`${baseUrl}${path}`, {
      method,
      headers: {
        ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        ...headers,
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    let json = null;
    try {
      json = text ? JSON.parse(text) : null;
    } catch {
      json = text;
    }
    return { status: res.status, body: json };
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

function createFakeIo() {
  const globalEmits = [];
  const roomEmits = [];
  const io = {
    emit(event, payload) {
      globalEmits.push({ event, payload });
    },
    to(room) {
      return {
        emit(event, payload) {
          roomEmits.push({ room, event, payload });
        },
      };
    },
    globalEmits,
    roomEmits,
  };
  return io;
}

function stubPrisma(t, overrides) {
  const saved = [];
  for (const [key, val] of Object.entries(overrides)) {
    const desc = Object.getOwnPropertyDescriptor(prisma, key);
    saved.push({ key, desc });
    const base = prisma[key];
    if (typeof val === 'function') {
      Object.defineProperty(prisma, key, {
        value: val,
        writable: true,
        enumerable: true,
        configurable: true,
      });
    } else {
      const merged = new Proxy(base || {}, {
        get(target, prop) {
          if (prop in val) return val[prop];
          return typeof target[prop] === 'function' ? target[prop].bind(target) : target[prop];
        },
      });
      Object.defineProperty(prisma, key, {
        value: merged,
        writable: true,
        enumerable: true,
        configurable: true,
      });
    }
  }
  const restore = () => {
    for (const { key, desc } of saved.reverse()) {
      if (desc) {
        Object.defineProperty(prisma, key, desc);
      } else {
        delete prisma[key];
      }
    }
    saved.length = 0;
  };
  t.after(restore);
  return restore;
}

test('requireAuth sets both req.authUserId and req.userId and rejects missing/invalid JWTs with 401', () => {
  // Missing Authorization header
  {
    const req = { headers: {} };
    let statusCode = null;
    let jsonBody = null;
    let nextCalled = false;
    const res = {
      status(code) {
        statusCode = code;
        return this;
      },
      json(payload) {
        jsonBody = payload;
        return this;
      },
    };
    requireAuth(req, res, () => {
      nextCalled = true;
    });
    assert.equal(statusCode, 401);
    assert.equal(jsonBody?.success, false);
    assert.equal(nextCalled, false);
  }

  // Invalid JWT
  {
    const req = { headers: { authorization: 'Bearer invalid.jwt.token' } };
    let statusCode = null;
    let nextCalled = false;
    const res = {
      status(code) {
        statusCode = code;
        return this;
      },
      json() {
        return this;
      },
    };
    requireAuth(req, res, () => {
      nextCalled = true;
    });
    assert.equal(statusCode, 401);
    assert.equal(nextCalled, false);
  }

  // Valid JWT signed with JWT_SECRET
  {
    const uid = '11111111-1111-4111-8111-111111111111';
    const token = jwt.sign({ userId: uid, role: 'USER' }, JWT_SECRET, { expiresIn: '1h' });
    const req = { headers: { authorization: `Bearer ${token}` } };
    let statusCode = null;
    let nextCalled = false;
    const res = {
      status(code) {
        statusCode = code;
        return this;
      },
      json() {
        return this;
      },
    };
    requireAuth(req, res, () => {
      nextCalled = true;
    });
    assert.equal(statusCode, null);
    assert.equal(nextCalled, true);
    assert.equal(req.authUserId, uid);
    assert.equal(req.userId, uid);
  }
});

test('JWT_SECRET signs & verifies tokens consistently across auth/me and creators/apply', async (t) => {
  const app = createTestApp();
  const userId = '22222222-2222-4222-8222-222222222222';
  const token = jwt.sign({ userId, role: 'USER' }, JWT_SECRET, { expiresIn: '1h' });

  const lookedUpUserIds = [];
  let createdAppUserId = null;

  stubPrisma(t, {
    user: {
      findUnique: async ({ where }) => {
        lookedUpUserIds.push(where.id);
        if (where.id === userId) {
          return {
            id: userId,
            email: 'consistent@test.local',
            phone: null,
            role: 'USER',
            isActive: true,
            profile: { name: 'Consistent User', isCompleted: true },
            wallet: { balance: 100 },
            creator: null,
          };
        }
        return null;
      },
    },
    creatorApplication: {
      findFirst: async () => null,
      create: async ({ data }) => {
        createdAppUserId = data.userId;
        return { id: 'app_1', ...data };
      },
    },
    userProfile: {
      updateMany: async () => ({ count: 1 }),
    },
  });

  const meRes = await requestApp(app, 'GET', '/api/v1/auth/me', {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(meRes.status, 200);
  assert.equal(meRes.body?.success, true);
  assert.equal(meRes.body?.user?.id, userId);

  const applyRes = await requestApp(app, 'POST', '/api/v1/creators/apply', {
    headers: { Authorization: `Bearer ${token}` },
    body: {
      userId: '00000000-0000-4000-8000-000000000000', // overridden by JWT decoded userId
      legalName: 'Consistent User',
      videoCallPrice: 50,
      voiceCallPrice: 30,
    },
  });
  assert.equal(applyRes.status, 200);
  assert.equal(applyRes.body?.success, true);
  assert.equal(createdAppUserId, userId);
  assert.ok(lookedUpUserIds.includes(userId));
});

test('Security rejections return 401 on protected endpoints and passwordless login', async (t) => {
  const app = createTestApp();

  const unauthChecks = [
    ['POST', '/api/v1/wallet/recharge', { coins: 500 }],
    ['GET', '/api/v1/wallet/balance'],
    ['GET', '/api/v1/wallet/transactions'],
    ['DELETE', '/api/v1/profile/delete-account'],
    ['POST', '/api/v1/creators/toggle-online', { isOnline: true }],
    ['GET', '/api/v1/auth/me'],
    ['GET', '/api/v1/users/blocked'],
    ['GET', '/api/v1/notifications/unread-count'],
    ['POST', '/api/v1/devices', { token: 'device_token_123456' }],
    ['POST', '/api/v1/calls/call-1/rate-user', { stars: 5 }],
    ['POST', '/api/v1/calls/call-1/rate-creator', { rating: 5 }],
    ['POST', '/api/v1/creators/creator-1/request-call', { durationMinutes: 3 }],
  ];

  for (const [method, path, body] of unauthChecks) {
    const res = await requestApp(app, method, path, { body });
    assert.equal(res.status, 401, `Expected 401 for ${method} ${path}, got ${res.status}`);
  }

  stubPrisma(t, {
    user: {
      findFirst: async () => ({
        id: '33333333-3333-4333-8333-333333333333',
        email: 'otpuser@test.local',
        phone: '+919876543210',
        passwordHash: null,
        isActive: true,
        role: 'USER',
        profile: null,
        wallet: { balance: 100 },
      }),
    },
  });

  const loginRes = await requestApp(app, 'POST', '/api/v1/auth/login', {
    body: { email: 'otpuser@test.local', password: 'any-password' },
  });
  assert.equal(loginRes.status, 401);
  assert.equal(loginRes.body?.success, false);
  assert.match(loginRes.body?.error || '', /OTP|Google/i);
});

test('Authenticated routes receive req.authUserId cleanly (/users/blocked, /notifications/unread-count, /devices)', async (t) => {
  const app = createTestApp();
  const userId = '44444444-4444-4444-8444-444444444444';
  const token = jwt.sign({ userId, role: 'USER' }, JWT_SECRET, { expiresIn: '1h' });

  let blockedQueryBlockerId = null;
  let notifCountUserId = null;
  let deviceUserId = null;

  stubPrisma(t, {
    block: {
      findMany: async ({ where }) => {
        blockedQueryBlockerId = where.blockerId;
        return [];
      },
    },
    notification: {
      count: async ({ where }) => {
        notifCountUserId = where.userId;
        return 3;
      },
    },
    deviceToken: {
      upsert: async ({ create }) => {
        deviceUserId = create.userId;
        return { id: 'dev_1', ...create };
      },
    },
    user: {
      update: async () => ({ id: userId }),
    },
  });

  const blockedRes = await requestApp(app, 'GET', '/api/v1/users/blocked', {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(blockedRes.status, 200);
  assert.equal(blockedQueryBlockerId, userId);

  const notifRes = await requestApp(app, 'GET', '/api/v1/notifications/unread-count', {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(notifRes.status, 200);
  assert.equal(notifRes.body?.unreadCount, 3);
  assert.equal(notifCountUserId, userId);

  const devRes = await requestApp(app, 'POST', '/api/v1/devices', {
    headers: { Authorization: `Bearer ${token}` },
    body: { token: 'fcm_device_token_1234567890' },
  });
  assert.equal(devRes.status, 200);
  assert.equal(deviceUserId, userId);
});

test('callBillingManager activateCall enforces 3/5/10 min autoCutTimer, prevents over-billing, and emits dual keys', async (t) => {
  invalidateAppSettingsCache();

  for (const durationMinutes of [3, 5, 10]) {
    const callId = `call_dur_${durationMinutes}`;
    const payerId = 'fan_1';
    const creatorId = 'creator_1';
    const creatorUserId = 'creator_user_1';

    let callState = {
      id: callId,
      callerId: payerId,
      payerId,
      creatorId,
      callType: 'VIDEO',
      durationMinutes,
      status: 'RINGING',
      agoraChannel: `req_creator_fan_${durationMinutes}`,
      initiatedBy: 'CREATOR',
      ratePerMin: 50,
      ratePerMinSnapshot: null,
      creatorSharePercentSnapshot: 70,
      commissionPercentSnapshot: 30,
      billedMinutes: 0,
      durationSecs: 0,
      totalCoins: 0,
      startedAt: null,
      endsAt: null,
      endReason: null,
      creator: {
        id: creatorId,
        userId: creatorUserId,
        isOnline: true,
        isAvailable: true,
        videoCallPrice: 50,
        voiceCallPrice: 30,
        happyHourUntil: null,
      },
    };
    let fanBalance = 1000;
    let creatorBalance = 0;

    const restore = stubPrisma(t, {
      adminSetting: {
        findUnique: async () => ({
          id: 1,
          minCallRate: 10,
          maxCallRate: 100,
          minBalanceMinutes: 2,
          maxCallDurationMinutes: 60,
          inviteExpirySeconds: 120,
          creatorSharePercent: 70,
          commissionPercent: 30,
          happyHourDiscountPercent: 20,
          isFreezeBalance: false,
          isVideoConnectionEnabled: true,
        }),
      },
      creator: {
        findUnique: async () => ({ ...callState.creator }),
        update: async ({ data }) => {
          callState.creator = { ...callState.creator, ...data };
          return callState.creator;
        },
      },
      callSession: {
        findUnique: async ({ where }) => (where.id === callId ? { ...callState } : null),
        updateMany: async ({ where, data }) => {
          if (where.id !== callId) return { count: 0 };
          const allowed = where.status?.in || [];
          if (allowed.length && !allowed.includes(callState.status)) {
            return { count: 0 };
          }
          callState = { ...callState, ...data };
          return { count: 1 };
        },
      },
      wallet: {
        findUnique: async ({ where }) => {
          if (where.userId === payerId) {
            return { id: 'w_fan', userId: payerId, balance: fanBalance, isFrozen: false };
          }
          if (where.userId === creatorUserId) {
            return { id: 'w_creator', userId: creatorUserId, balance: creatorBalance, isFrozen: false };
          }
          return null;
        },
      },
      userProfile: { findUnique: async () => ({ name: 'Fan' }) },
      notificationPref: {
        upsert: async () => ({
          callsEnabled: true,
          followsEnabled: true,
          likesEnabled: true,
          callRequestsEnabled: true,
          payoutsEnabled: true,
          walletEnabled: true,
          vibrate: true,
          quietHoursEnabled: false,
        }),
      },
      notification: {
        create: async ({ data }) => ({ id: 'notif_1', ...data, createdAt: new Date() }),
        count: async () => 1,
      },
      deviceToken: { findMany: async () => [] },
      pushLog: { create: async () => ({}) },
      user: { findUnique: async () => ({ fcmToken: null }) },
      $transaction: async (fn) => {
        const tx = {
          callSession: {
            findUnique: async () => ({ ...callState }),
            update: async ({ data }) => {
              callState.billedMinutes = data.billedMinutes ?? callState.billedMinutes;
              callState.durationSecs = data.durationSecs ?? callState.durationSecs;
              if (data.totalCoins?.increment) {
                callState.totalCoins += data.totalCoins.increment;
              }
              return { ...callState };
            },
          },
          wallet: {
            findUnique: async ({ where }) => {
              if (where.userId === payerId) {
                return { id: 'w_fan', userId: payerId, balance: fanBalance, isFrozen: false };
              }
              return null;
            },
            update: async ({ data }) => {
              if (data.balance?.decrement) fanBalance -= data.balance.decrement;
              return { id: 'w_fan', userId: payerId, balance: fanBalance, isFrozen: false };
            },
            upsert: async ({ update }) => {
              if (update.balance?.increment) creatorBalance += update.balance.increment;
              return { id: 'w_creator', userId: creatorUserId, balance: creatorBalance, isFrozen: false };
            },
          },
          walletTransaction: {
            create: async ({ data }) => ({ id: `tx_${Date.now()}`, ...data }),
          },
        };
        return fn(tx);
      },
    });

    const io = createFakeIo();
    const res = await callBillingManager.activateCall(callId, io);

    assert.equal(res.activated, true);
    assert.equal(res.remainingSeconds, durationMinutes * 60);
    const diffMs = new Date(res.endsAt).getTime() - new Date(res.startedAt).getTime();
    assert.equal(diffMs, durationMinutes * 60 * 1000);

    // Verify creator:status_change emitted with isOnline, isAvailable, isBusy on activation
    const busyEmit = io.globalEmits.find((e) => e.event === 'creator:status_change');
    assert.ok(busyEmit);
    assert.deepEqual(busyEmit.payload, {
      creatorId,
      isOnline: true,
      isAvailable: false,
      isBusy: true,
    });

    // Verify autoCutTimer was registered
    assert.ok(callBillingManager.autoCutTimers.has(callId));

    // Attempt to bill past durationMinutes (minuteIndex = durationMinutes + 1) -> blocked + ends call
    const overBill = await callBillingManager.billMinute(callId, durationMinutes + 1, io);
    assert.equal(overBill.billed, false);
    assert.equal(overBill.maxReached, true);

    // Verify call:ended was emitted with BOTH reason/endReason, durationSecs/durationSeconds, billedCoins/totalCoins
    const endedEmit = io.roomEmits.find((e) => e.event === 'call:ended');
    assert.ok(endedEmit);
    assert.equal(endedEmit.payload.reason, 'MAX_DURATION');
    assert.equal(endedEmit.payload.endReason, 'MAX_DURATION');
    assert.equal(typeof endedEmit.payload.durationSecs, 'number');
    assert.equal(endedEmit.payload.durationSeconds, endedEmit.payload.durationSecs);
    assert.equal(endedEmit.payload.billedCoins, endedEmit.payload.totalCoins);

    // Verify creator:status_change emitted with isBusy: false on endCall
    const freeEmit = io.globalEmits.filter((e) => e.event === 'creator:status_change').pop();
    assert.deepEqual(freeEmit.payload, {
      creatorId,
      isOnline: true,
      isAvailable: true,
      isBusy: false,
    });

    assert.equal(callBillingManager.autoCutTimers.has(callId), false);
    assert.equal(callBillingManager.activeCalls.has(callId), false);
    restore();
  }
});

test('callBillingManager enforces minBalanceMinutes on both req_ and invite_ channel prefixes', async (t) => {
  invalidateAppSettingsCache();

  for (const prefix of ['req_', 'invite_']) {
    const callId = `call_${prefix}lowbal`;
    const restore = stubPrisma(t, {
      adminSetting: {
        findUnique: async () => ({
          id: 1,
          minCallRate: 10,
          maxCallRate: 100,
          minBalanceMinutes: 2,
          maxCallDurationMinutes: 60,
          inviteExpirySeconds: 120,
          creatorSharePercent: 70,
          commissionPercent: 30,
          happyHourDiscountPercent: 20,
          isFreezeBalance: false,
          isVideoConnectionEnabled: true,
        }),
      },
      callSession: {
        findUnique: async () => ({
          id: callId,
          callerId: 'fan_low',
          payerId: 'fan_low',
          creatorId: 'creator_low',
          callType: 'VIDEO',
          durationMinutes: 3,
          status: 'RINGING',
          agoraChannel: `${prefix}abc_123`,
          initiatedBy: 'FAN',
          ratePerMin: 50,
          creator: {
            id: 'creator_low',
            userId: 'creator_u_low',
            isOnline: true,
            isAvailable: true,
            videoCallPrice: 50,
            voiceCallPrice: 30,
            happyHourUntil: null,
          },
        }),
      },
      creator: {
        findUnique: async () => ({
          id: 'creator_low',
          videoCallPrice: 50,
          voiceCallPrice: 30,
          happyHourUntil: null,
        }),
      },
      wallet: {
        findUnique: async () => ({
          id: 'w_low',
          userId: 'fan_low',
          balance: 75, // < 50 * 2
          isFrozen: false,
        }),
      },
    });

    const res = await callBillingManager.activateCall(callId);
    assert.equal(res.activated, false, `Expected ${prefix} to enforce minBalanceMinutes`);
    assert.equal(res.code, 'INSUFFICIENT_COINS');
    restore();
  }
});

test('reconcileActiveCalls expires stale RINGING calls via endCall(..., NO_ANSWER)', async (t) => {
  invalidateAppSettingsCache();
  const expiredCallId = 'expired_ringing_call_1';
  let status = 'RINGING';

  stubPrisma(t, {
    adminSetting: {
      findUnique: async () => ({
        id: 1,
        minCallRate: 10,
        maxCallRate: 100,
        minBalanceMinutes: 2,
        maxCallDurationMinutes: 60,
        inviteExpirySeconds: 120,
        creatorSharePercent: 70,
        commissionPercent: 30,
        happyHourDiscountPercent: 20,
        isFreezeBalance: false,
        isVideoConnectionEnabled: true,
      }),
    },
    callSession: {
      findMany: async ({ where }) => {
        if (where.status?.in?.includes('RINGING')) {
          return [{ id: expiredCallId }];
        }
        return [];
      },
      findUnique: async () => ({
        id: expiredCallId,
        callerId: 'fan_1',
        payerId: 'fan_1',
        creatorId: 'creator_1',
        initiatedBy: 'FAN',
        status,
        startedAt: null,
        durationSecs: 0,
        billedMinutes: 0,
        totalCoins: 0,
        creator: { id: 'creator_1', userId: 'creator_u_1', isOnline: true },
      }),
      updateMany: async ({ data }) => {
        status = data.status;
        return { count: 1 };
      },
    },
    creator: {
      update: async () => ({
        id: 'creator_1',
        isOnline: true,
        isAvailable: true,
      }),
    },
    userProfile: { findUnique: async () => ({ name: 'Fan' }) },
    notificationPref: {
      upsert: async () => ({
        callsEnabled: true,
        followsEnabled: true,
        likesEnabled: true,
        callRequestsEnabled: true,
        payoutsEnabled: true,
        walletEnabled: true,
        vibrate: true,
        quietHoursEnabled: false,
      }),
    },
    notification: {
      create: async ({ data }) => ({ id: 'notif_2', ...data, createdAt: new Date() }),
      count: async () => 1,
    },
    deviceToken: { findMany: async () => [] },
    pushLog: { create: async () => ({}) },
    user: { findUnique: async () => ({ fcmToken: null }) },
  });

  const io = createFakeIo();
  await callBillingManager.reconcileActiveCalls(io);

  assert.equal(status, 'ENDED');
  const endedEmit = io.roomEmits.find((e) => e.event === 'call:ended' && e.payload.callId === expiredCallId);
  assert.ok(endedEmit);
  assert.equal(endedEmit.payload.reason, 'NO_ANSWER');
  assert.equal(endedEmit.payload.endReason, 'NO_ANSWER');
  const statusEmit = io.globalEmits.find((e) => e.event === 'creator:status_change');
  assert.deepEqual(statusEmit?.payload, {
    creatorId: 'creator_1',
    isOnline: true,
    isAvailable: true,
    isBusy: false,
  });
});

test('GET /api/v1/creators excludes viewer own creator profile while keeping other creators visible', async (t) => {
  const { invalidateCreatorsCache } = await import('../dist/routes/creator.routes.js');
  invalidateCreatorsCache();
  invalidateAppSettingsCache();

  const app = createTestApp();
  const creatorAUserId = 'aaaa1111-1111-4111-8111-111111111111';
  const creatorBUserId = 'bbbb2222-2222-4222-8222-222222222222';
  const creatorAToken = jwt.sign({ userId: creatorAUserId, role: 'CREATOR' }, JWT_SECRET, { expiresIn: '1h' });

  stubPrisma(t, {
    block: { findMany: async () => [] },
    adminSetting: {
      findUnique: async () => ({
        id: 1,
        happyHourDiscountPercent: 20,
      }),
    },
    creator: {
      findMany: async () => [
        {
          id: 'c_a',
          userId: creatorAUserId,
          age: 24,
          isOnline: true,
          isAvailable: true,
          isActive: true,
          isApproved: true,
          isFeatured: false,
          videoCallPrice: 50,
          voiceCallPrice: 30,
          photoPrice: 100,
          happyHourUntil: null,
          boostUntil: null,
          rating: 5.0,
          reviewCount: 2,
          likesCount: 10,
          profession: 'Artist',
          followers: '5',
          tier: 'VIP',
          tags: ['Female'],
          languages: ['English'],
          user: {
            isVerified: true,
            profile: { name: 'Creator A', avatarUrl: 'https://cdn.example/a.jpg', galleryPhotos: [], bio: 'A', city: 'Chennai' },
            creatorApplications: [],
          },
        },
        {
          id: 'c_b',
          userId: creatorBUserId,
          age: 25,
          isOnline: true,
          isAvailable: true,
          isActive: true,
          isApproved: true,
          isFeatured: false,
          videoCallPrice: 60,
          voiceCallPrice: 30,
          photoPrice: 100,
          happyHourUntil: null,
          boostUntil: null,
          rating: 4.8,
          reviewCount: 4,
          likesCount: 25,
          profession: 'Host',
          followers: '12',
          tier: 'VIP',
          tags: ['Female'],
          languages: ['Tamil'],
          user: {
            isVerified: true,
            profile: { name: 'Creator B', avatarUrl: 'https://cdn.example/b.jpg', galleryPhotos: [], bio: 'B', city: 'Coimbatore' },
            creatorApplications: [],
          },
        },
      ],
    },
  });

  // Creator A views discovery -> sees Creator B, NOT Creator A
  const creatorARes = await requestApp(app, 'GET', '/api/v1/creators', {
    headers: { Authorization: `Bearer ${creatorAToken}` },
  });
  assert.equal(creatorARes.status, 200);
  const idsForA = (creatorARes.body?.data || []).map((c) => c.id);
  assert.deepEqual(idsForA, ['c_b']);

  // Unauthenticated / normal fan -> sees both Creator A and Creator B (from shared cache too)
  const fanRes = await requestApp(app, 'GET', '/api/v1/creators');
  assert.equal(fanRes.status, 200);
  const idsForFan = (fanRes.body?.data || []).map((c) => c.id);
  assert.deepEqual(idsForFan, ['c_a', 'c_b']);
});
