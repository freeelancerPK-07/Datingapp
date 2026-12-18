import { Router } from 'express';
import jwt from 'jsonwebtoken';
import bcrypt from 'bcryptjs';
import { prisma } from '../lib/prisma.js';
import {
  sendMsg91Otp,
  resendMsg91Otp,
  verifyMsg91Otp,
  verifyMsg91AccessToken,
} from '../services/sms.service.js';
import { isFirebaseAdminConfigured, verifyFirebaseIdToken } from '../lib/firebaseAdmin.js';

export const authRouter = Router();

import { JWT_SECRET } from '../lib/settings.js';

/**
 * Send Phone OTP
 * POST /api/v1/auth/phone/send-otp
 */
authRouter.post('/phone/send-otp', async (req, res) => {
  try {
    const { phone } = req.body;
    if (!phone) {
      return res.status(400).json({ success: false, error: 'Phone number is required' });
    }

    const identifier = String(phone).replace(/\D/g, '');
    if (!identifier) {
      return res.status(400).json({ success: false, error: 'Invalid phone number' });
    }

    const smsResult = await sendMsg91Otp(String(phone));

    if (!smsResult.success) {
      return res.status(500).json({ success: false, error: smsResult.error || 'Failed to send OTP' });
    }

    return res.json({
      success: true,
      message: 'OTP sent successfully',
      requestId: smsResult.requestId,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Resend Phone OTP
 * POST /api/v1/auth/phone/resend-otp
 */
authRouter.post('/phone/resend-otp', async (req, res) => {
  try {
    const { requestId } = req.body;
    if (!requestId) {
      return res.status(400).json({ success: false, error: 'Request ID is required' });
    }

    const smsResult = await resendMsg91Otp(String(requestId));

    if (!smsResult.success) {
      return res.status(500).json({ success: false, error: smsResult.error || 'Failed to resend OTP' });
    }

    return res.json({
      success: true,
      message: 'OTP resent successfully',
      requestId: smsResult.requestId,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Verify Phone OTP & Login/Register
 * POST /api/v1/auth/phone/verify-otp
 */
authRouter.post('/phone/verify-otp', async (req, res) => {
  try {
    const { phone, requestId, otp } = req.body;
    if (!phone || !requestId || !otp) {
      return res.status(400).json({ success: false, error: 'Phone, request ID and OTP are required' });
    }

    // Verify OTP through MSG91 Widget
    const otpResult = await verifyMsg91Otp(String(requestId), String(otp));
    if (!otpResult.success || !otpResult.accessToken) {
      return res.status(400).json({ success: false, error: otpResult.error || 'Invalid or expired OTP' });
    }

    // Verify MSG91 access token to get authenticated identifier
    const accessTokenResult = await verifyMsg91AccessToken(otpResult.accessToken);
    if (!accessTokenResult.success || !accessTokenResult.identifier) {
      return res.status(400).json({ success: false, error: accessTokenResult.error || 'Phone verification could not be confirmed' });
    }

    // Compare verified identifier with normalized submitted phone
    const normalizedPhone = String(phone).replace(/\D/g, '');
    const verifiedIdentifier = String(accessTokenResult.identifier).replace(/\D/g, '');

    if (normalizedPhone !== verifiedIdentifier) {
      return res.status(400).json({ success: false, error: 'OTP phone number does not match account phone number' });
    }

    // Check if user exists, if not create user + profile + wallet
    let user = await prisma.user.findUnique({
      where: { phone },
      include: { profile: true, wallet: true },
    });

    let isNewUser = false;

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      isNewUser = true;
      user = await prisma.user.create({
        data: {
          phone,
          isVerified: true,
          profile: {
            create: {
              name: 'LinkUp User',
              isCompleted: false,
              currentStep: 1,
            },
          },
          wallet: {
            create: {
              balance: 0,
            },
          },
        },
        include: { profile: true, wallet: true },
      });
    } else if (!user.isVerified) {
      user = await prisma.user.update({
        where: { id: user.id },
        data: { isVerified: true },
        include: { profile: true, wallet: true },
      });
    }

    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    // Sign JWT
    const token = jwt.sign(
      { userId: user.id, phone: user.phone, role: user.role },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    const isProfileCompleted = user.profile?.isCompleted ?? false;

    return res.json({
      success: true,
      isNewUser,
      isProfileCompleted,
      token,
      user: {
        id: user.id,
        phone: user.phone,
        email: user.email,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Verify MSG91 Widget Access Token & Login/Register
 * POST /api/v1/auth/phone/msg91-login
 */
authRouter.post('/phone/msg91-login', async (req, res) => {
  try {
    const { phone, accessToken, termsAccepted, termsVersion, ageConfirmed } = req.body;
    if (!phone || !accessToken) {
      return res.status(400).json({ success: false, error: 'phone and accessToken are required' });
    }

    const msg91AuthKey = (process.env.MSG91_AUTH_KEY || '').trim();
    if (msg91AuthKey) {
      try {
        const verifyRes = await fetch('https://control.msg91.com/api/v5/widget/verifyAccessToken', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            authkey: msg91AuthKey,
            'access-token': String(accessToken),
          }),
        });
        const verifyData: any = await verifyRes.json();
        if (!verifyRes.ok || verifyData?.type !== 'success') {
          return res.status(401).json({
            success: false,
            error: verifyData?.message || 'MSG91 token verification failed',
          });
        }
      } catch (verifyErr: any) {
        console.warn('[AUTH] MSG91 verifyAccessToken error:', verifyErr?.message);
        return res.status(502).json({
          success: false,
          error: 'Could not verify OTP with MSG91. Please try again.',
        });
      }
    }

    const cleanPhone = String(phone).trim();
    let user = await prisma.user.findUnique({
      where: { phone: cleanPhone },
      include: { profile: true, wallet: true },
    });

    let isNewUser = false;
    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      isNewUser = true;
      user = await prisma.user.create({
        data: {
          phone: cleanPhone,
          isVerified: true,
          phoneVerified: true,
          ...(termsAccepted === true && {
            termsAcceptedAt: new Date(),
            termsVersion: termsVersion ? String(termsVersion) : '2026.1',
          }),
          ...(ageConfirmed === true && { ageConfirmed18Plus: true }),
          profile: {
            create: {
              name: 'LinkUp User',
              isCompleted: false,
              currentStep: 1,
            },
          },
          wallet: {
            create: {
              balance: 0,
            },
          },
        },
        include: { profile: true, wallet: true },
      });
    } else if (!user.phoneVerified) {
      user = await prisma.user.update({
        where: { id: user.id },
        data: { phoneVerified: true, isVerified: true },
        include: { profile: true, wallet: true },
      });
    }

    const token = jwt.sign(
      { userId: user.id, phone: user.phone, role: user.role },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    const isProfileCompleted = user.profile?.isCompleted ?? false;

    return res.json({
      success: true,
      isNewUser,
      isProfileCompleted,
      token,
      user: {
        id: user.id,
        phone: user.phone,
        email: user.email,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Email/Password Registration
 * POST /api/v1/auth/register
 */
authRouter.post('/register', async (req, res) => {
  try {
    const { email, password, name, phone, termsAccepted, termsVersion, ageConfirmed } = req.body;

    if (!email || !password) {
      return res.status(400).json({ success: false, error: 'Email and password are required' });
    }

    if (password.length < 6) {
      return res.status(400).json({ success: false, error: 'Password must be at least 6 characters' });
    }

    const normalizedEmail = email.trim().toLowerCase();

    // Check if email already registered
    const existing = await prisma.user.findFirst({
      where: {
        OR: [
          { email: normalizedEmail },
          ...(phone ? [{ phone: phone.trim() }] : []),
        ],
      },
    });

    if (existing) {
      return res.status(409).json({
        success: false,
        error: 'An account with this email or phone already exists. Please sign in.',
      });
    }

    // Hash password
    const passwordHash = await bcrypt.hash(password, 10);

    // Create user with initial profile and wallet
    const user = await prisma.user.create({
      data: {
        email: normalizedEmail,
        passwordHash,
        phone: phone ? phone.trim() : null,
        isVerified: true,
        ...(termsAccepted === true && {
          termsAcceptedAt: new Date(),
          termsVersion: termsVersion ? String(termsVersion) : '2026.1',
        }),
        ...(ageConfirmed === true && { ageConfirmed18Plus: true }),
        profile: {
          create: {
            name: name ? name.trim() : 'LinkUp User',
            isCompleted: false,
            currentStep: 1,
          },
        },
        wallet: {
          create: {
            balance: 0,
          },
        },
      },
      include: { profile: true, wallet: true },
    });

    const token = jwt.sign(
      { userId: user.id, email: user.email, role: user.role },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    return res.status(201).json({
      success: true,
      isNewUser: true,
      isProfileCompleted: false,
      token,
      user: {
        id: user.id,
        email: user.email,
        phone: user.phone,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    console.error('[AUTH] Register error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Email/Password Login
 * POST /api/v1/auth/login
 */
authRouter.post('/login', async (req, res) => {
  try {
    const { email, password, identifier } = req.body;
    const loginIdentifier = (email || identifier || '').trim().toLowerCase();

    if (!loginIdentifier || !password) {
      return res.status(400).json({ success: false, error: 'Email and password are required' });
    }

    // Find user by email or phone
    const user = await prisma.user.findFirst({
      where: {
        OR: [
          { email: loginIdentifier },
          { phone: loginIdentifier },
        ],
      },
      include: { profile: true, wallet: true },
    });

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      return res.status(401).json({ success: false, error: 'No account found with this email. Please check or sign up.' });
    }

    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    // Verify password (reject passwordless OTP/Google accounts)
    if (!user.passwordHash) {
      return res.status(401).json({
        success: false,
        error: 'This account uses Phone OTP or Google Sign-In. Please sign in with OTP or Google.',
      });
    }
    const match = await bcrypt.compare(password, user.passwordHash);
    if (!match) {
      return res.status(401).json({ success: false, error: 'Incorrect password. Please try again.' });
    }

    // Sign JWT
    const token = jwt.sign(
      { userId: user.id, email: user.email, phone: user.phone, role: user.role },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    const isProfileCompleted = user.profile?.isCompleted ?? false;

    return res.json({
      success: true,
      isNewUser: false,
      isProfileCompleted,
      token,
      user: {
        id: user.id,
        email: user.email,
        phone: user.phone,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    console.error('[AUTH] Login error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Firebase Authenticated User Sync (Google Sign-In / Verified Email)
 * POST /api/v1/auth/firebase-sync
 */
authRouter.post('/firebase-sync', async (req, res) => {
  try {
    const { email, name, avatarUrl, idToken, termsAccepted, termsVersion, ageConfirmed } = req.body;
    let verifiedEmail = email ? String(email).trim().toLowerCase() : '';
    let verifiedName = name ? String(name).trim() : '';
    let verifiedAvatar = avatarUrl ? String(avatarUrl).trim() : '';

    if (isFirebaseAdminConfigured()) {
      if (!idToken) {
        return res.status(401).json({ success: false, error: 'Firebase ID token is required' });
      }
      const decoded = await verifyFirebaseIdToken(String(idToken));
      if (!decoded || !decoded.email) {
        return res.status(401).json({ success: false, error: 'Invalid or expired Firebase ID token' });
      }
      verifiedEmail = decoded.email.trim().toLowerCase();
      if (!verifiedName && decoded.name) verifiedName = String(decoded.name);
      if (!verifiedAvatar && decoded.picture) verifiedAvatar = String(decoded.picture);
    }

    if (!verifiedEmail) {
      return res.status(400).json({ success: false, error: 'Email is required for Firebase sync' });
    }

    // Check if user already exists
    let user = await prisma.user.findFirst({
      where: { email: verifiedEmail },
      include: { profile: true, wallet: true, creator: true },
    });

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended by an administrator.',
      });
    }

    let isNewUser = false;

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      isNewUser = true;
      user = await prisma.user.create({
        data: {
          email: verifiedEmail,
          isVerified: true,
          ...(termsAccepted === true && {
            termsAcceptedAt: new Date(),
            termsVersion: termsVersion ? String(termsVersion) : '2026.1',
          }),
          ...(ageConfirmed === true && { ageConfirmed18Plus: true }),
          profile: {
            create: {
              name: verifiedName || 'LinkUp User',
              avatarUrl: verifiedAvatar || '',
              isCompleted: false,
              currentStep: 1,
            },
          },
          wallet: {
            create: {
              balance: 0,
            },
          },
        },
        include: { profile: true, wallet: true, creator: true },
      });
    }

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      return res.status(500).json({ success: false, error: 'Failed to process user session' });
    }

    // Sign LinkUp JWT
    const token = jwt.sign(
      { userId: user.id, email: user.email, role: user.role },
      JWT_SECRET,
      { expiresIn: '30d' }
    );

    const isProfileCompleted = user.profile?.isCompleted ?? false;

    return res.json({
      success: true,
      isNewUser,
      isProfileCompleted,
      token,
      user: {
        id: user.id,
        email: user.email,
        phone: user.phone,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
        isCreator: !!user.creator,
      },
    });
  } catch (error: any) {
    console.error('[AUTH] Firebase sync error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * Verify Current Session & Profile Status
 * GET /api/v1/auth/me
 */
authRouter.get('/me', async (req, res) => {
  try {
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ success: false, error: 'Authentication required' });
    }

    const token = authHeader.substring(7).trim();
    let userId = '';
    try {
      const decoded = jwt.verify(token, JWT_SECRET) as any;
      if (decoded?.userId) {
        userId = String(decoded.userId);
      }
    } catch (_) {
      return res.status(401).json({ success: false, error: 'Invalid or expired session token' });
    }

    if (!userId) {
      return res.status(401).json({ success: false, error: 'Invalid or expired session token' });
    }

    const user = await prisma.user.findUnique({
      where: { id: userId },
      include: { profile: true, wallet: true, creator: true },
    });

    if (user && !user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Your account has been suspended. Please contact support.',
      });
    }

    if (!user) {
      return res.status(404).json({ success: false, error: 'User session not found' });
    }

    const isProfileCompleted = user.profile?.isCompleted ?? false;

    return res.json({
      success: true,
      isProfileCompleted,
      user: {
        id: user.id,
        email: user.email,
        phone: user.phone,
        role: user.role,
        profile: user.profile,
        wallet: user.wallet,
        isCreator: !!user.creator,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});
