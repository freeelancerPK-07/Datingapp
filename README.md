# LinkUp — Real-Time 1-on-1 Creator Video Calling & Discovery Platform

**LinkUp** is a full-stack real-time platform for private 1-on-1 HD video calling, creator discovery, live messaging, and a Diamond Coin wallet economy.

Built with **Flutter (Android & Web)**, a **Node.js + Express + TypeScript** backend with **Prisma ORM, PostgreSQL (Supabase), & Socket.IO (with optional Redis adapter)**, and a **React + Vite + Tailwind CSS** Admin Dashboard deployed on Vercel.

---

## Architecture Overview

```text
                      ┌─────────────────────────────────────────┐
                      │             LinkUp Platform             │
                      └────────────────────┬────────────────────┘
                                           │
         ┌─────────────────────────────────┼─────────────────────────────────┐
         │                                 │                                 │
         ▼                                 ▼                                 ▼
┌──────────────────┐             ┌──────────────────┐             ┌──────────────────┐
│  Flutter Client  │             │ Node.js Backend  │             │ Admin Dashboard  │
│  (Android & Web) │◄──REST/WS──►│  (Express + TS)  │◄──REST API──│  (Vite + React)  │
└────────┬─────────┘             └─────────┬────────┘             └──────────────────┘
         │                                 │
         │ P2P WebRTC HD Video             ├──► Prisma ORM ──► PostgreSQL (Supabase)
         ▼                                 ├──► Redis Adapter (optional horizontal scaling)
┌──────────────────┐                       ├──► MSG91 (Mobile OTP)
│ Peer Device / Web│                       └──► Razorpay (Coins & Creator Plans)
└──────────────────┘
```

---

## Features & Recent Updates

### 1. Real-Time WebRTC 1-on-1 Video & Audio Calling
- **P2P HD Video & Audio**: Powered by `flutter_webrtc` with STUN/TURN support and Socket.IO signaling.
- **Exact Duration Auto-Cut**: Supports `3`, `5`, and `10` minute session timers with server-enforced `MAX_DURATION` auto-disconnect.
- **Incoming Call Overlay & Auto-Join**: Fullscreen incoming call UI with ringtone, call-request accept auto-join, and fallback sync so both caller and creator enter `ActiveCallScreen` reliably.
- **Post-Call Flow**: Star/chip review modal routes cleanly back to root `HomeScreen`.
- **Android Call Reliability**: Clean **Call Reliability** card in `NotificationSettingsScreen` (`Reliable Call Ringing` battery exemption + `Auto-Start Settings` for Xiaomi/Oppo/Vivo/Realme).

### 2. Authentication, Onboarding & Legal Compliance
- **MSG91 Mobile OTP + Email/Password + Google Sign-In**: Real Indian SMS OTP via `MSG91_AUTH_KEY` & `MSG91_WIDGET_ID`, plus bcrypt + 7-day JWT auth.
- **Streamlined 5-Step Profile Setup**: Fast user onboarding with `1` profile photo (creators can upload up to `5` photos in `BecomeCreatorScreen`) and permanent PostgreSQL profile persistence.
- **18+ Legal Docs**: Concise 10-point **Terms of Service** and 7-point **Privacy Policy** (`lib/constants/legal_texts.dart`), white legal footer on `WelcomeScreen`, and public web pages (`admin-dashboard/public/terms.html`, `privacy.html`).

### 3. Creator Discovery, Onboarding & Admin-Controlled Pricing
- **Clean Discovery Feed**: Prioritizes **Online Now** creators, Like & Save actions on home cards, and Video Call trigger inside the Creator Profile Sheet.
- **Streamlined Creator Application (`BecomeCreatorScreen`)**: Collects Legal Name, Age (18+), Payout UPI ID, Category, Bio, Languages, and Monthly (`MONTHLY_299`) / Yearly (`YEARLY_2499`) Razorpay subscription checkout.
- **Admin-Controlled Session Pricing**: Creators cannot alter per-minute rates in the app; admins set and update `Video Call Rate` and `Voice Call Rate` from the Admin Dashboard, and changes sync to the app in real time via Socket.IO `creators:refresh`.

