import 'dotenv/config';
import express from 'express';
import http from 'http';
import cors from 'cors';
import compression from 'compression';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import dotenv from 'dotenv';
import { Server as SocketIOServer } from 'socket.io';
import { createAdapter } from '@socket.io/redis-adapter';
import { createClient } from 'redis';
import { prisma } from './lib/prisma.js';
import { authRouter } from './routes/auth.routes.js';
import { profileRouter } from './routes/profile.routes.js';
import { creatorRouter } from './routes/creator.routes.js';
import { walletRouter } from './routes/wallet.routes.js';
import { callRouter } from './routes/call.routes.js';
import { adminRouter } from './routes/admin.routes.js';
import { uploadRouter } from './routes/upload.routes.js';
import { configRouter } from './routes/config.routes.js';
import { paymentRouter, razorpayWebhookHandler } from './routes/payment.routes.js';
import { usersRouter } from './routes/users.routes.js';
import { notificationsRouter } from './routes/notifications.routes.js';
import { devicesRouter } from './routes/devices.routes.js';
import jwt from 'jsonwebtoken';
import { JWT_SECRET, clampExistingCreatorRates, ensureDefaultCoinPacks } from './lib/settings.js';
import { backfillProfilePublishStatus } from './lib/profileHelpers.js';
import { assertFirebaseAdminConfigured } from './lib/firebaseAdmin.js';
import { runLikeDigestJob, runNotificationCleanupJob, setNotificationIo } from './services/notification.service.js';
import { callBillingManager } from './services/call-billing.manager.js';

dotenv.config();

const app = express();
app.set('trust proxy', 1);
const server = http.createServer(app);

// WebSockets Server
export const io = new SocketIOServer(server, {
  cors: {
    origin: '*',
    methods: ['GET', 'POST'],
  },
});
app.set('io', io);
setNotificationIo(io);

// Security & Raw Webhook Middleware (must precede express.json)
app.use(helmet());
app.use(cors());
app.use(compression());
app.post('/api/v1/payments/webhook', express.raw({ type: 'application/json' }), razorpayWebhookHandler);

app.use(express.json({ limit: '50mb' }));
app.use(express.urlencoded({ limit: '50mb', extended: true }));

// Rate Limiters on sensitive routes
const sensitiveLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 30,
  standardHeaders: true,
  legacyHeaders: false,
  message: { success: false, error: 'Too many requests. Please try again shortly.' },
});

app.use('/api/v1/auth', sensitiveLimiter);
app.use('/api/v1/payments', sensitiveLimiter);
app.use('/api/v1/creators/withdraw', sensitiveLimiter);
app.use('/api/v1/calls/initiate', sensitiveLimiter);
app.use('/api/v1/users/:id/block', sensitiveLimiter);
app.use('/api/v1/users/:id/report', sensitiveLimiter);
app.use('/api/v1/notifications', sensitiveLimiter);
app.use('/api/v1/devices', sensitiveLimiter);
app.use('/api/v1/creators/:id/request-call', sensitiveLimiter);

// API Routes
app.use('/api/v1/config', configRouter);
app.use('/api/v1/payments', paymentRouter);
app.use('/api/v1/upload', uploadRouter);
app.use('/api/v1/auth', authRouter);
app.use('/api/v1/profile', profileRouter);
app.use('/api/v1/users', usersRouter);
app.use('/api/v1/notifications', notificationsRouter);
app.use('/api/v1/devices', devicesRouter);
app.use('/api/v1/creators', creatorRouter);
app.use('/api/v1/wallet', walletRouter);
app.use('/api/v1/calls', callRouter);
app.use('/api/v1/admin', adminRouter);

// Health Check
app.get('/health', async (_req, res) => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    res.json({
      status: 'UP',
      database: 'Connected to PostgreSQL (linkup_db)',
      timestamp: new Date().toISOString(),
    });
  } catch (error: any) {
    res.status(500).json({
      status: 'ERROR',
      database: 'Failed to connect to PostgreSQL',
      error: error.message,
    });
  }
});

// Basic Root
app.get('/', (_req, res) => {
  res.json({
    app: 'LinkUp Backend API Engine',
    version: '1.0.0',
    documentation: '/docs',
    health: '/health',
    endpoints: [
      '/api/v1/auth',
      '/api/v1/profile',
      '/api/v1/creators',
      '/api/v1/wallet',
      '/api/v1/calls',
      '/api/v1/admin',
    ],
  });
});

async function isCallParticipant(callId: string, userId?: string): Promise<boolean> {
  if (!callId || !userId) return false;
  try {
    const call = await prisma.callSession.findUnique({
      where: { id: callId },
      select: {
        callerId: true,
        payerId: true,
        creator: { select: { userId: true } },
      },
    });
    if (!call) return false;
    return call.callerId === userId || call.payerId === userId || call.creator.userId === userId;
  } catch {
    return false;
  }
}

io.use((socket, next) => {
  const token = (socket.handshake.auth?.token || '').toString().trim();
  if (token) {
    try {
      const decoded: any = jwt.verify(token, JWT_SECRET);
      if (!decoded?.userId) {
        return next(new Error('Invalid socket authentication token'));
      }
      socket.data.userId = String(decoded.userId);
    } catch {
      return next(new Error('Invalid socket authentication token'));
    }
  } else {
    socket.data.userId = '';
  }
  return next();
});

