import { Server as SocketIOServer } from 'socket.io';
import { prisma } from '../lib/prisma.js';
import { getAppSettings, logStructured } from '../lib/settings.js';
import { notify } from './notification.service.js';

interface ActiveCallMemory {
  callId: string;
  intervalRef?: NodeJS.Timeout;
}

class CallBillingManager {
  private activeCalls = new Map<string, ActiveCallMemory>();
  private reconciliationTimer?: NodeJS.Timeout;
  private disconnectTimers = new Map<string, NodeJS.Timeout>();
  private lowBalanceNotifiedCalls = new Set<string>();
  private autoCutTimers = new Map<string, NodeJS.Timeout>();

  /**
   * Start 30-second reconciliation job & run immediately on server boot
   * so active calls survive Render restarts.
   */
  startReconciliationLoop(io: SocketIOServer) {
    if (this.reconciliationTimer) clearInterval(this.reconciliationTimer);
    this.reconcileActiveCalls(io).catch((err) =>
      console.error('[Reconcile] Boot error:', err),
    );
    this.reconciliationTimer = setInterval(() => {
      this.reconcileActiveCalls(io).catch((err) =>
        console.error('[Reconcile] Loop error:', err),
      );
    }, 30000);
  }

  private emitToCallAndUsers(
    io: SocketIOServer | undefined,
    callId: string,
    userIds: string[],
    event: string,
    payload: Record<string, unknown>,
  ) {
    if (!io) return;
    io.to(`call_${callId}`).emit(event, payload);
    io.to(`call:${callId}`).emit(event, payload);
    for (const uid of userIds) {
      if (uid) io.to(`user_${uid}`).emit(event, payload);
    }
  }

  /**
   * Compute creator's effective rate (accounting for active Happy Hour).
   */
  async computeEffectiveRate(creatorId: string, callType: 'VIDEO' | 'VOICE'): Promise<number> {
    const [creator, settings] = await Promise.all([
      prisma.creator.findUnique({ where: { id: creatorId } }),
      getAppSettings(),
    ]);
    if (!creator) return settings.minCallRate;
    const baseRate = callType === 'VOICE' ? creator.voiceCallPrice : creator.videoCallPrice;
    const isHappyHour = Boolean(creator.happyHourUntil && creator.happyHourUntil > new Date());
    const effective = isHappyHour
      ? Math.max(1, Math.ceil((baseRate * (100 - settings.happyHourDiscountPercent)) / 100))
      : baseRate;
    return effective;
  }

