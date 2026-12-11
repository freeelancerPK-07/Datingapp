import { Router, type Request, type Response } from 'express';
import crypto from 'crypto';
import type { Server as SocketIOServer } from 'socket.io';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { extractBearerUserId, getAppSettings, logStructured } from '../lib/settings.js';

export const paymentRouter = Router();

const createOrderSchema = z.object({
  userId: z.string().uuid().optional(),
  packId: z.string().uuid().optional(),
  plan: z.enum(['MONTHLY', 'YEARLY']).optional(),
}).refine((d) => Boolean(d.packId) !== Boolean(d.plan), {
  message: 'Provide either packId or plan (MONTHLY | YEARLY), not both.',
});

const verifyPaymentSchema = z.object({
  razorpay_order_id: z.string().min(1),
  razorpay_payment_id: z.string().min(1),
  razorpay_signature: z.string().min(1),
});

async function createRazorpayOrder(amountPaise: number, receipt: string, notes: Record<string, string>) {
  const keyId = (process.env.RAZORPAY_KEY_ID || '').trim();
  const keySecret = (process.env.RAZORPAY_KEY_SECRET || '').trim();

  if (!keyId || !keySecret) {
    throw new Error('RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET must be configured.');
  }

  const authHeader = 'Basic ' + Buffer.from(`${keyId}:${keySecret}`).toString('base64');
  const res = await fetch('https://api.razorpay.com/v1/orders', {
    method: 'POST',
    headers: {
      Authorization: authHeader,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      amount: amountPaise,
      currency: 'INR',
      receipt,
      notes,
    }),
  });

  const data: any = await res.json();
  if (!res.ok || !data?.id) {
    throw new Error(data?.error?.description || 'Failed to create Razorpay order');
  }
  return { orderId: String(data.id), keyId };
}

/**
 * Idempotent settlement for a verified/captured Razorpay payment.
 * Runs inside a single DB transaction. Safe against concurrent verify + webhook calls.
 */
async function settlePaidOrder(razorpayOrderId: string, razorpayPaymentId: string, io?: SocketIOServer) {
  const outcome = await prisma.$transaction(async (tx) => {
    const payment = await tx.payment.findUnique({
      where: { razorpayOrderId },
    });

    if (!payment) {
      return { settled: false, reason: 'ORDER_NOT_FOUND' as const };
    }

    // Already settled idempotently
    if (payment.status === 'PAID') {
      const wallet = await tx.wallet.findUnique({ where: { userId: payment.userId } });
      return {
        settled: true,
        alreadyProcessed: true,
        payment,
        balance: wallet?.balance ?? 0,
      };
    }

    // Check duplicate paymentId across orders
    const existingByPid = await tx.payment.findUnique({
      where: { razorpayPaymentId },
    });
    if (existingByPid && existingByPid.id !== payment.id) {
      return { settled: false, reason: 'DUPLICATE_PAYMENT_ID' as const };
    }

    // Mark Payment as PAID atomically (only if still CREATED)
    const updatedCount = await tx.payment.updateMany({
      where: { id: payment.id, status: 'CREATED' },
      data: { status: 'PAID', razorpayPaymentId },
    });
    if (updatedCount.count === 0) {
      const latest = await tx.payment.findUnique({ where: { id: payment.id } });
      const wallet = await tx.wallet.findUnique({ where: { userId: payment.userId } });
      return { settled: true, alreadyProcessed: true, payment: latest, balance: wallet?.balance ?? 0 };
    }

    if (payment.type === 'COIN_PURCHASE') {
      if (!payment.packId) {
        throw new Error('COIN_PURCHASE payment missing packId');
      }
      const pack = await tx.coinPack.findUnique({ where: { id: payment.packId } });
      if (!pack) {
        throw new Error('Coin pack not found for payment');
      }

      const wallet = await tx.wallet.upsert({
        where: { userId: payment.userId },
        update: { balance: { increment: pack.coins }, version: { increment: 1 } },
        create: { userId: payment.userId, balance: pack.coins, version: 1 },
      });

      await tx.walletTransaction.create({
        data: {
          walletId: wallet.id,
          userId: payment.userId,
          type: 'PURCHASE',
          coins: pack.coins,
          inrPaise: payment.amountPaise,
          amountInr: payment.amountPaise / 100,
          balanceAfter: wallet.balance,
          status: 'COMPLETED',
          referenceId: razorpayPaymentId,
          refId: payment.id,
          minuteIndex: 0,
          description: `Purchased ${pack.name} (${pack.coins} Coins)`,
        },
      });

      logStructured('PAYMENT', 'COIN_PURCHASE_SETTLED', {
        paymentId: payment.id,
        userId: payment.userId,
        coins: pack.coins,
        amountPaise: payment.amountPaise,
        razorpayPaymentId,
      });

      return { settled: true, alreadyProcessed: false, payment, balance: wallet.balance, coinsAdded: pack.coins };
    }

    // CREATOR_SUBSCRIPTION
    const plan = payment.plan === 'YEARLY' ? 'YEARLY' : 'MONTHLY';
    const days = plan === 'YEARLY' ? 365 : 30;
    const creator = await tx.creator.findUnique({ where: { userId: payment.userId } });
    const wallet = await tx.wallet.upsert({
      where: { userId: payment.userId },
      update: {},
      create: { userId: payment.userId, balance: 0 },
    });

    if (creator) {
      const latestSub = await tx.creatorSubscription.findFirst({
        where: { creatorId: creator.id },
        orderBy: { expiresAt: 'desc' },
      });
      const baseDate = latestSub && latestSub.expiresAt > new Date() ? latestSub.expiresAt : new Date();
      const expiresAt = new Date(baseDate.getTime() + days * 24 * 60 * 60 * 1000);

      await tx.creatorSubscription.create({
        data: {
          creatorId: creator.id,
          plan,
          startsAt: baseDate,
          expiresAt,
          paymentId: payment.id,
        },
      });
    }

    await tx.walletTransaction.create({
      data: {
        walletId: wallet.id,
        userId: payment.userId,
        type: 'CREATOR_FEE',
        coins: 0,
        inrPaise: payment.amountPaise,
        amountInr: payment.amountPaise / 100,
        balanceAfter: wallet.balance,
        status: 'COMPLETED',
        referenceId: razorpayPaymentId,
        refId: payment.id,
        minuteIndex: 0,
        description: `Creator Subscription (${plan})`,
      },
    });

    logStructured('PAYMENT', 'CREATOR_SUBSCRIPTION_SETTLED', {
      paymentId: payment.id,
      userId: payment.userId,
      plan,
      amountPaise: payment.amountPaise,
      razorpayPaymentId,
    });

    return { settled: true, alreadyProcessed: false, payment, balance: wallet.balance, coinsAdded: 0 };
  });

  if (io && outcome.settled && !outcome.alreadyProcessed && outcome.payment && (outcome as any).coinsAdded > 0) {
    io.to(`user_${outcome.payment.userId}`).emit('wallet:update', {
      balance: outcome.balance,
      delta: (outcome as any).coinsAdded,
      reason: 'PURCHASE',
    });
  }

  return outcome;
}