// Sockets Connection Handler
io.on('connection', (socket) => {
  let connectedUserId: string | null = (socket.data.userId as string | undefined) || null;
  if (connectedUserId) {
    socket.join(`user_${connectedUserId}`);
    callBillingManager.cancelDisconnectCheck(connectedUserId);
  }
  console.log(`[Socket Connected]: ${socket.id}`);

  // Join User Private Room
  socket.on('user:join', (userId: string) => {
    const uid = String(userId || '').trim();
    if (!uid) return;
    if (!socket.data.userId || socket.data.userId !== uid) {
      socket.emit('error', { message: 'Unauthorized user:join' });
      return;
    }
    connectedUserId = uid;
    socket.join(`user_${uid}`);
    callBillingManager.cancelDisconnectCheck(uid);
  });

  // Join Call Room (for live call events & billing ticks)
  socket.on('call:join', async (payload: string | { callId: string }) => {
    const callId = typeof payload === 'string' ? payload : payload?.callId;
    if (!callId) return;
    if (!socket.data.userId || !(await isCallParticipant(callId, socket.data.userId))) {
      socket.emit('error', { message: 'Unauthorized call:join' });
      return;
    }
    socket.join(`call_${callId}`);
    socket.join(`call:${callId}`);
  });

  // Call Signaling: Invite
  socket.on('call:invite', (data: { callerId: string; creatorId: string; callType: string; callId: string }) => {
    if (!data?.callId || !socket.data.userId || socket.data.userId !== String(data.callerId || '')) {
      socket.emit('error', { message: 'Unauthorized call:invite' });
      return;
    }
    socket.join(`call_${data.callId}`);
    socket.join(`call:${data.callId}`);
    io.to(`user_${data.creatorId}`).emit('call:incoming', data);
  });

  // Call Signaling: Accept (Single atomic activation path)
  socket.on('call:accept', async (data: { callId: string; callerId?: string }) => {
    if (!data?.callId) return;
    if (!socket.data.userId || !(await isCallParticipant(data.callId, socket.data.userId))) {
      socket.emit('error', { message: 'Unauthorized call:accept' });
      return;
    }
    socket.join(`call_${data.callId}`);
    socket.join(`call:${data.callId}`);
    await callBillingManager.activateCall(data.callId, io);
  });

  // Call Signaling: Reject
  socket.on('call:reject', async (data: { callId: string; callerId?: string; reason?: string }) => {
    if (!data?.callId) return;
    if (!socket.data.userId || !(await isCallParticipant(data.callId, socket.data.userId))) {
      socket.emit('error', { message: 'Unauthorized call:reject' });
      return;
    }
    await callBillingManager.endCall(data.callId, data.reason || 'REJECTED', io);
  });

  // Call Signaling: Hangup / End Call
  socket.on('call:end', async (data: { callId: string; reason?: string }) => {
    if (!data?.callId) return;
    if (!socket.data.userId || !(await isCallParticipant(data.callId, socket.data.userId))) {
      socket.emit('error', { message: 'Unauthorized call:end' });
      return;
    }
    await callBillingManager.endCall(data.callId, data.reason || 'COMPLETED', io);
  });

  socket.on('disconnect', () => {
    if (connectedUserId) {
      callBillingManager.scheduleDisconnectCheck(connectedUserId, io);
    }
  });
});

const PORT = process.env.PORT || 5000;

async function initRedisAdapter() {
  const redisUrl = (process.env.REDIS_URL || '').trim();
  if (!redisUrl) {
    console.log('[SCALE] Single-instance mode (set REDIS_URL to enable multi-instance load balancing).');
    return;
  }
  try {
    const pubClient = createClient({ url: redisUrl });
    const subClient = pubClient.duplicate();
    pubClient.on('error', (err) => console.error('[REDIS PUB ERROR]', err?.message || err));
    subClient.on('error', (err) => console.error('[REDIS SUB ERROR]', err?.message || err));
    await Promise.all([pubClient.connect(), subClient.connect()]);
    io.adapter(createAdapter(pubClient, subClient));
    console.log('[SCALE] Socket.IO Redis adapter enabled for multi-instance load balancing.');
  } catch (err: any) {
    console.error('[SCALE] Redis adapter unavailable, falling back to single-instance adapter:', err?.message || err);
  }
}

server.listen(Number(PORT), '0.0.0.0', async () => {
  console.log(`LinkUp Backend Server running on port ${PORT}`);
  assertFirebaseAdminConfigured();
  await initRedisAdapter();
  try {
    await ensureDefaultCoinPacks();
    await clampExistingCreatorRates();
    await backfillProfilePublishStatus();
    callBillingManager.startReconciliationLoop(io);
    runLikeDigestJob().catch(() => {});
    setInterval(() => {
      runLikeDigestJob().catch(() => {});
    }, 15 * 60 * 1000);
    setInterval(() => {
      runNotificationCleanupJob().catch(() => {});
    }, 24 * 60 * 60 * 1000);
  } catch (err) {
    console.error('[Startup] Init error:', err);
  }
});
