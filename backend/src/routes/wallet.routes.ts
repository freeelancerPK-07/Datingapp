import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { ensureDefaultCoinPacks, requireAuth } from '../lib/settings.js';

export const walletRouter = Router();

/**
 * GET /api/v1/wallet/packages
 */
walletRouter.get('/packages', async (_req, res) => {
  try {
    await ensureDefaultCoinPacks();
    const packs = await prisma.coinPack.findMany({
      where: { isActive: true },
      orderBy: { sortOrder: 'asc' },
    });
    return res.json({ success: true, packages: packs });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/wallet/balance?userId=...
 */
walletRouter.get('/balance', requireAuth, async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;

    const wallet = await prisma.wallet.findUnique({
      where: { userId },
    });

    if (!wallet) {
      return res.status(404).json({ error: 'Wallet not found' });
    }

    return res.json({
      success: true,
      balance: wallet.balance,
      reservedBalance: wallet.reservedBalance,
      isFrozen: wallet.isFrozen,
    });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * POST /api/v1/wallet/recharge
 * Credits coins & records in double-entry ledger (disabled for arbitrary amounts in production; use Razorpay /payments/verify)
 */
walletRouter.post('/recharge', requireAuth, async (req, res) => {
  try {
    if (process.env.NODE_ENV === 'production') {
      return res.status(403).json({
        success: false,
        error: 'Direct recharge is disabled in production. Use Razorpay checkout.',
      });
    }
    const authUserId = (req as any).authUserId as string;
    const { coins, amountInr, paymentId } = req.body;
    const targetUserId = authUserId;
    const coinCount = Number(coins);
    if (!Number.isFinite(coinCount) || coinCount <= 0) {
      return res.status(400).json({ error: 'Valid positive coins amount is required' });
    }

    // Atomic transaction: update wallet balance + create ledger transaction
    const result = await prisma.$transaction(async (tx) => {
      const wallet = await tx.wallet.findUnique({
        where: { userId: targetUserId },
      });

      if (!wallet) {
        throw new Error('Wallet not found');
      }

      if (wallet.isFrozen) {
        throw new Error('Wallet is currently frozen by administration');
      }

      const newBalance = wallet.balance + coinCount;

      // 1. Update wallet
      const updatedWallet = await tx.wallet.update({
        where: { id: wallet.id },
        data: {
          balance: newBalance,
          version: { increment: 1 },
        },
      });

      // 2. Add immutable transaction record
      const transaction = await tx.walletTransaction.create({
        data: {
          walletId: wallet.id,
          userId: targetUserId,
          type: 'PURCHASE',
          coins: coinCount,
          amountInr: amountInr ? Number(amountInr) : null,
          balanceAfter: newBalance,
          status: 'COMPLETED',
          referenceId: paymentId || `PAY-${Date.now()}`,
          description: `Recharged ${coinCount} Coins via UPI`,
        },
      });

      return { updatedWallet, transaction };
    });

    const io = req.app.get('io');
    if (io) {
      io.to(`user_${targetUserId}`).emit('wallet:update', {
        balance: result.updatedWallet.balance,
        delta: coinCount,
        reason: 'RECHARGE',
        transaction: result.transaction,
      });
    }

    return res.json({
      success: true,
      message: 'Coins recharged successfully',
      newBalance: result.updatedWallet.balance,
      transaction: result.transaction,
    });
  } catch (error: any) {
    return res.status(400).json({ error: error.message });
  }
});

/**
 * GET /api/v1/wallet/transactions?userId=...
 */
walletRouter.get('/transactions', requireAuth, async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;

    const wallet = await prisma.wallet.findUnique({
      where: { userId },
    });

    if (!wallet) {
      return res.status(404).json({ error: 'Wallet not found' });
    }

    const transactions = await prisma.walletTransaction.findMany({
      where: { walletId: wallet.id },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });

    return res.json({ success: true, data: transactions });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