### 4. Diamond Coin Wallet & Razorpay Payments
- **Live Razorpay Checkout & Order Polling**: Supports Diamond Coin packs and Creator Subscription payments with automated order status polling.
- **Real-Time Wallet Ledger**: Persistent PostgreSQL `WalletTransaction` history with `This Week`, `This Month`, and `All` filters.
- **Server-Side Billing Engine**: `call-billing.manager.ts` handles per-minute coin deductions and creator earnings credits.

### 5. JWT-Secured Admin Dashboard (`admin-dashboard`)
- **JWT Admin Authentication**: Dedicated Admin Login (`POST /api/v1/admin/login`) guarding all admin endpoints.
- **Creator Verification Queue & Directory**: Displays `PAID` Razorpay verification badges on creator applications, `Approve & Publish Live` (with optional rate override), **`Edit Rates`** modal for live creators, and strict Customers vs. Creators role separation.
- **Operations & Safety**: Payout approvals/rejections, Safety Reports, Broadcast Notifications, Live Calls monitor, and Platform Killswitches.

---

## Tech Stack

| Layer | Technology |
|---|---|
| **Mobile & Web App** | Flutter 3.x, Dart 3.x, `flutter_webrtc`, `socket_io_client`, `razorpay_flutter`, `flutter_secure_storage`, `google_fonts` |
| **Backend API & Signaling** | Node.js 18+, TypeScript, Express.js, Socket.IO, `@socket.io/redis-adapter` (optional), Prisma ORM |
| **Database** | PostgreSQL (Supabase / Local) |
| **OTP & Payments** | MSG91 (Mobile OTP), Razorpay (Orders & Verification) |
| **Admin Dashboard** | React, TypeScript, Vite, Tailwind CSS, Lucide Icons (deployed on Vercel) |

---

## Backend API & Real-Time Reference

### REST API Mounts (`version1/backend/src/server.ts`)
| Route Prefix | Purpose |
|---|---|
| `/api/v1/auth` | MSG91 OTP verify, Email signup/login, Google login, JWT session |
| `/api/v1/profile` | User profile load/save, onboarding persistence |
| `/api/v1/users` | User discovery helpers, block, report |
| `/api/v1/creators` | Creator feed, likes, call requests, applications, withdrawals |
| `/api/v1/wallet` | Coin balance, transaction ledger (`This Week` / `This Month` / `All`) |
| `/api/v1/payments` | Razorpay order creation, verification, order polling (`CREATOR_SUBSCRIPTION`, `COIN_PACK`) |
| `/api/v1/calls` | Call initiation, status, history, duration enforcement, post-call review |
| `/api/v1/notifications` | In-app notifications & notification preferences |
| `/api/v1/devices` | FCM / device token registration |
| `/api/v1/upload` | Image upload handling |
| `/api/v1/config` | Public app/platform configuration |
| `/api/v1/admin` | JWT-protected admin login, KYC approve/reject, `Edit Rates`, payouts, killswitches |

### Socket.IO Events
- **Client → Server:** `user:join`, `call:join`, `call:invite`, `call:accept`, `call:reject`, `call:end`
- **Server → Client:** `creators:refresh`, `creator:status`, `notification:new`, `account:suspended`

### Prisma Database Models (`version1/backend/prisma/schema.prisma`)
- **Users & Profiles:** `User`, `UserProfile`, `OtpRequest`
- **Creators & Discovery:** `Creator`, `CreatorApplication`, `CreatorSubscription`, `CreatorInteraction`, `CreatorLikeEvent`, `CreatorReview`
- **Calls & Chat:** `CallSession`, `CallRequest`, `ChatMessage`
- **Wallet & Payments:** `Wallet`, `WalletTransaction`, `CoinPack`, `Payment`, `WithdrawalRequest`
- **Safety, Admin & Push:** `AdminSetting`, `Block`, `Report`, `UserBehaviorRating`, `DeviceToken`, `NotificationPref`, `Notification`, `PushLog`

