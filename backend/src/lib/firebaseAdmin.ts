import { initializeApp, getApps, cert, type App } from 'firebase-admin/app';
import { getAuth, type DecodedIdToken } from 'firebase-admin/auth';
import { getMessaging } from 'firebase-admin/messaging';

let firebaseApp: App | null = null;

function getFirebaseAdminApp(): App | null {
  if (firebaseApp) return firebaseApp;
  const existing = getApps();
  if (existing.length > 0) {
    firebaseApp = existing[0];
    return firebaseApp;
  }

  try {
    // 1. Prefer full Service Account JSON env var (FIREBASE_SERVICE_ACCOUNT_JSON)
    const rawJson = (process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
    if (rawJson) {
      const parsed = JSON.parse(rawJson);
      if (parsed.private_key && typeof parsed.private_key === 'string') {
        parsed.private_key = parsed.private_key.replace(/\\n/g, '\n');
      }
      firebaseApp = initializeApp({
        credential: cert(parsed),
        projectId: parsed.project_id || 'linkup-b19f5',
      });
      console.log('[FirebaseAdmin] Initialized via FIREBASE_SERVICE_ACCOUNT_JSON');
      return firebaseApp;
    }

    // 2. Fallback to individual env vars
    const clientEmail = (process.env.FIREBASE_CLIENT_EMAIL || '').trim();
    const privateKey = (process.env.FIREBASE_PRIVATE_KEY || '').replace(/\\n/g, '\n').trim();
    const projectId = (process.env.FIREBASE_PROJECT_ID || 'linkup-b19f5').trim();

    if (clientEmail && privateKey) {
      firebaseApp = initializeApp({
        credential: cert({
          projectId,
          clientEmail,
          privateKey,
        }),
        projectId,
      });
      console.log('[FirebaseAdmin] Initialized via FIREBASE_CLIENT_EMAIL / PRIVATE_KEY');
      return firebaseApp;
    }
  } catch (err: any) {
    console.error('[FirebaseAdmin] Initialization failed:', err?.message || err);
  }

  return null;
}

export function isFirebaseAdminConfigured(): boolean {
  return getFirebaseAdminApp() !== null;
}

export function assertFirebaseAdminConfigured(): void {
  const raw = (process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
  if (!raw) {
    console.error('[CRITICAL] FIREBASE_SERVICE_ACCOUNT_JSON is missing! Push notifications will NOT work.');
    return;
  }
  const app = getFirebaseAdminApp();
  if (!app) {
    console.error('[CRITICAL] FIREBASE_SERVICE_ACCOUNT_JSON is invalid or failed to initialize Firebase Admin!');
  }
}

export function getFirebaseMessaging() {
  const app = getFirebaseAdminApp();
  return app ? getMessaging(app) : null;
}

export async function verifyFirebaseIdToken(idToken: string): Promise<DecodedIdToken | null> {
  const app = getFirebaseAdminApp();
  if (!app) return null;
  try {
    return await getAuth(app).verifyIdToken(idToken);
  } catch (err: any) {
    console.warn('[FirebaseAdmin] ID token verification failed:', err?.message);
    return null;
  }
}

export async function deleteFirebaseUser(params: {
  email?: string | null;
  phone?: string | null;
}): Promise<{ deleted: boolean; reason: string }> {
  const app = getFirebaseAdminApp();
  if (!app) {
    return {
      deleted: false,
      reason: 'FIREBASE_SERVICE_ACCOUNT_JSON_NOT_CONFIGURED',
    };
  }

  const auth = getAuth(app);
  let deletedAny = false;

  try {
    if (params.email && params.email.trim().length > 0) {
      const cleanEmail = params.email.trim().toLowerCase();
      if (cleanEmail) {
        try {
          const fbUser = await auth.getUserByEmail(cleanEmail);
          await auth.deleteUser(fbUser.uid);
          console.log(`[FirebaseAdmin] Deleted Firebase Auth user ${fbUser.uid} (${cleanEmail})`);
          deletedAny = true;
        } catch (err: any) {
          if (err?.code !== 'auth/user-not-found') {
            console.error('[FirebaseAdmin] Error deleting by email:', err?.message);
            return { deleted: false, reason: err?.message || 'firebase-delete-error' };
          }
        }
      }
    }

    if (!deletedAny && params.phone) {
      const cleanPhone = params.phone.trim();
      if (cleanPhone.startsWith('+')) {
        try {
          const fbUser = await auth.getUserByPhoneNumber(cleanPhone);
          await auth.deleteUser(fbUser.uid);
          console.log(`[FirebaseAdmin] Deleted Firebase Auth user ${fbUser.uid} (${cleanPhone})`);
          deletedAny = true;
        } catch (err: any) {
          if (err?.code !== 'auth/user-not-found') {
            console.error('[FirebaseAdmin] Error deleting by phone:', err?.message);
          }
        }
      }
    }

    return deletedAny
      ? { deleted: true, reason: 'deleted' }
      : { deleted: false, reason: 'user-not-found-in-firebase' };
  } catch (err: any) {
    console.error('[FirebaseAdmin] Unexpected error:', err?.message);
    return { deleted: false, reason: err?.message || 'unexpected-error' };
  }
}

export async function sendIncomingCallPushNotification(params: {
  fcmToken: string;
  callId: string;
  callerId: string;
  callerName: string;
  callerAvatar?: string;
  callType: string;
  agoraAppId?: string;
  agoraChannel?: string;
  agoraToken?: string;
  ratePerMin?: number;
  isCreatorInvite?: boolean;
}): Promise<{ sent: boolean; reason?: string }> {
  const token = (params.fcmToken || '').trim();
  if (!token) {
    return { sent: false, reason: 'missing-fcm-token' };
  }

  const app = getFirebaseAdminApp();
  if (!app) {
    return { sent: false, reason: 'firebase-admin-not-configured' };
  }

  try {
    await getMessaging(app).send({
      token,
      data: {
        type: params.isCreatorInvite ? 'CREATOR_CALL_INVITE' : 'INCOMING_CALL',
        callId: params.callId,
        callerId: params.callerId,
        callerName: params.callerName,
        callerAvatar: params.callerAvatar || '',
        callType: params.callType,
        agoraAppId: params.agoraAppId || '',
        agoraChannel: params.agoraChannel || '',
        agoraToken: params.agoraToken || '',
        ratePerMin: String(params.ratePerMin ?? 0),
        timestamp: String(Date.now()),
      },
      android: {
        priority: 'high',
        ttl: 30000,
      },
      apns: {
        headers: {
          'apns-priority': '10',
          'apns-push-type': 'alert',
        },
        payload: {
          aps: {
            alert: {
              title: params.isCreatorInvite ? 'Video Call Invite' : 'Incoming Video Call',
              body: `${params.callerName} is calling you on LinkUp`,
            },
            sound: 'default',
            contentAvailable: true,
          },
        },
      },
    });
    return { sent: true };
  } catch (err: any) {
    console.warn('[FirebaseAdmin] FCM push send failed:', err?.message || err);
    return { sent: false, reason: err?.message || 'fcm-send-error' };
  }
}

export async function sendGenericPushNotification(params: {
  fcmToken: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}): Promise<{ sent: boolean; reason?: string }> {
  const token = (params.fcmToken || '').trim();
  if (!token) return { sent: false, reason: 'missing-fcm-token' };

  const app = getFirebaseAdminApp();
  if (!app) return { sent: false, reason: 'firebase-admin-not-configured' };

  try {
    await getMessaging(app).send({
      token,
      notification: {
        title: params.title,
        body: params.body,
      },
      data: params.data || {},
      android: { priority: 'high' },
    });
    return { sent: true };
  } catch (err: any) {
    console.warn('[FirebaseAdmin] Generic FCM send failed:', err?.message || err);
    return { sent: false, reason: err?.message || 'fcm-send-error' };
  }
}
