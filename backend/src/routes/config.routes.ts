import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { ensureDefaultCoinPacks, getAppSettings } from '../lib/settings.js';

export const configRouter = Router();

/**
 * GET /api/v1/config
 * Public endpoint returning active coin packs sorted by sortOrder
 * plus app economy, call-rate, boost, and happy-hour settings.
 */
configRouter.get('/', async (_req, res) => {
  try {
    await ensureDefaultCoinPacks();
    const [settings, packs] = await Promise.all([
      getAppSettings(),
      prisma.coinPack.findMany({
        where: { isActive: true },
        orderBy: [{ sortOrder: 'asc' }, { priceInr: 'asc' }],
      }),
    ]);

    return res.json({
      success: true,
      packs,
      settings: {
        creatorSharePercent: settings.creatorSharePercent,
        commissionPercent: settings.commissionPercent,
        withdrawRateInrPerCoin: Number(settings.withdrawRateInrPerCoin),
        minWithdrawInr: settings.minWithdrawInr,
        minCallRate: settings.minCallRate,
        maxCallRate: settings.maxCallRate,
        minBalanceMinutes: settings.minBalanceMinutes,
        maxCallDurationMinutes: settings.maxCallDurationMinutes,
        inviteExpirySeconds: settings.inviteExpirySeconds,
        creatorFeeMonthlyInr: settings.creatorFeeMonthlyInr,
        creatorFeeYearlyInr: settings.creatorFeeYearlyInr,
        boostDurationMinutes: settings.boostDurationMinutes,
        boostCooldownHours: settings.boostCooldownHours,
        boostMaxPerDay: settings.boostMaxPerDay,
        boostCostCoins: settings.boostCostCoins,
        happyHourDiscountPercent: settings.happyHourDiscountPercent,
        happyHourDurationMinutes: settings.happyHourDurationMinutes,
        happyHourMaxPerDay: settings.happyHourMaxPerDay,
        callPackages: settings.callPackages,
        isVideoConnectionEnabled: settings.isVideoConnectionEnabled,
        isFreezeBalance: settings.isFreezeBalance,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});