  /**
   * Single atomic activation path for both HTTP POST /calls/:id/accept and Socket call:accept.
   * Transitions RINGING/INITIATED -> ACTIVE, sets startedAt/endsAt, snapshots rates, and bills minute 1.
   */
  async activateCall(callId: string, io?: SocketIOServer): Promise<{
    activated: boolean;
    error?: string;
    code?: string;
    status: string;
    startedAt: string | null;
    endsAt: string | null;
    serverNow: string;
    remainingSeconds: number;
    ratePerMin: number;
    balance: number;
  }> {
    const settings = await getAppSettings();
    const existing = await prisma.callSession.findUnique({
      where: { id: callId },
      include: { creator: true },
    });

    if (!existing) {
      return {
        activated: false,
        error: 'Call session not found',
        status: 'ENDED',
        startedAt: null,
        endsAt: null,
        serverNow: new Date().toISOString(),
        remainingSeconds: 0,
        ratePerMin: 0,
        balance: 0,
      };
    }

    // Already active or ended: return idempotent current state without starting billing again
    if (existing.status === 'ACTIVE' || existing.status === 'CONNECTED') {
      const now = new Date();
      const wallet = await prisma.wallet.findUnique({
        where: { userId: existing.payerId || existing.callerId },
      });
      const remainingSeconds = existing.endsAt
        ? Math.max(0, Math.floor((existing.endsAt.getTime() - now.getTime()) / 1000))
        : 0;
      return {
        activated: true,
        status: existing.status,
        startedAt: existing.startedAt?.toISOString() ?? null,
        endsAt: existing.endsAt?.toISOString() ?? null,
        serverNow: now.toISOString(),
        remainingSeconds,
        ratePerMin: existing.ratePerMinSnapshot ?? existing.ratePerMin,
        balance: wallet?.balance ?? 0,
      };
    }

    if (['ENDED', 'COMPLETED', 'REJECTED', 'MISSED', 'FAILED'].includes(existing.status)) {
      return {
        activated: false,
        error: `Call already ${existing.status}`,
        status: existing.status,
        startedAt: existing.startedAt?.toISOString() ?? null,
        endsAt: existing.endsAt?.toISOString() ?? null,
        serverNow: new Date().toISOString(),
        remainingSeconds: 0,
        ratePerMin: existing.ratePerMinSnapshot ?? existing.ratePerMin,
        balance: 0,
      };
    }

    // Payer is ALWAYS the fan/user, never the creator
    const payerId = existing.payerId || existing.callerId;
    const effectiveRate = await this.computeEffectiveRate(
      existing.creatorId,
      existing.callType === 'VOICE' ? 'VOICE' : 'VIDEO',
    );

    // Pre-check payer wallet before activating
    const payerWallet = await prisma.wallet.findUnique({ where: { userId: payerId } });
    const isCreatorInitiated =
      existing.agoraChannel.startsWith('invite_') ||
      existing.agoraChannel.startsWith('req_') ||
      existing.initiatedBy === 'CREATOR';
    const requiredForStart = isCreatorInitiated
      ? effectiveRate * settings.minBalanceMinutes
      : effectiveRate;

    if (!payerWallet || payerWallet.isFrozen || settings.isFreezeBalance || payerWallet.balance < requiredForStart) {
      return {
        activated: false,
        error: 'Insufficient coins to join call',
        code: 'INSUFFICIENT_COINS',
        status: existing.status,
        startedAt: null,
        endsAt: null,
        serverNow: new Date().toISOString(),
        remainingSeconds: 0,
        ratePerMin: effectiveRate,
        balance: payerWallet?.balance ?? 0,
      };
    }

    const now = new Date();
    const cappedMins = Math.min(Math.max(existing.durationMinutes || 10, 1), settings.maxCallDurationMinutes);
    const endsAt = new Date(now.getTime() + cappedMins * 60 * 1000);

    // Atomic conditional update: only transitions if still INITIATED or RINGING
    const cond = await prisma.callSession.updateMany({
      where: {
        id: callId,
        status: { in: ['INITIATED', 'RINGING'] },
      },
      data: {
        status: 'ACTIVE',
        startedAt: now,
        endsAt,
        durationMinutes: cappedMins,
        payerId,
        ratePerMin: effectiveRate,
        ratePerMinSnapshot: effectiveRate,
        creatorSharePercentSnapshot: settings.creatorSharePercent,
        commissionPercentSnapshot: settings.commissionPercent,
      },
    });

    if (cond.count === 0) {
      // Lost race: return current state idempotently
      const latest = await prisma.callSession.findUnique({ where: { id: callId } });
      const latestWallet = await prisma.wallet.findUnique({ where: { userId: payerId } });
      const rem = latest?.endsAt
        ? Math.max(0, Math.floor((latest.endsAt.getTime() - Date.now()) / 1000))
        : 0;
      return {
        activated: latest?.status === 'ACTIVE' || latest?.status === 'CONNECTED',
        status: latest?.status ?? 'ENDED',
        startedAt: latest?.startedAt?.toISOString() ?? null,
        endsAt: latest?.endsAt?.toISOString() ?? null,
        serverNow: new Date().toISOString(),
        remainingSeconds: rem,
        ratePerMin: latest?.ratePerMinSnapshot ?? effectiveRate,
        balance: latestWallet?.balance ?? 0,
      };
    }

    await prisma.creator.update({
      where: { id: existing.creatorId },
      data: { isAvailable: false },
    });

    // Bill minute 1 immediately on activation
    const minute1Result = await this.billMinute(callId, 1, io);
    if (!minute1Result.billed && minute1Result.exhausted) {
      await this.endCall(callId, 'BALANCE_EXHAUSTED', io);
      return {
        activated: false,
        error: 'Insufficient coins to start call',
        code: 'INSUFFICIENT_COINS',
        status: 'ENDED',
        startedAt: now.toISOString(),
        endsAt: endsAt.toISOString(),
        serverNow: new Date().toISOString(),
        remainingSeconds: 0,
        ratePerMin: effectiveRate,
        balance: minute1Result.balance,
      };
    }

    this.ensureInMemoryTimer(callId, io);

    const existingAutoCut = this.autoCutTimers.get(callId);
    if (existingAutoCut) clearTimeout(existingAutoCut);
    const msUntilEnd = Math.max(0, endsAt.getTime() - Date.now());
    const autoCutTimer = setTimeout(() => {
      this.autoCutTimers.delete(callId);
      this.endCall(callId, 'MAX_DURATION', io).catch((err) =>
        console.error('[AutoCut] Error ending call:', err),
      );
    }, msUntilEnd);
    this.autoCutTimers.set(callId, autoCutTimer);

    const payload = {
      callId,
      status: 'ACTIVE',
      startedAt: now.toISOString(),
      endsAt: endsAt.toISOString(),
      serverNow: new Date().toISOString(),
      durationMinutes: cappedMins,
      maxDurationMinutes: cappedMins,
      agoraChannel: existing.agoraChannel,
      remainingSeconds: cappedMins * 60,
      ratePerMin: effectiveRate,
      balance: minute1Result.balance,
    };

    this.emitToCallAndUsers(io, callId, [payerId, existing.creator.userId], 'call:accepted', payload);
    this.emitToCallAndUsers(io, callId, [payerId, existing.creator.userId], 'call:connected', payload);
    if (io) {
      io.emit('creator:status_change', {
        creatorId: existing.creatorId,
        isOnline: existing.creator.isOnline,
        isAvailable: false,
        isBusy: existing.creator.isOnline,
      });
    }

    logStructured('CALL', 'CALL_ACTIVATED', {
      callId,
      payerId,
      creatorId: existing.creatorId,
      ratePerMin: effectiveRate,
      durationMinutes: cappedMins,
    });

    return { activated: true, ...payload };
  }

