import { prisma } from '../lib/prisma.js';

export class OnboardingConflictError extends Error {
  statusCode: number;
  code: string;
  payload: Record<string, unknown>;

  constructor(statusCode: number, code: string, message: string, payload: Record<string, unknown> = {}) {
    super(message);
    this.statusCode = statusCode;
    this.code = code;
    this.payload = payload;
  }
}

export function normalizeIndianPhone(raw: string): string {
  const cleaned = String(raw || '').replace(/[\s\-()]/g, '').trim();
  let digits = cleaned;
  if (digits.startsWith('+91')) {
    digits = digits.slice(3);
  } else if (digits.startsWith('91') && digits.length === 12) {
    digits = digits.slice(2);
  } else if (digits.startsWith('0') && digits.length === 11) {
    digits = digits.slice(1);
  }

  if (!/^[6-9]\d{9}$/.test(digits)) {
    throw new OnboardingConflictError(
      400,
      'INVALID_PHONE',
      'Phone must be a valid 10-digit Indian mobile number (+91XXXXXXXXXX).',
    );
  }
  return `+91${digits}`;
}

export function maskPhone(phone?: string | null): string {
  const p = String(phone || '');
  if (p.length <= 4) return '****';
  return `${p.slice(0, 3)}******${p.slice(-4)}`;
}

export function maskUpi(upi?: string | null): string {
  const u = String(upi || '');
  const at = u.indexOf('@');
  if (at <= 2) return '***';
  return `${u.slice(0, 2)}***${u.slice(at)}`;
}

export async function recordAdminAuditLog(
  txOrPrisma: any,
  params: {
    adminId?: string | null;
    adminEmail?: string;
    action: string;
    targetUserId?: string | null;
    targetCreatorId?: string | null;
    changes?: Record<string, unknown>;
  },
) {
  return txOrPrisma.adminAuditLog.create({
    data: {
      adminId: params.adminId || null,
      adminEmail: params.adminEmail || 'admin',
      action: params.action,
      targetUserId: params.targetUserId || null,
      targetCreatorId: params.targetCreatorId || null,
      changes: params.changes || {},
    },
  });
}

export interface CreateCreatorInput {
  name: string;
  phone: string;
  email?: string | null;
  upiId: string;
  photoUrl?: string | null;
  bio?: string | null;
  category?: string | null;
  languages?: string[];
  callRate?: number;
  voiceCallRate?: number;
  age?: number;
  isActive?: boolean;
  isFeatured?: boolean;
  adminId?: string | null;
  adminEmail?: string;
}