/**
 * POST /api/v1/payments/orders
 * Server reads exact INR price from DB (CoinPack or AppSettings) and creates Razorpay Order.
 */
paymentRouter.post('/orders', async (req: Request, res: Response) => {
  try {
    const parsed = createOrderSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid request' });
    }

    const authUserId = extractBearerUserId(req);
    const userId = authUserId || parsed.data.userId;
    if (!userId) {
      return res.status(401).json({ success: false, error: 'Authentication or userId required' });
    }

    let amountPaise = 0;
    let type: 'COIN_PURCHASE' | 'CREATOR_SUBSCRIPTION' = 'COIN_PURCHASE';
    let packId: string | null = null;
    let plan: string | null = null;

    if (parsed.data.packId) {
      const pack = await prisma.coinPack.findUnique({ where: { id: parsed.data.packId } });
      if (!pack || !pack.isActive) {
        return res.status(404).json({ success: false, error: 'Selected coin pack is unavailable' });
      }
      amountPaise = pack.priceInr * 100;
      packId = pack.id;
      type = 'COIN_PURCHASE';
    } else if (parsed.data.plan) {
      const settings = await getAppSettings();
      const feeInr = parsed.data.plan === 'YEARLY' ? settings.creatorFeeYearlyInr : settings.creatorFeeMonthlyInr;
      amountPaise = feeInr * 100;
      plan = parsed.data.plan;
      type = 'CREATOR_SUBSCRIPTION';
    }

    const receipt = `lu_${Date.now()}_${userId.slice(0, 6)}`;
    const { orderId, keyId } = await createRazorpayOrder(amountPaise, receipt, {
      userId,
      type,
      ...(packId ? { packId } : {}),
      ...(plan ? { plan } : {}),
    });

    const payment = await prisma.payment.create({
      data: {
        userId,
        type,
        razorpayOrderId: orderId,
        amountPaise,
        status: 'CREATED',
        packId,
        plan,
      },
    });

    logStructured('PAYMENT', 'ORDER_CREATED', {
      paymentId: payment.id,
      userId,
      type,
      amountPaise,
      razorpayOrderId: orderId,
    });

    return res.json({
      success: true,
      keyId,
      orderId,
      amountPaise,
      currency: 'INR',
      paymentId: payment.id,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/payments/orders/:orderId
 * Return current status of a Razorpay order owned by the authenticated user.
 */
paymentRouter.get('/orders/:orderId', async (req: Request, res: Response) => {
  try {
    const userId = extractBearerUserId(req);
    if (!userId) {
      return res.status(401).json({ success: false, error: 'Authentication required' });
    }

    const orderId = String(req.params.orderId || '').trim();
    if (!orderId) {
      return res.status(404).json({ success: false, error: 'Order not found' });
    }

    const payment = await prisma.payment.findUnique({
      where: { razorpayOrderId: orderId },
    });

    if (!payment || payment.userId !== userId) {
      return res.status(404).json({ success: false, error: 'Order not found' });
    }

    const wallet = await prisma.wallet.findUnique({
      where: { userId },
    });

    return res.json({
      success: true,
      status: payment.status,
      razorpayPaymentId: payment.razorpayPaymentId,
      balance: wallet?.balance ?? 0,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/payments/verify
 * Verify Razorpay Checkout HMAC SHA256 signature and settle idempotently.
 */
paymentRouter.post('/verify', async (req: Request, res: Response) => {
  try {
    const parsed = verifyPaymentSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid verification payload' });
    }

    const keySecret = (process.env.RAZORPAY_KEY_SECRET || '').trim();
    if (!keySecret) {
      return res.status(500).json({ success: false, error: 'RAZORPAY_KEY_SECRET not configured' });
    }

    const { razorpay_order_id, razorpay_payment_id, razorpay_signature } = parsed.data;
    const expectedSig = crypto
      .createHmac('sha256', keySecret)
      .update(`${razorpay_order_id}|${razorpay_payment_id}`)
      .digest('hex');

    if (expectedSig !== razorpay_signature) {
      logStructured('PAYMENT', 'SIGNATURE_MISMATCH', { razorpay_order_id, razorpay_payment_id });
      return res.status(400).json({ success: false, error: 'Invalid payment signature' });
    }

    const result = await settlePaidOrder(razorpay_order_id, razorpay_payment_id, req.app.get('io'));
    if (!result.settled) {
      return res.status(404).json({ success: false, error: result.reason });
    }

    return res.json({
      success: true,
      alreadyProcessed: result.alreadyProcessed,
      balance: result.balance,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Raw-body Razorpay Webhook handler (mounted with express.raw in server.ts).
 */
export async function razorpayWebhookHandler(req: Request, res: Response) {
  try {
    const webhookSecret = (process.env.RAZORPAY_WEBHOOK_SECRET || '').trim();
    if (!webhookSecret) {
      return res.status(500).json({ success: false, error: 'RAZORPAY_WEBHOOK_SECRET not configured' });
    }

    const signature = (req.headers['x-razorpay-signature'] || '').toString();
    const rawBody = req.body as Buffer;
    if (!Buffer.isBuffer(rawBody)) {
      return res.status(400).json({ success: false, error: 'Expected raw body for webhook verification' });
    }

    const expectedSig = crypto
      .createHmac('sha256', webhookSecret)
      .update(rawBody)
      .digest('hex');

    if (expectedSig !== signature) {
      logStructured('PAYMENT', 'WEBHOOK_SIGNATURE_INVALID', {});
      return res.status(400).json({ success: false, error: 'Invalid webhook signature' });
    }

    const event = JSON.parse(rawBody.toString('utf8'));
    const eventName = String(event?.event || '');
    const payEntity = event?.payload?.payment?.entity;
    const refundEntity = event?.payload?.refund?.entity;

    if (eventName === 'payment.captured' && payEntity?.order_id && payEntity?.id) {
      await settlePaidOrder(String(payEntity.order_id), String(payEntity.id), req.app.get('io'));
    } else if (eventName === 'payment.failed' && payEntity?.order_id) {
      await prisma.payment.updateMany({
        where: { razorpayOrderId: String(payEntity.order_id), status: 'CREATED' },
        data: { status: 'FAILED', razorpayPaymentId: payEntity?.id ? String(payEntity.id) : undefined },
      });
      logStructured('PAYMENT', 'PAYMENT_FAILED', { orderId: payEntity.order_id });
    } else if (eventName === 'refund.processed' && refundEntity?.payment_id) {
      await prisma.payment.updateMany({
        where: { razorpayPaymentId: String(refundEntity.payment_id) },
        data: { status: 'REFUNDED' },
      });
      logStructured('PAYMENT', 'PAYMENT_REFUNDED', { paymentId: refundEntity.payment_id });
    }

    return res.json({ received: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
}