  private ensureInMemoryTimer(callId: string, io?: SocketIOServer) {
    if (this.activeCalls.has(callId)) return;
    const mem: ActiveCallMemory = { callId };
    mem.intervalRef = setInterval(async () => {
      await this.tickCall(callId, io);
    }, 60000);
    this.activeCalls.set(callId, mem);
  }

  private async tickCall(callId: string, io?: SocketIOServer) {
    const call = await prisma.callSession.findUnique({ where: { id: callId } });
    if (!call || (call.status !== 'ACTIVE' && call.status !== 'CONNECTED')) {
      this.clearMemory(callId);
      return;
    }

    const now = new Date();
    if (call.billedMinutes >= call.durationMinutes || (call.endsAt && now >= call.endsAt)) {
      await this.endCall(callId, 'MAX_DURATION', io);
      return;
    }

    const nextMinute = call.billedMinutes + 1;
    const res = await this.billMinute(callId, nextMinute, io);
    if (res.exhausted) {
      await this.endCall(callId, 'BALANCE_EXHAUSTED', io);
    }
  }

  /**
   * Idempotently bill a specific minuteIndex using (refId, type, minuteIndex) unique constraint.
   */
  async billMinute(callId: string, minuteIndex: number, io?: SocketIOServer): Promise<{
    billed: boolean;
    exhausted: boolean;
    maxReached?: boolean;
    balance: number;
  }> {
    try {
      const settings = await getAppSettings();
      const outcome = await prisma.$transaction(async (tx) => {
        const call = await tx.callSession.findUnique({
          where: { id: callId },
          include: { creator: true },
        });
        if (!call || (call.status !== 'ACTIVE' && call.status !== 'CONNECTED')) {
          return {
            billed: false,
            exhausted: false,
            maxReached: false,
            balance: 0,
            payerId: '',
            creatorUserId: '',
            creatorBalance: 0,
            creatorShare: 0,
            rate: 0,
            startedAt: null as Date | null,
            endsAt: null as Date | null,
          };
        }

        const maxAllowedMinutes = Math.min(
          call.durationMinutes || settings.maxCallDurationMinutes,
          settings.maxCallDurationMinutes,
        );
        const now = new Date();
        if (minuteIndex > maxAllowedMinutes || (call.endsAt && now >= call.endsAt)) {
          return {
            billed: false,
            exhausted: false,
            maxReached: true,
            balance: 0,
            payerId: call.payerId || call.callerId,
            creatorUserId: call.creator.userId,
            creatorBalance: 0,
            creatorShare: 0,
            rate: call.ratePerMinSnapshot ?? call.ratePerMin,
            startedAt: call.startedAt,
            endsAt: call.endsAt,
          };
        }

        if (call.billedMinutes >= minuteIndex) {
          const w = await tx.wallet.findUnique({ where: { userId: call.payerId || call.callerId } });
          return {
            billed: true,
            exhausted: false,
            maxReached: false,
            balance: w?.balance ?? 0,
            payerId: call.payerId || call.callerId,
            creatorUserId: call.creator.userId,
            creatorBalance: 0,
            creatorShare: 0,
            rate: call.ratePerMinSnapshot ?? call.ratePerMin,
            startedAt: call.startedAt,
            endsAt: call.endsAt,
          };
        }

        const payerId = call.payerId || call.callerId;
        const rate = call.ratePerMinSnapshot ?? call.ratePerMin;
        const sharePct = call.creatorSharePercentSnapshot ?? 70;
        const wallet = await tx.wallet.findUnique({ where: { userId: payerId } });

        if (!wallet || wallet.isFrozen || wallet.balance < rate) {
          return {
            billed: false,
            exhausted: true,
            maxReached: false,
            balance: wallet?.balance ?? 0,
            payerId,
            creatorUserId: call.creator.userId,
            creatorBalance: 0,
            creatorShare: 0,
            rate,
            startedAt: call.startedAt,
            endsAt: call.endsAt,
          };
        }

        const updatedPayer = await tx.wallet.update({
          where: { id: wallet.id },
          data: { balance: { decrement: rate }, version: { increment: 1 } },
        });

        await tx.walletTransaction.create({
          data: {
            walletId: wallet.id,
            userId: payerId,
            type: 'CALL_DEBIT',
            coins: -rate,
            inrPaise: rate * 100,
            amountInr: rate,
            balanceAfter: updatedPayer.balance,
            status: 'COMPLETED',
            referenceId: callId,
            refId: callId,
            minuteIndex,
            description: `Call minute ${minuteIndex} debit (-${rate} Coins)`,
          },
        });

        const creatorShare = Math.floor((rate * sharePct) / 100);
        const commissionCoins = rate - creatorShare;

        const creatorWallet = await tx.wallet.upsert({
          where: { userId: call.creator.userId },
          update: { balance: { increment: creatorShare }, version: { increment: 1 } },
          create: { userId: call.creator.userId, balance: creatorShare, version: 1 },
        });

        await tx.walletTransaction.create({
          data: {
            walletId: creatorWallet.id,
            userId: call.creator.userId,
            type: 'CREATOR_CREDIT',
            coins: creatorShare,
            inrPaise: creatorShare * 100,
            amountInr: creatorShare,
            balanceAfter: creatorWallet.balance,
            status: 'COMPLETED',
            referenceId: callId,
            refId: callId,
            minuteIndex,
            description: `Call minute ${minuteIndex} earning (+${creatorShare} Coins)`,
          },
        });

        await tx.walletTransaction.create({
          data: {
            walletId: creatorWallet.id,
            userId: call.creator.userId,
            type: 'COMMISSION',
            coins: commissionCoins,
            inrPaise: commissionCoins * 100,
            amountInr: commissionCoins,
            balanceAfter: creatorWallet.balance,
            status: 'COMPLETED',
            referenceId: callId,
            refId: callId,
            minuteIndex,
            description: `Platform commission minute ${minuteIndex} (+${commissionCoins} Coins)`,
          },
        });

        await tx.callSession.update({
          where: { id: callId },
          data: {
            billedMinutes: minuteIndex,
            durationSecs: minuteIndex * 60,
            totalCoins: { increment: rate },
          },
        });

        return {
          billed: true,
          exhausted: false,
          maxReached: false,
          balance: updatedPayer.balance,
          payerId,
          creatorUserId: call.creator.userId,
          creatorBalance: creatorWallet.balance,
          creatorShare,
          rate,
          startedAt: call.startedAt,
          endsAt: call.endsAt,
        };
      }, { maxWait: 10000, timeout: 15000 });

      if (outcome.maxReached) {
        await this.endCall(callId, 'MAX_DURATION', io);
        return { billed: false, exhausted: false, maxReached: true, balance: outcome.balance };
      }

      if (outcome.billed && outcome.payerId) {
        logStructured('CALL', 'MINUTE_BILLED', {
          callId,
          minuteIndex,
          rate: outcome.rate,
          remainingBalance: outcome.balance,
        });

        if (io) {
          io.to(`user_${outcome.payerId}`).emit('wallet:update', {
            balance: outcome.balance,
            delta: -outcome.rate,
            reason: 'CALL_DEBIT',
          });
          io.to(`user_${outcome.creatorUserId}`).emit('wallet:update', {
            balance: outcome.creatorBalance,
            delta: outcome.creatorShare,
            reason: 'CREATOR_EARNING',
            isCreatorEarnings: true,
          });
          const remainingSeconds = outcome.endsAt
            ? Math.max(0, Math.floor((outcome.endsAt.getTime() - Date.now()) / 1000))
            : 0;
          const nextMinuteAt = outcome.startedAt
            ? new Date(outcome.startedAt.getTime() + (minuteIndex + 1) * 60000).toISOString()
            : null;
          this.emitToCallAndUsers(io, callId, [outcome.payerId, outcome.creatorUserId], 'call:tick', {
            callId,
            minuteIndex,
            billedMinutes: minuteIndex,
            elapsedSeconds: minuteIndex * 60,
            remainingSeconds,
            nextMinuteAt,
            coinsDeducted: outcome.rate,
            remainingBalance: outcome.balance,
          });

          if (outcome.balance < outcome.rate) {
            io.to(`user_${outcome.payerId}`).emit('call:low_balance', {
              callId,
              remainingSeconds,
              balance: outcome.balance,
              remainingBalance: outcome.balance,
              ratePerMin: outcome.rate,
              requiredForNextMinute: outcome.rate,
              message: `Less than 1 minute remaining (${outcome.balance} coins left).`,
            });
            if (!this.lowBalanceNotifiedCalls.has(callId)) {
              this.lowBalanceNotifiedCalls.add(callId);
              notify({
                userId: outcome.payerId,
                type: 'LOW_BALANCE',
                title: 'Low coin balance',
                body: `Less than 1 minute remaining (${outcome.balance} coins left). Recharge to continue calling.`,
                channel: 'SOCIAL',
                data: { deepLink: 'wallet', callId },
              }).catch(() => {});
            }
          }
        }
      }

      return { billed: outcome.billed, exhausted: outcome.exhausted, balance: outcome.balance };
    } catch (err: any) {
      // Unique constraint (refId, type, minuteIndex) prevents double billing
      if (err?.code === 'P2002') {
        return { billed: true, exhausted: false, balance: 0 };
      }
      console.error(`[CallBilling] billMinute error for ${callId} m=${minuteIndex}:`, err?.message);
      return { billed: false, exhausted: false, balance: 0 };
    }
  }