export async function createCreatorInTransaction(input: CreateCreatorInput) {
  const normalizedPhone = normalizeIndianPhone(input.phone);
  const normalizedEmail = input.email ? input.email.trim().toLowerCase() : null;
  const cleanName = input.name.trim();
  const cleanUpi = input.upiId.trim();
  const cleanBio = (input.bio || 'Official LinkUp Creator ready to connect 1-on-1.').trim();
  const cleanCategory = (input.category || 'Lifestyle & Dating').trim();
  const cleanPhoto = (input.photoUrl || '').trim();
  const videoPrice = input.callRate && input.callRate > 0 ? input.callRate : 50;
  const voicePrice = input.voiceCallRate && input.voiceCallRate > 0 ? input.voiceCallRate : Math.max(10, Math.round(videoPrice * 0.6));
  const languages = input.languages && input.languages.length > 0 ? input.languages : ['English', 'Tamil'];

  // 1. Check for existing user with matching phone or email
  const existingUser = await prisma.user.findFirst({
    where: {
      isDeleted: false,
      OR: [
        { phone: normalizedPhone },
        ...(normalizedEmail ? [{ email: normalizedEmail }] : []),
      ],
    },
    include: { profile: true, creator: true },
  });

  if (existingUser) {
    if (existingUser.role === 'CREATOR' || existingUser.creator) {
      throw new OnboardingConflictError(
        409,
        'ALREADY_CREATOR',
        'A creator account with this phone or email already exists.',
      );
    }

    // Check if there's a pending Become a Creator application for this user
    const pendingApp = await prisma.creatorApplication.findFirst({
      where: { userId: existingUser.id, status: 'PENDING_VERIFICATION' },
      orderBy: { createdAt: 'desc' },
    });

    if (pendingApp) {
      throw new OnboardingConflictError(
        409,
        'PENDING_APPLICATION_EXISTS',
        'This user already has a pending creator application.',
        {
          application: {
            id: pendingApp.id,
            legalName: pendingApp.legalName,
            phone: existingUser.phone,
            profession: pendingApp.profession,
          },
        },
      );
    }

    throw new OnboardingConflictError(
      409,
      'USER_EXISTS_CAN_PROMOTE',
      'A standard user account with this phone or email already exists. Promote them to Creator instead?',
      {
        existingUser: {
          id: existingUser.id,
          name: existingUser.profile?.name || 'LinkUp User',
          phone: existingUser.phone,
          email: existingUser.email,
        },
      },
    );
  }

  return prisma.$transaction(async (tx) => {
    const user = await tx.user.create({
      data: {
        phone: normalizedPhone,
        email: normalizedEmail,
        role: 'CREATOR',
        isVerified: true,
        phoneVerified: true,
        profile: {
          create: {
            name: cleanName,
            bio: cleanBio,
            avatarUrl: cleanPhoto,
            galleryPhotos: cleanPhoto ? [cleanPhoto] : [],
            isCompleted: true,
            isPublished: input.isActive ?? true,
            currentStep: 5,
          },
        },
        wallet: {
          create: {
            balance: 0,
          },
        },
        creator: {
          create: {
            age: input.age || 23,
            profession: cleanCategory,
            payoutUpiId: cleanUpi,
            videoCallPrice: videoPrice,
            voiceCallPrice: voicePrice,
            isActive: input.isActive ?? true,
            isApproved: true,
            isFeatured: input.isFeatured ?? false,
            languages,
            tags: ['Verified', 'Creator'],
            rating: 0,
            reviewCount: 0,
          },
        },
      },
      include: {
        profile: true,
        creator: true,
        wallet: true,
      },
    });

    await recordAdminAuditLog(tx, {
      adminId: input.adminId,
      adminEmail: input.adminEmail,
      action: 'CREATOR_CREATE',
      targetUserId: user.id,
      targetCreatorId: user.creator?.id,
      changes: {
        name: cleanName,
        phone: maskPhone(normalizedPhone),
        upiId: maskUpi(cleanUpi),
        category: cleanCategory,
        videoCallPrice: videoPrice,
        isActive: input.isActive ?? true,
      },
    });

    return user;
  });
}

export interface PromoteCreatorInput {
  userId: string;
  name?: string;
  upiId: string;
  photoUrl?: string | null;
  bio?: string | null;
  category?: string | null;
  languages?: string[];
  callRate?: number;
  voiceCallRate?: number;
  isActive?: boolean;
  adminId?: string | null;
  adminEmail?: string;
}

export async function promoteUserToCreatorInTransaction(input: PromoteCreatorInput) {
  const existing = await prisma.user.findUnique({
    where: { id: input.userId },
    include: { profile: true, creator: true, wallet: true },
  });

  if (!existing || existing.isDeleted) {
    throw new OnboardingConflictError(404, 'USER_NOT_FOUND', 'User not found.');
  }

  if (existing.role === 'CREATOR' || existing.creator) {
    throw new OnboardingConflictError(409, 'ALREADY_CREATOR', 'User is already a Creator.');
  }

  const cleanUpi = input.upiId.trim();
  const cleanCategory = (input.category || 'Lifestyle & Dating').trim();
  const videoPrice = input.callRate && input.callRate > 0 ? input.callRate : 50;
  const voicePrice = input.voiceCallRate && input.voiceCallRate > 0 ? input.voiceCallRate : Math.max(10, Math.round(videoPrice * 0.6));
  const languages = input.languages && input.languages.length > 0 ? input.languages : ['English', 'Tamil'];

  return prisma.$transaction(async (tx) => {
    await tx.user.update({
      where: { id: existing.id },
      data: { role: 'CREATOR', isVerified: true },
    });

    if (!existing.wallet) {
      await tx.wallet.create({
        data: { userId: existing.id, balance: 0 },
      });
    }

    if (input.name || input.bio || input.photoUrl) {
      await tx.userProfile.upsert({
        where: { userId: existing.id },
        update: {
          ...(input.name && { name: input.name.trim() }),
          ...(input.bio && { bio: input.bio.trim() }),
          ...(input.photoUrl && { avatarUrl: input.photoUrl.trim() }),
        },
        create: {
          userId: existing.id,
          name: input.name?.trim() || existing.profile?.name || 'Creator',
          bio: input.bio?.trim() || '',
          avatarUrl: input.photoUrl?.trim() || '',
          isCompleted: true,
          currentStep: 5,
        },
      });
    }

    const creator = await tx.creator.create({
      data: {
        userId: existing.id,
        profession: cleanCategory,
        payoutUpiId: cleanUpi,
        videoCallPrice: videoPrice,
        voiceCallPrice: voicePrice,
        isActive: input.isActive ?? true,
        isApproved: true,
        languages,
        tags: ['Verified', 'Creator'],
        rating: 0,
        reviewCount: 0,
      },
    });

    await tx.creatorApplication.updateMany({
      where: { userId: existing.id, status: 'PENDING_VERIFICATION' },
      data: { status: 'APPROVED', reviewedAt: new Date() },
    });

    await recordAdminAuditLog(tx, {
      adminId: input.adminId,
      adminEmail: input.adminEmail,
      action: 'CREATOR_PROMOTE',
      targetUserId: existing.id,
      targetCreatorId: creator.id,
      changes: {
        upiId: maskUpi(cleanUpi),
        category: cleanCategory,
        videoCallPrice: videoPrice,
        isActive: input.isActive ?? true,
      },
    });

    return tx.user.findUnique({
      where: { id: existing.id },
      include: { profile: true, creator: true, wallet: true },
    });
  });
}

