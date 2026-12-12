interface Msg91Response {
  type?: string;
  message?: string;
}

interface Msg91Result {
  success: boolean;
  requestId?: string;
  accessToken?: string;
  identifier?: string;
  error?: string;
}

const MSG91_BASE_URL = 'https://control.msg91.com/api/v5/widget';

async function msg91Request(
  endpoint: string,
  payload: Record<string, string>
): Promise<Msg91Response> {
  const authKey = process.env.MSG91_AUTH_KEY;
  const widgetId = process.env.MSG91_WIDGET_ID;

  if (!authKey || !widgetId) {
    throw new Error('MSG91 configuration is missing');
  }

  const response = await fetch(`${MSG91_BASE_URL}/${endpoint}`, {
    method: 'POST',
    headers: {
      authkey: authKey,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      widgetId,
      ...payload,
    }),
    signal: AbortSignal.timeout(10000),
  });

  const data = await response.json() as Msg91Response;

  if (!response.ok || data.type?.toLowerCase() !== 'success') {
    console.error('[MSG91 ERROR]', {
      httpStatus: response.status,
      responseType: data.type,
      responseMessage: data.message,
    });

    throw new Error('MSG91 request failed');
  }

  return data;
}

/**
 * Send OTP through MSG91 Widget
 */
export async function sendMsg91Otp(
  phone: string
): Promise<Msg91Result> {
  try {
    const identifier = phone.replace(/\D/g, '');

    if (!identifier) {
      return { success: false, error: 'Invalid phone number' };
    }

    const data = await msg91Request('sendOtpMobile', { identifier });

    if (!data.message) {
      throw new Error('MSG91 did not return a request ID');
    }

    return {
      success: true,
      requestId: data.message,
    };
  } catch (error) {
    console.error('[MSG91 OTP ERROR]', error);

    return {
      success: false,
      error: 'Unable to send OTP. Please try again.',
    };
  }
}

/**
 * Resend OTP through MSG91 Widget
 */
export async function resendMsg91Otp(
  requestId: string
): Promise<Msg91Result> {
  try {
    const data = await msg91Request('retryOtp', {
      reqId: requestId,
    });

    return {
      success: true,
      requestId: data.message || requestId,
    };
  } catch {
    return {
      success: false,
      error: 'Unable to resend OTP. Please try again.',
    };
  }
}

/**
 * Verify OTP through MSG91 Widget
 */
export async function verifyMsg91Otp(
  requestId: string,
  otp: string
): Promise<Msg91Result> {
  try {
    const data = await msg91Request('verifyOtp', {
      reqId: requestId,
      otp,
    });

    if (!data.message) {
      throw new Error('MSG91 did not return an access token');
    }

    return {
      success: true,
      accessToken: data.message,
    };
  } catch {
    return {
      success: false,
      error: 'Invalid or expired OTP.',
    };
  }
}

/**
 * Validate MSG91 access token and obtain verified identifier
 */
export async function verifyMsg91AccessToken(
  accessToken: string
): Promise<Msg91Result> {
  try {
    const authKey = process.env.MSG91_AUTH_KEY;

    if (!authKey) {
      throw new Error('MSG91 configuration is missing');
    }

    const response = await fetch(
      `${MSG91_BASE_URL}/verifyAccessToken`,
      {
        method: 'POST',
        headers: {
          authkey: authKey,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          'access-token': accessToken,
        }),
        signal: AbortSignal.timeout(10000),
      }
    );

    const data = await response.json() as Msg91Response;

    if (!response.ok || data.type?.toLowerCase() !== 'success') {
      throw new Error('Access token validation failed');
    }

    return {
      success: true,
      identifier: data.message,
    };
  } catch {
    return {
      success: false,
      error: 'Phone verification could not be confirmed.',
    };
  }
}
