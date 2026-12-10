import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

process.env.PRISMA_CONNECTION_LIMIT = process.env.PRISMA_CONNECTION_LIMIT || '1';
const { prisma } = await import('../dist/lib/prisma.js');
const { deleteUserPermanently } = await import('../dist/lib/userCleanup.js');

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const BACKEND_ROOT = path.resolve(__dirname, '..');

async function findFreePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const port = srv.address().port;
      srv.close(() => resolve(port));
    });
  });
}

async function waitForHealth(baseUrl, timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`${baseUrl}/health`);
      if (res.ok) {
        const data = await res.json();
        if (data?.status === 'UP' || data?.status === 'ok') {
          return data;
        }
      }
    } catch {
      // Server still booting
    }
    await new Promise((r) => setTimeout(r, 300));
  }
  throw new Error(`Timed out waiting for ${baseUrl}/health`);
}

/**
 * Lightweight Socket.IO v4 client over Node's built-in WebSocket (EIO=4).
 */
class MiniSocketClient {
  constructor(baseOrigin, token) {
    this.baseOrigin = baseOrigin;
    this.token = token;
    this.ws = null;
    this.events = [];
    this.waiters = [];
    this.connected = false;
  }

  connect(timeoutMs = 8000) {
    const wsUrl = this.baseOrigin.replace(/^http/, 'ws') + '/socket.io/?EIO=4&transport=websocket';
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        reject(new Error('Socket connect timeout'));
      }, timeoutMs);

      this.ws = new WebSocket(wsUrl);

      this.ws.addEventListener('error', (err) => {
        clearTimeout(timer);
        reject(new Error(`WebSocket error: ${err?.message || 'connection failed'}`));
      });

      this.ws.addEventListener('message', (msgEvent) => {
        const raw = typeof msgEvent.data === 'string' ? msgEvent.data : String(msgEvent.data);

        // Engine.IO PING -> respond with PONG
        if (raw === '2') {
          if (this.ws.readyState === WebSocket.OPEN) {
            this.ws.send('3');
          }
          return;
        }

        // Engine.IO OPEN -> send Socket.IO CONNECT packet (40 + auth)
        if (raw.startsWith('0')) {
          const authJson = this.token ? JSON.stringify({ token: this.token }) : '';
          this.ws.send(`40${authJson}`);
          return;
        }

        // Socket.IO CONNECT ACK
        if (raw.startsWith('40')) {
          this.connected = true;
          clearTimeout(timer);
          resolve();
          return;
        }

        // Socket.IO CONNECT_ERROR
        if (raw.startsWith('44')) {
          clearTimeout(timer);
          let errPayload = raw.slice(2);
          try {
            errPayload = JSON.parse(errPayload);
          } catch {}
          reject(new Error(`Socket auth rejected: ${errPayload?.message || errPayload}`));
          return;
        }

        // Socket.IO EVENT packet: 42["eventName", payload]
        if (raw.startsWith('42')) {
          try {
            const parsed = JSON.parse(raw.slice(2));
            if (Array.isArray(parsed) && parsed.length >= 1) {
              const event = String(parsed[0]);
              const payload = parsed.length > 1 ? parsed[1] : null;
              this.events.push({ event, payload });
              this._notifyWaiters();
            }
          } catch {
            // ignore malformed frame
          }
        }
      });

      this.ws.addEventListener('close', () => {
        this.connected = false;
      });
    });
  }

  emit(event, payload) {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) {
      throw new Error(`Cannot emit ${event}: socket is not open`);
    }
    this.ws.send(`42${JSON.stringify([event, payload])}`);
  }

  _notifyWaiters() {
    for (let i = this.waiters.length - 1; i >= 0; i--) {
      const w = this.waiters[i];
      const idx = this.events.findIndex((e) => e.event === w.event && (!w.predicate || w.predicate(e.payload)));
      if (idx !== -1) {
        const [matched] = this.events.splice(idx, 1);
        clearTimeout(w.timer);
        this.waiters.splice(i, 1);
        w.resolve(matched.payload);
      }
    }
  }

  waitForEvent(event, predicate = null, timeoutMs = 30000) {
    const existingIdx = this.events.findIndex((e) => e.event === event && (!predicate || predicate(e.payload)));
    if (existingIdx !== -1) {
      const [matched] = this.events.splice(existingIdx, 1);
      return Promise.resolve(matched.payload);
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const idx = this.waiters.findIndex((w) => w.timer === timer);
        if (idx !== -1) this.waiters.splice(idx, 1);
        reject(new Error(`Timed out waiting for socket event "${event}"`));
      }, timeoutMs);
      this.waiters.push({ event, predicate, resolve, reject, timer });
    });
  }

  close() {
    for (const w of this.waiters) {
      clearTimeout(w.timer);
    }
    this.waiters.length = 0;
    try {
      this.ws?.close();
    } catch {}
  }
}

