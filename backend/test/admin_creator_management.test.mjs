import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import express from 'express';
import jwt from 'jsonwebtoken';

import { JWT_SECRET } from '../dist/lib/settings.js';
import { adminRouter } from '../dist/routes/admin.routes.js';
import {
  normalizeIndianPhone,
  maskPhone,
  maskUpi,
  OnboardingConflictError,
} from '../dist/services/creator-onboarding.service.js';

function createAdminTestApp() {
  const app = express();
  app.use(express.json());
  app.use('/api/v1/admin', adminRouter);
  return app;
}

async function requestApp(app, method, path, { headers = {}, body } = {}) {
  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  try {
    const res = await fetch(`${baseUrl}${path}`, {
      method,
      headers: {
        ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        ...headers,
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const data = await res.json().catch(() => ({}));
    return { status: res.status, data };
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('normalizeIndianPhone normalizes 10-digit, 0-prefixed, and +91 numbers to E.164', () => {
  assert.equal(normalizeIndianPhone('9876543210'), '+919876543210');
  assert.equal(normalizeIndianPhone('09876543210'), '+919876543210');
  assert.equal(normalizeIndianPhone('919876543210'), '+919876543210');
  assert.equal(normalizeIndianPhone('+91 98765-43210'), '+919876543210');

  assert.throws(
    () => normalizeIndianPhone('12345'),
    (err) => err instanceof OnboardingConflictError && err.statusCode === 400,
  );
});

test('maskPhone and maskUpi redact sensitive values for audit/logs', () => {
  assert.equal(maskPhone('+919876543210'), '+91******3210');
  assert.equal(maskUpi('ananya@okaxis'), 'an***@okaxis');
});

test('POST /api/v1/admin/creators rejects unauthenticated (401) and non-admin (403)', async () => {
  const app = createAdminTestApp();

  // Unauthenticated when ADMIN_EMAIL is set
  const prevEmail = process.env.ADMIN_EMAIL;
  const prevPass = process.env.ADMIN_PASSWORD;
  process.env.ADMIN_EMAIL = 'admin@linkup.app';
  process.env.ADMIN_PASSWORD = 'test-password';

  try {
    const unauth = await requestApp(app, 'POST', '/api/v1/admin/creators', {
      body: { name: 'Test Creator', phone: '9876543210', upiId: 'test@okaxis' },
    });
    assert.equal(unauth.status, 401);

    const userToken = jwt.sign({ userId: '00000000-0000-0000-0000-000000000001', role: 'USER' }, JWT_SECRET);
    const forbidden = await requestApp(app, 'POST', '/api/v1/admin/creators', {
      headers: { Authorization: `Bearer ${userToken}` },
      body: { name: 'Test Creator', phone: '9876543210', upiId: 'test@okaxis' },
    });
    assert.equal(forbidden.status, 403);
  } finally {
    if (prevEmail === undefined) delete process.env.ADMIN_EMAIL;
    else process.env.ADMIN_EMAIL = prevEmail;
    if (prevPass === undefined) delete process.env.ADMIN_PASSWORD;
    else process.env.ADMIN_PASSWORD = prevPass;
  }
});

test('POST /api/v1/admin/creators returns 400 on invalid name or UPI ID', async () => {
  const app = createAdminTestApp();
  const adminToken = jwt.sign({ email: 'admin@linkup.app', role: 'ADMIN' }, JWT_SECRET);

  const badName = await requestApp(app, 'POST', '/api/v1/admin/creators', {
    headers: { Authorization: `Bearer ${adminToken}` },
    body: { name: 'A', phone: '9876543210', upiId: 'valid@ybl' },
  });
  assert.equal(badName.status, 400);

  const badUpi = await requestApp(app, 'POST', '/api/v1/admin/creators', {
    headers: { Authorization: `Bearer ${adminToken}` },
    body: { name: 'Ananya', phone: '9876543210', upiId: 'invalid-upi' },
  });
  assert.equal(badUpi.status, 400);
});
