import { prisma } from './prisma.js';

const PHONE_REGEX = /(?:\+?\d[\d\s\-().]{7,}\d)/;
const EMAIL_REGEX = /[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/;
const UPI_REGEX = /\b[a-zA-Z0-9._-]{2,}@(?:upi|ybl|okaxis|okhdfcbank|okicici|oksbi|paytm|ibl|axl|apl|fbl|icici|sbi|hdfcbank|kotak|indus|airtel|jio)\b/i;
const SOCIAL_HANDLE_REGEX = /(?:^|[\s,(])@[a-zA-Z0-9._]{2,30}\b|(?:instagram\.com|instagr\.am|t\.me|telegram\.me|wa\.me|whatsapp\.com|snapchat\.com|facebook\.com|fb\.com|x\.com|twitter\.com)\//i;

export function findOffPlatformContact(text: string): string | null {
  const value = (text || '').trim();
  if (!value) return null;
  if (EMAIL_REGEX.test(value)) return 'Email addresses are not allowed in profile text.';
  if (UPI_REGEX.test(value)) return 'UPI IDs are not allowed in profile text.';
  if (SOCIAL_HANDLE_REGEX.test(value)) return 'Social media handles or external links are not allowed in profile text.';
  if (PHONE_REGEX.test(value)) return 'Phone numbers are not allowed in profile text.';
  return null;
}

export function normalizePhotos(galleryPhotos?: unknown, avatarUrl?: unknown): string[] {
  const list: string[] = [];
  if (Array.isArray(galleryPhotos)) {
    for (const item of galleryPhotos) {
      const clean = String(item || '').trim();
      if (clean && !list.includes(clean)) {
        list.push(clean);
      }
    }
  }
  const avatar = String(avatarUrl || '').trim();
  if (avatar && !list.includes(avatar)) {
    list.unshift(avatar);
  }
  return list.slice(0, 6);
}

export function computeProfileCompleteness(input: {
  photoCount: number;
  bio?: string | null;
  prompts?: unknown;
  interests?: string[] | null;
  work?: string | null;
  education?: string | null;
  lookingFor?: string | null;
  languages?: string[] | null;
  phoneVerified?: boolean;
  photoVerified?: boolean;
}): { completeness: number; hint: string } {
  const photoCount = Math.max(0, Math.min(6, input.photoCount));
  const photosScore = Math.round((photoCount / 6) * 30);

  const bioText = (input.bio || '').trim();
  const bioScore = bioText.length >= 10 ? 15 : bioText.length > 0 ? 8 : 0;

  const promptsArr = Array.isArray(input.prompts)
    ? input.prompts.filter((p: any) => String(p?.question || '').trim() && String(p?.answer || '').trim())
    : [];
  const promptsScore = promptsArr.length >= 2 ? 20 : promptsArr.length === 1 ? 10 : 0;

  const interestsCount = Array.isArray(input.interests) ? input.interests.filter((s) => s.trim().length > 0).length : 0;
  const interestsScore = interestsCount >= 3 ? 10 : interestsCount > 0 ? 5 : 0;

  const hasWork = (input.work || '').trim().length > 0;
  const hasEdu = (input.education || '').trim().length > 0;
  const workEduScore = (hasWork ? 5 : 0) + (hasEdu ? 5 : 0);

  const lookingForScore = (input.lookingFor || '').trim().length > 0 ? 5 : 0;
  const languagesCount = Array.isArray(input.languages) ? input.languages.filter((s) => s.trim().length > 0).length : 0;
  const languagesScore = languagesCount >= 1 ? 5 : 0;
  const verificationScore = input.phoneVerified || input.photoVerified ? 5 : 0;

  const total = Math.min(
    100,
    photosScore +
      bioScore +
      promptsScore +
      interestsScore +
      workEduScore +
      lookingForScore +
      languagesScore +
      verificationScore
  );

  let hint = 'Profile is complete';
  if (photoCount < 6) {
    const missing = 6 - photoCount;
    hint = `Add ${missing} more photo${missing === 1 ? '' : 's'}`;
  } else if (bioScore < 15) {
    hint = 'Add a short bio';
  } else if (promptsArr.length < 2) {
    const missing = 2 - promptsArr.length;
    hint = `Add ${missing} more prompt${missing === 1 ? '' : 's'}`;
  } else if (interestsCount < 3) {
    hint = `Add ${3 - interestsCount} more interests`;
  } else if (!hasWork && !hasEdu) {
    hint = 'Add your work or education';
  } else if (languagesCount === 0) {
    hint = 'Select at least 1 language';
  }

  return { completeness: total, hint };
}

export async function isBlockedBetween(userA: string, userB: string): Promise<boolean> {
  if (!userA || !userB || userA === userB) return false;
  const found = await prisma.block.findFirst({
    where: {
      OR: [
        { blockerId: userA, blockedId: userB },
        { blockerId: userB, blockedId: userA },
      ],
    },
    select: { id: true },
  });
  return Boolean(found);
}

export async function getBlockedUserIds(userId: string): Promise<Set<string>> {
  if (!userId) return new Set();
  const rows = await prisma.block.findMany({
    where: {
      OR: [{ blockerId: userId }, { blockedId: userId }],
    },
    select: { blockerId: true, blockedId: true },
  });
  const set = new Set<string>();
  for (const r of rows) {
    if (r.blockerId !== userId) set.add(r.blockerId);
    if (r.blockedId !== userId) set.add(r.blockedId);
  }
  return set;
}

export async function backfillProfilePublishStatus(): Promise<void> {
  const profiles = await prisma.userProfile.findMany({
    include: { user: { select: { phoneVerified: true, isVerified: true } } },
  });
  for (const p of profiles) {
    const photos = normalizePhotos(p.galleryPhotos, p.avatarUrl);
    const photoCount = photos.length;
    const isPublished = photoCount === 6;
    const phoneVerified = p.phoneVerified || p.user.phoneVerified;
    const photoVerified = p.photoVerified || p.user.isVerified;
    const { completeness } = computeProfileCompleteness({
      photoCount,
      bio: p.bio,
      prompts: p.prompts,
      interests: p.interests,
      work: p.work,
      education: p.education,
      lookingFor: p.lookingFor,
      languages: p.languages,
      phoneVerified,
      photoVerified,
    });
    if (
      p.photoCount !== photoCount ||
      p.isPublished !== isPublished ||
      p.profileCompleteness !== completeness ||
      p.phoneVerified !== phoneVerified
    ) {
      await prisma.userProfile.update({
        where: { id: p.id },
        data: {
          photoCount,
          isPublished,
          profileCompleteness: completeness,
          phoneVerified,
        },
      });
    }
  }
}