  /**
   * Reconcile all ACTIVE/CONNECTED calls against wall-clock elapsed time and expiry.
   */
  async reconcileActiveCalls(io: SocketIOServer) {
    const now = new Date();
    const settings = await getAppSettings();

    // 1. Expire stale INITIATED/RINGING invites past inviteExpirySeconds
    const inviteCutoff = new Date(now.getTime() - settings.inviteExpirySeconds * 1000);
    const expiredInvites = await prisma.callSession.findMany({
      where: {
        status: { in: ['INITIATED', 'RINGING'] },
        createdAt: { lt: inviteCutoff },
      },
      select: { id: true },
    });
    for (const expired of expiredInvites) {
      await this.endCall(expired.id, 'NO_ANSWER', io);
    }

    // 2. Reconcile active calls
    const active = await prisma.callSession.findMany({
      where: { status: { in: ['ACTIVE', 'CONNECTED'] } },
    });

    for (const call of active) {
      if (call.endsAt && now >= call.endsAt) {
        await this.endCall(call.id, 'MAX_DURATION', io);
        continue;
      }

      if (call.startedAt) {
        const elapsedSecs = Math.max(1, Math.floor((now.getTime() - call.startedAt.getTime()) / 1000));
        const expectedMinutes = Math.min(Math.ceil(elapsedSecs / 60), call.durationMinutes);
        for (let m = call.billedMinutes + 1; m <= expectedMinutes; m++) {
          const r = await this.billMinute(call.id, m, io);
          if (r.exhausted) {
            await this.endCall(call.id, 'BALANCE_EXHAUSTED', io);
            break;
          }
        }
      }

      this.ensureInMemoryTimer(call.id, io);
    }
  }