---

## Quick Setup & Commands

### 1. Prerequisites
- **Flutter SDK** (`>= 3.19.0`)
- **Node.js** (`>= 18.0.0`)
- **PostgreSQL** (Supabase or local PostgreSQL)

### 2. Backend (`version1/backend`)
```bash
cd version1/backend
npm install
```

Create `version1/backend/.env` with your environment values:
```env
PORT=5000
NODE_ENV=development
DATABASE_URL="postgresql://postgres:YOUR_PASSWORD@localhost:5432/linkup_db?schema=public"
JWT_SECRET="YOUR_JWT_SECRET"
JWT_EXPIRES_IN="7d"
ADMIN_EMAIL="admin@linkup.app"
ADMIN_PASSWORD="YOUR_ADMIN_PASSWORD"
MSG91_AUTH_KEY="YOUR_MSG91_AUTH_KEY"
MSG91_WIDGET_ID="YOUR_MSG91_WIDGET_ID"
RAZORPAY_KEY_ID="YOUR_RAZORPAY_KEY_ID"
RAZORPAY_KEY_SECRET="YOUR_RAZORPAY_KEY_SECRET"
# Optional: enable multi-instance Socket.IO scaling on Render
# REDIS_URL="redis://..."
```

Push schema, build, and run:
```bash
npx prisma db push
npm run build
npm run dev
```

### 3. Flutter App (`version1`)
```bash
cd version1
flutter pub get
flutter analyze --no-pub
flutter test
flutter run -d chrome      # Web
flutter run -d <device_id> # Android
```

#### Build Release Android APK (Reduced Size via Split-per-ABI)
```bash
cd version1
flutter build apk --release --split-per-abi
# Install arm64-v8a build on modern Android devices:
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

### 4. Admin Dashboard (`version1/admin-dashboard`)
```bash
cd version1/admin-dashboard
npm install
npm run build
npm run dev
```

---

## Production Deployment & Scaling
- **Backend (Render):** `linkup-jwzs` with `trust proxy` enabled for rate limiting. To scale beyond 1 instance, attach a managed Redis instance (`REDIS_URL`) and increase instance count in Render; `@socket.io/redis-adapter` activates automatically.
- **Admin Dashboard (Vercel):** Root `vercel.json` builds `admin-dashboard/dist` and serves public legal pages (`/terms.html`, `/privacy.html`). Set `VITE_API_BASE` to the Render backend URL.
- **Custom OTP SMS Branding (India):** Register your **Entity ID**, **Sender ID** (e.g. `LINKUP`), and **Content Template** on a TRAI DLT portal (Jio TrueConnect / Airtel DLT / Vilpower) and link them in MSG91.

---

## Repository Structure

```text
version1/
├── admin-dashboard/            # React + Vite + Tailwind Admin Panel + public legal HTML
│   ├── public/                 # terms.html, privacy.html
│   └── src/                    # App.tsx & dashboard components
├── android/                    # Android native config, ProGuard rules & permissions
├── backend/                    # Node.js + Express + TypeScript + Prisma Backend
│   ├── prisma/                 # schema.prisma & seed.ts
│   └── src/
│       ├── lib/                # Prisma client, settings, Redis/cache helpers
│       ├── routes/             # auth, creator, wallet, call, chat, admin routes
│       ├── services/           # call-billing.manager, SMS/MSG91, Razorpay services
│       └── server.ts           # Express server & Socket.IO signaling
├── lib/
│   ├── constants/              # theme, svg_assets.dart, legal_texts.dart
│   ├── models/                 # Dart models (Creator, Wallet, Profile, Notifications)
│   ├── screens/                # Auth, Onboarding, Home, Video Call, Wallet, Creator, Settings
│   ├── services/               # api_service.dart, app_state.dart, webrtc_service.dart
│   └── widgets/                # Reusable UI components & IncomingCallOverlay
├── test/                       # Flutter widget & state tests
├── pubspec.yaml
└── README.md
```

---

## License
Copyright © 2026 LinkUp. All rights reserved.