export async function approveCreatorApplicationInTransaction(params: {
  applicationId: string;
  videoCallPrice?: number;
  voiceCallPrice?: number;
  adminId?: string | null;
  adminEmail?: string;
}) {
  const application = await prisma.creatorApplication.findUnique({
    where: { id: params.applicationId },
    include: { user: { include: { wallet: true } } },
  });

  if (!application) {
    throw new OnboardingConflictError(404, 'APPLICATION_NOT_FOUND', 'Creator application not found');
  }

  const finalVideoPrice =
    params.videoCallPrice && params.videoCallPrice > 0
      ? params.videoCallPrice
      : application.videoCallPrice;
  const finalVoicePrice =
    params.voiceCallPrice && params.voiceCallPrice > 0
      ? params.voiceCallPrice
      : application.voiceCallPrice;

  return prisma.$transaction(async (tx) => {
    const updatedApp = await tx.creatorApplication.update({
      where: { id: params.applicationId },
      data: {
        status: 'APPROVED',
        reviewedAt: new Date(),
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
      },
    });

    const creator = await tx.creator.upsert({
      where: { userId: application.userId },
      update: {
        isActive: true,
        isApproved: true,
        profession: application.profession,
        payoutUpiId: application.payoutUpiId,
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
        languages: application.languages,
        tags: application.tags,
        age: application.age,
      },
      create: {
        userId: application.userId,
        isActive: true,
        isApproved: true,
        profession: application.profession,
        payoutUpiId: application.payoutUpiId,
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
        languages: application.languages,
        tags: application.tags,
        age: application.age,
        tier: 'VIP',
        rating: 0,
        reviewCount: 0,
      },
    });

    await tx.user.update({
      where: { id: application.userId },
      data: { role: 'CREATOR', isVerified: true },
    });

    if (!application.user.wallet) {
      await tx.wallet.create({
        data: { userId: application.userId, balance: 0 },
      });
    }

    const userProf = await tx.userProfile.findUnique({ where: { userId: application.userId } });
    const existingGallery = userProf?.galleryPhotos || [];
    const appPhoto = application.photoUrl;
    const finalGallery = existingGallery.length > 0 ? existingGallery : (appPhoto ? [appPhoto] : []);

    await tx.userProfile.updateMany({
      where: { userId: application.userId },
      data: {
        ...(application.legalName && { name: application.legalName }),
        ...(application.photoUrl && { avatarUrl: application.photoUrl }),
        ...(application.bio && { bio: application.bio }),
        galleryPhotos: finalGallery,
      },
    });

    await recordAdminAuditLog(tx, {
      adminId: params.adminId,
      adminEmail: params.adminEmail,
      action: 'CREATOR_APPROVE',
      targetUserId: application.userId,
      targetCreatorId: creator.id,
      changes: {
        applicationId: params.applicationId,
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
      },
    });

    return { creator, application: updatedApp };
  });
}