async function apiJson(baseUrl, method, pathStr, { token, body } = {}) {
  const res = await fetch(`${baseUrl}/api/v1${pathStr}`, {
    method,
    headers: {
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(30000),
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = text;
  }
  return { status: res.status, body: json };
}

async function main() {
  const externalBase = process.env.BASE_URL?.trim();
  let serverProc = null;
  let baseOrigin = externalBase ? externalBase.replace(/\/+$/, '') : '';
  let fanUserId = null;
  let creatorUserId = null;
  let invalidSocket = null;
  let fanSocket = null;
  let creatorSocket = null;

  try {
    if (!baseOrigin) {
      const port = await findFreePort();
      baseOrigin = `http://127.0.0.1:${port}`;
      console.log(`[E2E] Spawning local backend on ${baseOrigin}...`);
      serverProc = spawn(process.execPath, ['dist/server.js'], {
        cwd: BACKEND_ROOT,
        env: {
          ...process.env,
          PORT: String(port),
          NODE_ENV: 'development',
          PRISMA_CONNECTION_LIMIT: '4',
        },
        stdio: ['ignore', 'pipe', 'pipe'],
      });
      serverProc.stdout.resume();
      serverProc.stderr.on('data', (chunk) => {
        const text = chunk.toString().trim();
        if (text) console.error(`[Server stderr] ${text}`);
      });
      await waitForHealth(baseOrigin, 25000);
      console.log('[E2E] Health check UP');
    } else {
      await waitForHealth(baseOrigin, 10000);
      console.log(`[E2E] Connected to existing server ${baseOrigin}`);
    }

    const ts = Date.now();
    const randSuffix = String(ts).slice(-6);

    // 1. Register synthetic Fan & Creator
    const fanReg = await apiJson(baseOrigin, 'POST', '/auth/register', {
      body: {
        email: `e2e_test_${ts}_fan@linkup.local`,
        password: 'TestPassword123!',
        name: `e2e_test_${ts}_Fan`,
        phone: `+919100${randSuffix}`,
      },
    });
    assert.equal(fanReg.status, 201, `Fan register failed: ${JSON.stringify(fanReg.body)}`);
    fanUserId = fanReg.body.user.id;
    const fanToken = fanReg.body.token;

    const creatorReg = await apiJson(baseOrigin, 'POST', '/auth/register', {
      body: {
        email: `e2e_test_${ts}_creator@linkup.local`,
        password: 'TestPassword123!',
        name: `e2e_test_${ts}_Creator`,
        phone: `+919200${randSuffix}`,
      },
    });
    assert.equal(creatorReg.status, 201, `Creator register failed: ${JSON.stringify(creatorReg.body)}`);
    creatorUserId = creatorReg.body.user.id;
    const creatorToken = creatorReg.body.token;

    // Promote synthetic creator in Prisma cleanly
    await prisma.user.update({
      where: { id: creatorUserId },
      data: { role: 'CREATOR', isVerified: true },
    });
    await prisma.userProfile.updateMany({
      where: { userId: { in: [fanUserId, creatorUserId] } },
      data: { isCompleted: true, isPublished: true, age: 23, city: 'Chennai' },
    });
    const creatorRow = await prisma.creator.create({
      data: {
        userId: creatorUserId,
        age: 23,
        profession: 'E2E Tester',
        videoCallPrice: 50,
        voiceCallPrice: 30,
        photoPrice: 100,
        isOnline: false,
        isAvailable: true,
        isActive: true,
        isApproved: true,
        tags: ['Female', 'Lifestyle'],
        languages: ['English'],
      },
    });
    console.log(`[E2E] Created synthetic fan=${fanUserId} creator=${creatorRow.id}`);
    await prisma.$disconnect().catch(() => {});

    // 2. Verify Socket.IO rejects invalid JWT
    invalidSocket = new MiniSocketClient(baseOrigin, 'invalid.jwt.token');
    let rejected = false;
    try {
      await invalidSocket.connect(5000);
    } catch (err) {
      rejected = /auth rejected/i.test(err.message);
    }
    assert.equal(rejected, true, 'Socket.IO must reject invalid JWT token');
    invalidSocket.close();
    console.log('[E2E] Socket.IO invalid JWT rejection verified');

    // 3. Connect Fan & Creator sockets with valid JWTs
    fanSocket = new MiniSocketClient(baseOrigin, fanToken);
    creatorSocket = new MiniSocketClient(baseOrigin, creatorToken);
    await Promise.all([fanSocket.connect(), creatorSocket.connect()]);
    fanSocket.emit('user:join', fanUserId);
    creatorSocket.emit('user:join', creatorUserId);
    console.log('[E2E] Both Fan & Creator sockets connected and authenticated');

    // 4. Credit Fan wallet via non-prod /wallet/recharge & verify wallet:update
    const walletWait = fanSocket.waitForEvent('wallet:update', (p) => p?.balance === 400);
    const [rechargeRes, walletEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', '/wallet/recharge', {
        token: fanToken,
        body: { coins: 300, amountInr: 300 },
      }).then((r) => {
        assert.equal(r.status, 200, `Recharge failed: ${JSON.stringify(r.body)}`);
        assert.equal(r.body.newBalance, 400);
        return r;
      }),
      walletWait,
    ]);
    assert.equal(rechargeRes.status, 200);
    assert.equal(walletEvt.balance, 400);
    console.log('[E2E] Wallet recharge + wallet:update verified');

    // 5. Creator toggle-online -> verify creator:status_change (isOnline: true, isBusy: false)
    const onlineWait = fanSocket.waitForEvent(
      'creator:status_change',
      (p) => p?.creatorId === creatorRow.id && p?.isOnline === true,
    );
    const [toggleRes, onlineEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', '/creators/toggle-online', {
        token: creatorToken,
        body: { isOnline: true },
      }).then((r) => {
        assert.equal(r.status, 200, `toggle-online failed: ${JSON.stringify(r.body)}`);
        return r;
      }),
      onlineWait,
    ]);
    assert.equal(toggleRes.status, 200);
    assert.equal(onlineEvt.isOnline, true);
    assert.equal(onlineEvt.isBusy, false);
    console.log('[E2E] Creator toggle-online + creator:status_change verified');

    // 6a. Fan request-call -> verify requestId returned, then cancel via /cancel and verify call_request:updated (CANCELLED / USER_CANCELLED)
    const reqCancelNewWait = creatorSocket.waitForEvent(
      'call_request:new',
      (p) => p?.creatorId === creatorRow.id && p?.fromUserId === fanUserId,
    );
    const [reqToCancelRes] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/creators/${creatorRow.id}/request-call`, {
        token: fanToken,
        body: { durationMinutes: 3 },
      }).then((r) => {
        assert.equal(r.status, 200, `cancel pre-request failed: ${JSON.stringify(r.body)}`);
        assert.ok(r.body.requestId, 'request-call response must include requestId');
        assert.ok(r.body.expiresAt, 'request-call response must include expiresAt');
        return r;
      }),
      reqCancelNewWait,
    ]);

    const cancelledEvtWait = creatorSocket.waitForEvent(
      'call_request:updated',
      (p) => p?.requestId === reqToCancelRes.body.requestId && p?.status === 'CANCELLED' && p?.reason === 'USER_CANCELLED',
    );
    const [cancelRes, cancelledEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/creators/call-requests/${reqToCancelRes.body.requestId}/cancel`, {
        token: fanToken,
      }).then((r) => {
        assert.equal(r.status, 200, `cancel request failed: ${JSON.stringify(r.body)}`);
        assert.equal(r.body.cancelled, true);
        return r;
      }),
      cancelledEvtWait,
    ]);
    assert.equal(cancelRes.status, 200);
    assert.equal(cancelledEvt.status, 'CANCELLED');
    console.log('[E2E] Fan request-call cancel + call_request:updated (CANCELLED) verified');

    // 6b. Fan request-call (durationMinutes: 3) -> verify requestId, call_request:new & notification:new on Creator socket
    const reqNewWait = creatorSocket.waitForEvent(
      'call_request:new',
      (p) => p?.creatorId === creatorRow.id && p?.fromUserId === fanUserId && p?.id !== reqToCancelRes.body.requestId,
    );
    const notifWait = creatorSocket.waitForEvent(
      'notification:new',
      (p) => p?.type === 'CALL_REQUEST',
    );
    const [reqCallRes, reqEvt, notifEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/creators/${creatorRow.id}/request-call`, {
        token: fanToken,
        body: { durationMinutes: 3 },
      }).then((r) => {
        assert.equal(r.status, 200, `request-call failed: ${JSON.stringify(r.body)}`);
        assert.ok(r.body.requestId, 'request-call response must include requestId');
        return r;
      }),
      reqNewWait,
      notifWait,
    ]);
    assert.equal(reqEvt.durationMinutes, 3);
    assert.equal(notifEvt.type, 'CALL_REQUEST');
    assert.equal(reqCallRes.body.requestId, reqEvt.id);
    const requestId = reqEvt.id;
    assert.ok(requestId, 'call_request:new must include request id');
    console.log('[E2E] Fan request-call + call_request:new + notification:new verified');

    // 7. Creator accept request -> verify call_request:updated (ACCEPTED) & call:incoming, then Fan accepts call -> call:accepted & creator:status_change (isBusy: true)
    const reqUpdatedWait = fanSocket.waitForEvent(
      'call_request:updated',
      (p) => p?.requestId === requestId && p?.status === 'ACCEPTED',
    );
    const [acceptReqRes, reqUpdatedEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/creators/call-requests/${requestId}/accept`, {
        token: creatorToken,
        body: { durationMinutes: 3 },
      }).then((r) => {
        assert.equal(r.status, 200, `accept request failed: ${JSON.stringify(r.body)}`);
        return r;
      }),
      reqUpdatedWait,
    ]);
    assert.ok(acceptReqRes.body.callId);
    assert.ok(acceptReqRes.body.agoraChannel);
    assert.equal(reqUpdatedEvt.callId, acceptReqRes.body.callId);
    const callId = acceptReqRes.body.callId;

    const callAcceptedWait = fanSocket.waitForEvent(
      'call:accepted',
      (p) => p?.callId === callId,
    );
    const busyStatusWait = fanSocket.waitForEvent(
      'creator:status_change',
      (p) => p?.creatorId === creatorRow.id && p?.isBusy === true,
    );
    const callTickWait = fanSocket.waitForEvent(
      'call:tick',
      (p) => p?.callId === callId && p?.billedMinutes === 1,
    );

    const [fanAcceptRes, acceptedEvt, busyEvt, tickEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/calls/${callId}/accept`, {
        token: fanToken,
      }),
      callAcceptedWait,
      busyStatusWait,
      callTickWait,
    ]);
    assert.equal(fanAcceptRes.status, 200, `call accept failed: ${JSON.stringify(fanAcceptRes.body)}`);
    assert.equal(acceptedEvt.agoraChannel, acceptReqRes.body.agoraChannel);
    assert.ok(acceptedEvt.endsAt, 'call:accepted must include endsAt');
    assert.equal(busyEvt.isBusy, true);
    assert.equal(tickEvt.billedMinutes, 1);
    console.log('[E2E] Call accept + call_request:updated + call:accepted + creator:status_change(isBusy) + call:tick verified');

    // 8. Verify GET /calls/history returns the call for BOTH Fan (OUTGOING) and Creator (INCOMING)
    const fanHistoryRes = await apiJson(baseOrigin, 'GET', '/calls/history', { token: fanToken });
    assert.equal(fanHistoryRes.status, 200);
    const fanCall = (fanHistoryRes.body.calls || []).find((c) => c.id === callId);
    assert.ok(fanCall, 'Call missing from Fan history');
    assert.equal(fanCall.direction, 'OUTGOING');

    const creatorHistoryRes = await apiJson(baseOrigin, 'GET', '/calls/history', { token: creatorToken });
    assert.equal(creatorHistoryRes.status, 200);
    const creatorCall = (creatorHistoryRes.body.calls || []).find((c) => c.id === callId);
    assert.ok(creatorCall, 'Call missing from Creator history');
    assert.equal(creatorCall.direction, 'INCOMING');
    console.log('[E2E] /calls/history verified for both Fan (OUTGOING) and Creator (INCOMING)');

    // 9. End call -> verify call:ended dual keys
    const callEndedWait = fanSocket.waitForEvent(
      'call:ended',
      (p) => p?.callId === callId,
    );
    const [endRes, endedEvt] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/calls/${callId}/end`, {
        token: fanToken,
        body: { reason: 'COMPLETED' },
      }),
      callEndedWait,
    ]);
    assert.equal(endRes.status, 200);
    assert.equal(endedEvt.reason, 'COMPLETED');
    assert.equal(endedEvt.endReason, 'COMPLETED');
    assert.equal(typeof endedEvt.durationSecs, 'number');
    assert.equal(endedEvt.durationSeconds, endedEvt.durationSecs);
    console.log('[E2E] Call end + call:ended dual keys verified');

    // 10. Fan rate-creator -> verify Creator.reviewCount updated & creators:refresh emitted
    const refreshWait = fanSocket.waitForEvent(
      'creators:refresh',
      (p) => p?.creatorId === creatorRow.id && p?.action === 'rated',
    );
    const [rateRes] = await Promise.all([
      apiJson(baseOrigin, 'POST', `/calls/${callId}/rate-creator`, {
        token: fanToken,
        body: { rating: 5, comment: 'Awesome E2E test session' },
      }),
      refreshWait,
    ]);
    assert.equal(rateRes.status, 200, `rate-creator failed: ${JSON.stringify(rateRes.body)}`);
    assert.equal(rateRes.body.reviewCount, 1);
    const studioStatsRes = await apiJson(baseOrigin, 'GET', '/creators/studio-stats', { token: creatorToken });
    assert.equal(studioStatsRes.status, 200);
    assert.equal(studioStatsRes.body?.data?.stats?.reviewCount, 1);
    console.log('[E2E] rate-creator + Creator.reviewCount + creators:refresh verified');

    // 11. Verify Like persistence (/interact + /my-interactions) and self-exclusion from /creators
    const likeRes = await apiJson(baseOrigin, 'POST', `/creators/${creatorRow.id}/interact`, {
      token: fanToken,
      body: { userId: fanUserId, action: 'like', active: true },
    });
    assert.equal(likeRes.status, 200);
    assert.equal(likeRes.body?.likesCount, 1);

    const myIntRes = await apiJson(baseOrigin, 'GET', '/creators/my-interactions', { token: fanToken });
    assert.equal(myIntRes.status, 200);
    assert.ok((myIntRes.body?.likedCreatorIds || []).includes(creatorRow.id), 'Liked creator must persist in my-interactions');

    const creatorFeedRes = await apiJson(baseOrigin, 'GET', '/creators', { token: creatorToken });
    assert.equal(creatorFeedRes.status, 200);
    const selfInFeed = (creatorFeedRes.body?.data || []).some((c) => c.id === creatorRow.id);
    assert.equal(selfInFeed, false, 'Creator own profile must not appear in own /creators feed');
    console.log('[E2E] Like persistence + Creator self-exclusion verified');

    // 12. Test POST /notifications/test returns 200
    assert.equal(fanSocket.connected, true, 'fanSocket disconnected before step 11');
    const testNotifWait = fanSocket.waitForEvent('notification:new');
    const [testPushRes] = await Promise.all([
      apiJson(baseOrigin, 'POST', '/notifications/test', { token: fanToken }).then((r) => {
        assert.equal(r.status, 200, `/notifications/test failed: ${JSON.stringify(r)}`);
        assert.equal(r.body?.success, true, `/notifications/test body: ${JSON.stringify(r.body)}`);
        return r;
      }),
      testNotifWait,
    ]);
    assert.equal(testPushRes.status, 200);
    console.log('[E2E] POST /notifications/test + notification:new verified');

    console.log('[E2E] ALL REAL-TIME E2E SMOKE CHECKS PASSED!');
  } finally {
    invalidSocket?.close();
    fanSocket?.close();
    creatorSocket?.close();

    if (serverProc && !serverProc.killed) {
      serverProc.kill('SIGTERM');
      await new Promise((resolve) => {
        const t = setTimeout(() => {
          try {
            serverProc.kill('SIGKILL');
          } catch {}
          resolve();
        }, 3000);
        serverProc.once('exit', () => {
          clearTimeout(t);
          resolve();
        });
      });
    }

    if (fanUserId) {
      await deleteUserPermanently(fanUserId).catch((err) =>
        console.error('[E2E Cleanup] Fan delete error:', err?.message),
      );
    }
    if (creatorUserId) {
      await deleteUserPermanently(creatorUserId).catch((err) =>
        console.error('[E2E Cleanup] Creator delete error:', err?.message),
      );
    }
    await prisma.$disconnect().catch(() => {});
  }
}

main().catch((err) => {
  console.error('[E2E FAILED]', err);
  process.exit(1);
});