  /**
   * Handle socket disconnect grace period (15s) during active call.
   */
  scheduleDisconnectCheck(userId: string, io: SocketIOServer) {
    this.cancelDisconnectCheck(userId);
    const timer = setTimeout(async () => {
      this.disconnectTimers.delete(userId);
      const activeCalls = await prisma.callSession.findMany({
        where: {
          status: { in: ['ACTIVE', 'CONNECTED'] },
          OR: [
            { callerId: userId },
            { payerId: userId },
            { creator: { userId } },
          ],
        },
      });
      for (const call of activeCalls) {
        await this.endCall(call.id, 'DISCONNECTED', io);
      }
    }, 15000);
    this.disconnectTimers.set(userId, timer);
  }

  cancelDisconnectCheck(userId: string) {
    const existing = this.disconnectTimers.get(userId);
    if (existing) {
      clearTimeout(existing);
      this.disconnectTimers.delete(userId);
    }
  }

  /**
   * Idempotently end an active/ringing call and notify both participants.
   */
  async endCall(callId: string, reason: string = 'COMPLETED', io?: SocketIOServer) {
    this.clearMemory(callId);
    const autoCut = this.autoCutTimers.get(callId);
    if (autoCut) {
      clearTimeout(autoCut);
      this.autoCutTimers.delete(callId);
    }

    const call = await prisma.callSession.findUnique({
      where: { id: callId },
      include: { creator: true },
    });

    if (!call) return;

    if (['ENDED', 'COMPLETED', 'REJECTED', 'MISSED', 'FAILED'].includes(call.status)) {
      return;
    }

    const endedAt = new Date();
    const actualSecs = call.startedAt
      ? Math.max(call.durationSecs, Math.floor((endedAt.getTime() - call.startedAt.getTime()) / 1000))
      : 0;

    const cond = await prisma.callSession.updateMany({
      where: {
        id: callId,
        status: { in: ['INITIATED', 'RINGING', 'ACTIVE', 'CONNECTED'] },
      },
      data: {
        status: 'ENDED',
        endedAt,
        durationSecs: actualSecs,
        endReason: reason,
      },
    });

    if (cond.count === 0) return;

    const updatedCreator = await prisma.creator.update({
      where: { id: call.creatorId },
      data: { isAvailable: true },
    });

    if (io) {
      io.emit('creator:status_change', {
        creatorId: call.creatorId,
        isOnline: updatedCreator.isOnline,
        isAvailable: true,
        isBusy: false,
      });
    }

    logStructured('CALL', 'CALL_ENDED', {
      callId,
      reason,
      billedMinutes: call.billedMinutes,
      durationSecs: actualSecs,
    });

    this.emitToCallAndUsers(
      io,
      callId,
      [call.callerId, call.payerId || '', call.creator.userId],
      'call:ended',
      {
        callId,
        reason,
        endReason: reason,
        endedAt: endedAt.toISOString(),
        billedMinutes: call.billedMinutes,
        billedCoins: call.totalCoins,
        totalCoins: call.totalCoins,
        durationSecs: actualSecs,
        durationSeconds: actualSecs,
      },
    );

    // Send call_cancel & CALL_MISSED pushes for unanswered / cancelled / rejected ringing calls
    const receiverUserId = call.initiatedBy === 'CREATOR' ? call.callerId : call.creator.userId;
    const senderUserId = call.initiatedBy === 'CREATOR' ? call.creator.userId : call.callerId;
    const upperReason = reason.toUpperCase();
    if (['NO_ANSWER', 'CALLER_CANCELLED', 'USER_CANCELLED', 'CALL_TIMEOUT', 'REJECTED', 'CREATOR_DECLINED'].includes(upperReason)) {
      notify({
        userId: receiverUserId,
        type: 'CALL_CANCEL',
        title: 'Call cancelled',
        body: '',
        channel: 'CALL',
        data: { callId, reason: upperReason },
      }).catch(() => {});
    }
    if (['NO_ANSWER', 'CALLER_CANCELLED', 'USER_CANCELLED', 'CALL_TIMEOUT'].includes(upperReason)) {
      const senderProfile = await prisma.userProfile.findUnique({
        where: { userId: senderUserId },
        select: { name: true },
      });
      const senderName = senderProfile?.name || 'LinkUp Member';
      notify({
        userId: receiverUserId,
        type: 'CALL_MISSED',
        title: 'Missed video call',
        body: `You missed a video call from ${senderName}`,
        actorUserId: senderUserId,
        channel: 'SOCIAL',
        data: {
          deepLink: 'missed_call',
          callId,
          callerId: senderUserId,
          callerName: senderName,
          creatorId: call.creatorId,
        },
      }).catch(() => {});
    }
  }

  private clearTimer(callId: string) {
    const active = this.activeCalls.get(callId);
    if (active?.intervalRef) {
      clearInterval(active.intervalRef);
    }
    this.activeCalls.delete(callId);
    const autoCut = this.autoCutTimers.get(callId);
    if (autoCut) {
      clearTimeout(autoCut);
      this.autoCutTimers.delete(callId);
    }
  }

  private clearMemory(callId: string) {
    this.clearTimer(callId);
  }
}

export const callBillingManager = new CallBillingManager();
