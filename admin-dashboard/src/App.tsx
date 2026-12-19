import React, { useState, useEffect, useMemo } from 'react';
import {
  LayoutDashboard,
  Users,
  Sparkles,
  Coins,
  CreditCard,
  Video,
  Settings,
  ShieldAlert,
  Search,
  RefreshCw,
  Bell,
  CheckCircle2,
  XCircle,
  Eye,
  Plus,
  Trash2,
  Check,
  X,
  ExternalLink,
  Lock,
  Unlock,
  AlertTriangle,
  TrendingUp,
  UserCheck,
  UserX,
  Radio,
  Clock,
  ArrowUpRight,
  ArrowDownRight,
  Filter,
  DollarSign,
  ChevronRight,
  Calendar,
  Phone,
  Mail,
  Award,
  CircleDollarSign,
  Share2,
  LogOut,
} from 'lucide-react';
import { AdminLoginPage } from './components/AdminLoginPage';

const LIVE_BACKEND_URL = ((import.meta as any).env?.VITE_API_URL as string) || 'https://linkup-jwzs.onrender.com';
const API_BASE = `${LIVE_BACKEND_URL}/api/v1`;

// Types
interface OverviewStats {
  totalUsers: number;
  activeToday: number;
  totalCreators: number;
  activeCreators: number;
  inactiveCreators: number;
  liveCreators: number;
  totalDiamondsSold: number;
  totalRevenue: number;
  totalCalls: number;
  completedCalls: number;
  pendingApprovals: number;
}

interface RecentTxn {
  id: string;
  userName: string;
  userEmail: string;
  coins: number;
  amountInr: number;
  type: string;
  status: string;
  createdAt: string;
  description: string;
}

interface RecentCall {
  id: string;
  callerName: string;
  creatorName: string;
  callType: string;
  durationSecs: number;
  durationFormatted: string;
  coins: number;
  status: string;
  createdAt: string;
}

interface UserRecord {
  id: string;
  name: string;
  email: string;
  phone: string;
  avatarUrl: string;
  role: string;
  isActive: boolean;
  isVerified: boolean;
  walletBalance: number;
  createdAt: string;
  city: string;
  isCreator: boolean;
  photoCount?: number;
  isPublished?: boolean;
  profileCompleteness?: number;
}

interface ReportRecord {
  id: string;
  reason: string;
  note: string;
  context: 'PROFILE' | 'CALL';
  callId?: string | null;
  status: 'OPEN' | 'REVIEWED' | 'ACTIONED';
  adminNote?: string | null;
  createdAt: string;
  reporterId: string;
  reporterName: string;
  reportedUserId: string;
  reportedUserName: string;
  reportedUserActive: boolean;
  reportedUserPhotos: string[];
  reportedUserBio: string;
  reportedUserCity: string;
  reportedUserPhotoCount: number;
  reportedUserPublished: boolean;
}

interface PushLogRecord {
  id: string;
  userId: string;
  type: string;
  status: string;
  errorCode?: string | null;
  tokensTried: number;
  tokensRemoved: number;
  createdAt: string;
}

interface CreatorApplication {
  id: string;
  userId: string;
  legalName: string;
  age: number;
  profession: string;
  bio: string;
  photoUrl: string;
  govtIdType: string;
  govtIdFrontUrl: string | null;
  govtIdBackUrl: string | null;
  selfieUrl: string | null;
  socialHandle: string | null;
  payoutUpiId: string;
  videoCallPrice: number;
  voiceCallPrice: number;
  languages: string[];
  tags: string[];
  subscriptionPlan: string;
  subscriptionPaid: boolean;
  payment?: {
    status: string;
    plan: string | null;
    amountInr: number;
    razorpayPaymentId: string | null;
    razorpayOrderId: string | null;
    paidAt: string | null;
  } | null;
  createdAt: string;
  user: {
    email: string | null;
    phone: string | null;
    profile: {
      avatarUrl: string;
      name: string;
    } | null;
  };
}

interface Creator {
  id: string;
  userId: string;
  name: string;
  age: number;
  bio?: string;
  profession: string;
  category?: string;
  upiId?: string;
  photoUrl: string;
  videoCallPrice: number;
  voiceCallPrice: number;
  rating: number;
  reviewCount: number;
  isActive: boolean;
  isApproved: boolean;
  isFeatured: boolean;
  isOnline: boolean;
  languages: string[];
  tags: string[];
  email: string;
  phone: string;
}

interface AdminSettings {
  isFreezeBalance: boolean;
  isVideoConnectionEnabled: boolean;
  paymentUpiId: string;
  creatorSharePercent: number;
  commissionPercent: number;
  withdrawRateInrPerCoin: number;
  minWithdrawInr: number;
  minCallRate: number;
  maxCallRate: number;
  minBalanceMinutes: number;
  maxCallDurationMinutes: number;
  inviteExpirySeconds: number;
  creatorFeeMonthlyInr: number;
  creatorFeeYearlyInr: number;
  boostDurationMinutes: number;
  boostCooldownHours: number;
  boostMaxPerDay: number;
  boostCostCoins: number;
  happyHourDiscountPercent: number;
  happyHourDurationMinutes: number;
  happyHourMaxPerDay: number;
  callPackages?: { minutes: number; coins: number }[];
}

interface CoinPackRecord {
  id: string;
  name: string;
  priceInr: number;
  coins: number;
  bonusLabel: string;
  isActive: boolean;
  showOnHome: boolean;
  sortOrder: number;
}

interface PayoutRecord {
  id: string;
  creatorId: string;
  creatorName: string;
  upiId: string;
  coins: number;
  rateSnapshot: number;
  amountInrPaise: number;
  amountInr: string;
  status: 'PENDING' | 'PAID' | 'REJECTED';
  utr?: string | null;
  rejectReason?: string | null;
  createdAt: string;
  processedAt?: string | null;
}

interface RevenueSummary {
  coinPurchaseTotalPaise: number;
  coinPurchaseCoins: number;
  coinPurchaseCount: number;
  creatorSubscriptionTotalPaise: number;
  creatorSubscriptionCount: number;
  commissionCoins: number;
  commissionCount: number;
  pendingPayoutsPaise: number;
  pendingPayoutsCount: number;
  paidPayoutsPaise: number;
  paidPayoutsCount: number;
  totalCreatorBalancesCoins: number;
}

export default function App() {
  // Navigation State
  const [activeMenu, setActiveMenu] = useState<
    'dashboard' | 'users' | 'creators' | 'wallet' | 'payouts' | 'calls' | 'reports' | 'push-logs' | 'economy' | 'settings'
  >('dashboard');

  // Time Period State for Charts
  const [chartPeriod, setChartPeriod] = useState<'12h' | '24h' | 'Week' | 'Month'>('Week');
  const [dashboardTab, setDashboardTab] = useState<'creators' | 'users' | 'approvals'>('creators');

  // Loading & Connection State
  const [apiConnected, setApiConnected] = useState(false);
  const [loading, setLoading] = useState(false);
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  // Data States
  const [stats, setStats] = useState<OverviewStats>({
    totalUsers: 0,
    activeToday: 0,
    totalCreators: 0,
    activeCreators: 0,
    inactiveCreators: 0,
    liveCreators: 0,
    totalDiamondsSold: 0,
    totalRevenue: 0,
    totalCalls: 0,
    completedCalls: 0,
    pendingApprovals: 0,
  });
  const [recentTxns, setRecentTxns] = useState<RecentTxn[]>([]);
  const [recentCalls, setRecentCalls] = useState<RecentCall[]>([]);
  const [usersList, setUsersList] = useState<UserRecord[]>([]);
  const [pendingApps, setPendingApps] = useState<CreatorApplication[]>([]);
  const [creatorsList, setCreatorsList] = useState<Creator[]>([]);
  const [allTxns, setAllTxns] = useState<any[]>([]);
  const [allCalls, setAllCalls] = useState<any[]>([]);
  const [coinPacks, setCoinPacks] = useState<CoinPackRecord[]>([]);
  const [payouts, setPayouts] = useState<PayoutRecord[]>([]);
  const [payoutFilter, setPayoutFilter] = useState<'ALL' | 'PENDING' | 'PAID' | 'REJECTED'>('ALL');
  const [revenueSummary, setRevenueSummary] = useState<RevenueSummary | null>(null);
  const [revDateFrom, setRevDateFrom] = useState('');
  const [revDateTo, setRevDateTo] = useState('');
  const [reports, setReports] = useState<ReportRecord[]>([]);
  const [reportStatusFilter, setReportStatusFilter] = useState<'ALL' | 'OPEN' | 'REVIEWED' | 'ACTIONED'>('OPEN');
  const [reportReasonFilter, setReportReasonFilter] = useState<string>('ALL');
  const [reportContextFilter, setReportContextFilter] = useState<'ALL' | 'PROFILE' | 'CALL'>('ALL');
  const [selectedReport, setSelectedReport] = useState<ReportRecord | null>(null);
  const [pushLogs, setPushLogs] = useState<PushLogRecord[]>([]);
  const [tokensRemoved24h, setTokensRemoved24h] = useState<number>(0);

  // Coin Pack Modal State
  const [packModalOpen, setPackModalOpen] = useState(false);
  const [editingPack, setEditingPack] = useState<CoinPackRecord | null>(null);
  const [packForm, setPackForm] = useState({
    name: '',
    priceInr: 99,
    coins: 105,
    bonusLabel: '',
    isActive: true,
    showOnHome: true,
    sortOrder: 0,
  });

  // Payout Action Modal State
  const [payingPayout, setPayingPayout] = useState<PayoutRecord | null>(null);
  const [payoutUtr, setPayoutUtr] = useState('');
  const [rejectingPayout, setRejectingPayout] = useState<PayoutRecord | null>(null);
  const [payoutRejectReason, setPayoutRejectReason] = useState('');

  // Settings State
  const [settings, setSettings] = useState<AdminSettings>({
    isFreezeBalance: false,
    isVideoConnectionEnabled: true,
    paymentUpiId: 'XYX12438383@ybl',
    creatorSharePercent: 70,
    commissionPercent: 30,
    withdrawRateInrPerCoin: 1.0,
    minWithdrawInr: 500,
    minCallRate: 10,
    maxCallRate: 100,
    minBalanceMinutes: 2,
    maxCallDurationMinutes: 60,
    inviteExpirySeconds: 120,
    creatorFeeMonthlyInr: 299,
    creatorFeeYearlyInr: 2499,
    boostDurationMinutes: 30,
    boostCooldownHours: 6,
    boostMaxPerDay: 3,
    boostCostCoins: 0,
    happyHourDiscountPercent: 20,
    happyHourDurationMinutes: 60,
    happyHourMaxPerDay: 2,
    callPackages: [
      { minutes: 3, coins: 300 },
      { minutes: 5, coins: 500 },
      { minutes: 10, coins: 1000 },
    ],
  });
  const [settingsDraft, setSettingsDraft] = useState<AdminSettings | null>(null);
  const [upiInput, setUpiInput] = useState('XYX12438383@ybl');

  // Creator Sub-Tabs & Modals
  const [creatorSubTab, setCreatorSubTab] = useState<'pending' | 'directory' | 'add'>('pending');
  const [selectedKycApp, setSelectedKycApp] = useState<CreatorApplication | null>(null);
  const [rejectionReason, setRejectionReason] = useState('');
  const [rejectingAppId, setRejectingAppId] = useState<string | null>(null);

  // Users Filter & Search
  const [userSearchQuery, setUserSearchQuery] = useState('');
  const [userRoleFilter, setUserRoleFilter] = useState('ALL');
  const [deletingUser, setDeletingUser] = useState<{ id: string; name: string } | null>(null);
  const [isDeleting, setIsDeleting] = useState(false);
  const [editingCreatorRates, setEditingCreatorRates] = useState<{
    id: string;
    name: string;
    videoCallPrice: number;
    voiceCallPrice: number;
  } | null>(null);
  const [isSavingRates, setIsSavingRates] = useState(false);

  // Creators Directory Search, Filter, Pagination & Modals
  const [creatorSearchQuery, setCreatorSearchQuery] = useState('');
  const [creatorStatusFilter, setCreatorStatusFilter] = useState<'ALL' | 'ACTIVE' | 'INACTIVE'>('ALL');
  const [creatorPage, setCreatorPage] = useState(1);
  const [isCreatingCreator, setIsCreatingCreator] = useState(false);
  const [isUploadingCreatorPhoto, setIsUploadingCreatorPhoto] = useState(false);
  const [creatorFormError, setCreatorFormError] = useState('');
  const [promoteCandidate, setPromoteCandidate] = useState<{
    id: string;
    name: string;
    phone: string;
    email?: string;
  } | null>(null);
  const [pendingAppCandidate, setPendingAppCandidate] = useState<{
    id: string;
    legalName: string;
    phone: string;
    profession: string;
  } | null>(null);
  const [editingCreator, setEditingCreator] = useState<{
    id: string;
    name: string;
    upiId: string;
    bio: string;
    category: string;
    languages: string[];
    videoCallPrice: number;
    photoUrl: string;
    isActive: boolean;
  } | null>(null);
  const [confirmToggleCreator, setConfirmToggleCreator] = useState<{
    id: string;
    name: string;
    currentActive: boolean;
  } | null>(null);

  // Direct Onboard Form
  const [adminToken, setAdminToken] = useState<string>(() => localStorage.getItem('linkup_admin_jwt') || '');
  const [adminUser, setAdminUser] = useState<{ email: string; name: string; role: string } | null>(() => {
    try {
      const raw = localStorage.getItem('linkup_admin_user');
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  });
  const [adminKey, setAdminKey] = useState<string>(() => sessionStorage.getItem('linkup_admin_key') || '');
  const [adminKeyInput, setAdminKeyInput] = useState('');
  const [authRequired, setAuthRequired] = useState(false);
  const [showKeyModal, setShowKeyModal] = useState(false);
  const [liveSync, setLiveSync] = useState(true);
  const [lastSyncedAt, setLastSyncedAt] = useState<string>('');
  const [broadcastTitle, setBroadcastTitle] = useState('');
  const [broadcastBody, setBroadcastBody] = useState('');
  const [broadcastTarget, setBroadcastTarget] = useState<'ALL' | 'CREATORS' | 'USERS'>('ALL');
  const [isBroadcasting, setIsBroadcasting] = useState(false);
  const [newCreatorForm, setNewCreatorForm] = useState({
    name: '',
    phone: '',
    email: '',
    upiId: '',
    age: 23,
    profession: 'Lifestyle & Dating',
    photoUrl: '',
    videoCallPrice: 50,
    voiceCallPrice: 30,
    bio: 'Official LinkUp Creator ready to connect 1-on-1.',
    languages: ['English', 'Tamil'] as string[],
    isActive: true,
    isFeatured: false,
  });

  const showToast = (msg: string) => {
    setToastMessage(msg);
    setTimeout(() => setToastMessage(null), 4000);
  };

  // Real dynamic weekly activity calculation (from actual calls & transactions)
  const weeklyChartData = useMemo(() => {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const counts = [0, 0, 0, 0, 0, 0, 0];

    recentCalls.forEach((c) => {
      if (c.createdAt) {
        const d = new Date(c.createdAt);
        const dayIdx = (d.getDay() + 6) % 7;
        counts[dayIdx] += 1;
      }
    });

    recentTxns.forEach((t) => {
      if (t.createdAt) {
        const d = new Date(t.createdAt);
        const dayIdx = (d.getDay() + 6) % 7;
        counts[dayIdx] += 1;
      }
    });

    const maxCount = Math.max(...counts, 1);
    const todayIdx = (new Date().getDay() + 6) % 7;

    return days.map((day, idx) => {
      const val = counts[idx];
      const percent = val === 0 ? 8 : Math.max(15, Math.round((val / maxCount) * 100));
      return {
        day,
        height: `${percent}%`,
        val: val > 0 ? `${val}` : '0',
        active: idx === todayIdx,
      };
    });
  }, [recentCalls, recentTxns]);

  // Keyboard accessibility: close open modals on Escape
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setDeletingUser(null);
        setEditingCreatorRates(null);
        setRejectingAppId(null);
        setSelectedKycApp(null);
        setSelectedReport(null);
        setPackModalOpen(false);
        setPayingPayout(null);
        setRejectingPayout(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);

  // ---------------------------------------------------------------------------
  // Data Fetching
  // ---------------------------------------------------------------------------
  const handleLogout = () => {
    localStorage.removeItem('linkup_admin_jwt');
    localStorage.removeItem('linkup_admin_user');
    sessionStorage.removeItem('linkup_admin_key');
    setAdminToken('');
    setAdminUser(null);
    setAdminKey('');
    setApiConnected(false);
  };

  const adminFetch = async (url: string, options: RequestInit = {}) => {
    const token = localStorage.getItem('linkup_admin_jwt') || adminToken;
    const key = sessionStorage.getItem('linkup_admin_key') || adminKey;
    const headers: Record<string, string> = {
      ...(options.headers as Record<string, string> | undefined),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(key ? { 'x-admin-key': key } : {}),
    };
    const res = await fetch(url, { ...options, headers });
    if (res.status === 401) {
      if (token) {
        handleLogout();
      } else {
        setAuthRequired(true);
      }
    }
    return res;
  };

  const handleSaveAdminKey = async (e: React.FormEvent) => {
    e.preventDefault();
    const trimmed = adminKeyInput.trim();
    if (!trimmed) return;
    try {
      const res = await fetch(`${API_BASE}/admin/auth-check`, {
        headers: { 'x-admin-key': trimmed },
      });
      if (res.ok) {
        sessionStorage.setItem('linkup_admin_key', trimmed);
        setAdminKey(trimmed);
        setAuthRequired(false);
        setShowKeyModal(false);
        setAdminKeyInput('');
        showToast('Admin key verified & unlocked');
        loadDashboardData();
      } else {
        showToast('Invalid Admin API Key');
      }
    } catch {
      showToast('Could not verify key (server unreachable)');
    }
  };

  const handleSendBroadcast = async () => {
    if (!broadcastTitle.trim() || !broadcastBody.trim()) {
      showToast('Enter both title and message for the broadcast');
      return;
    }
    setIsBroadcasting(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/broadcast`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: broadcastTitle.trim(),
          body: broadcastBody.trim(),
          target: broadcastTarget,
        }),
      });
      const data = await res.json();
      if (data.success) {
        showToast(data.message || 'Broadcast sent');
        setBroadcastTitle('');
        setBroadcastBody('');
      } else {
        showToast(data.error || 'Failed to send broadcast');
      }
    } catch {
      showToast('Network error sending broadcast');
    } finally {
      setIsBroadcasting(false);
    }
  };

  const loadDashboardData = async () => {
    setLoading(true);
    try {
      const revParams = new URLSearchParams();
      if (revDateFrom) revParams.set('from', revDateFrom);
      if (revDateTo) revParams.set('to', revDateTo);

      const [
        ovRes,
        setRes,
        pendRes,
        crRes,
        uRes,
        txRes,
        clRes,
        pkRes,
        poRes,
        revRes,
        repRes,
        pushRes,
      ] = await Promise.all([
        adminFetch(`${API_BASE}/admin/overview`),
        adminFetch(`${API_BASE}/admin/settings`),
        adminFetch(`${API_BASE}/admin/creators/pending`),
        adminFetch(`${API_BASE}/admin/creators`),
        adminFetch(`${API_BASE}/admin/users?includeCreators=true`),
        adminFetch(`${API_BASE}/admin/transactions`),
        adminFetch(`${API_BASE}/admin/calls`),
        adminFetch(`${API_BASE}/admin/coin-packs`),
        adminFetch(`${API_BASE}/admin/payouts`),
        adminFetch(`${API_BASE}/admin/revenue-summary?${revParams.toString()}`),
        adminFetch(`${API_BASE}/admin/reports`),
        adminFetch(`${API_BASE}/admin/push-logs`),
      ]);

      // 1. Overview Stats & Recent Activity
      if (ovRes.ok) {
        const d = await ovRes.json();
        if (d.data) {
          setStats(d.data.stats || stats);
          setRecentTxns(d.data.recentTransactions || []);
          setRecentCalls(d.data.recentCalls || []);
          setApiConnected(true);
          setAuthRequired(false);
          setLastSyncedAt(new Date().toLocaleTimeString());
        }
      }

      // 2. Settings
      if (setRes.ok) {
        const s = await setRes.json();
        if (s.settings) {
          setSettings(s.settings);
          setSettingsDraft((prev) => prev ?? s.settings);
          setUpiInput(s.settings.paymentUpiId || 'XYX12438383@ybl');
        }
      }

      // 3. Pending Creator Applications
      if (pendRes.ok) {
        const p = await pendRes.json();
        setPendingApps(p.data || []);
      }

      // 4. All Creators
      if (crRes.ok) {
        const c = await crRes.json();
        setCreatorsList(c.data || []);
      }

      // 5. Users List
      if (uRes.ok) {
        const u = await uRes.json();
        setUsersList(u.data || []);
      }

      // 6. Transactions
      if (txRes.ok) {
        const t = await txRes.json();
        setAllTxns(t.data || []);
      }

      // 7. Calls
      if (clRes.ok) {
        const cl = await clRes.json();
        setAllCalls(cl.data || []);
      }

      // 8. Coin Packs
      if (pkRes.ok) {
        const pk = await pkRes.json();
        setCoinPacks(pk.packs || []);
      }

      // 9. Payouts
      if (poRes.ok) {
        const po = await poRes.json();
        setPayouts(po.data || []);
      }

      // 10. Revenue Summary
      if (revRes.ok) {
        const rv = await revRes.json();
        if (rv.summary) setRevenueSummary(rv.summary);
      }

      // 11. Safety Reports
      if (repRes.ok) {
        const rp = await repRes.json();
        setReports(rp.data || []);
      }

      // 12. Push Logs
      if (pushRes.ok) {
        const pl = await pushRes.json();
        setPushLogs(pl.data || []);
        setTokensRemoved24h(pl.tokensRemoved24h ?? 0);
      }
    } catch (e) {
      console.error('Error fetching admin data:', e);
      setApiConnected(false);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (!adminToken) return;
    loadDashboardData();
    if (!liveSync) return;
    const interval = setInterval(() => {
      if (document.visibilityState === 'visible') {
        loadDashboardData();
      }
    }, 8000);
    return () => clearInterval(interval);
  }, [liveSync, adminKey, adminToken, revDateFrom, revDateTo]);

  // ---------------------------------------------------------------------------
  // Action Handlers
  // ---------------------------------------------------------------------------
  const handleUpdateSettings = async (updates: Partial<AdminSettings>) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/settings`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(updates),
      });
      const data = await res.json();
      if (data.success) {
        setSettings(data.settings);
        setSettingsDraft(data.settings);
        showToast('System settings updated successfully');
      } else {
        showToast(data.error || 'Failed to update system settings');
      }
    } catch (e) {
      showToast('Failed to update system settings');
    }
  };

  const handleSaveCoinPack = async (e: React.FormEvent) => {
    e.preventDefault();
    try {
      const url = editingPack
        ? `${API_BASE}/admin/coin-packs/${editingPack.id}`
        : `${API_BASE}/admin/coin-packs`;
      const method = editingPack ? 'PUT' : 'POST';
      const res = await adminFetch(url, {
        method,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(packForm),
      });
      const data = await res.json();
      if (data.success) {
        showToast(editingPack ? 'Coin pack updated' : 'Coin pack created');
        setPackModalOpen(false);
        setEditingPack(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to save coin pack');
      }
    } catch {
      showToast('Error saving coin pack');
    }
  };

  const handleToggleCoinPack = async (pack: CoinPackRecord, field: 'isActive' | 'showOnHome') => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/coin-packs/${pack.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ [field]: !pack[field] }),
      });
      const data = await res.json();
      if (data.success) {
        showToast('Coin pack updated');
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to update coin pack');
      }
    } catch {
      showToast('Error updating coin pack');
    }
  };

  const handleDeleteCoinPack = async (id: string) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/coin-packs/${id}`, { method: 'DELETE' });
      const data = await res.json();
      if (data.success) {
        showToast('Coin pack deleted');
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to delete coin pack');
      }
    } catch {
      showToast('Error deleting coin pack');
    }
  };

  const handleMarkPayoutPaid = async () => {
    if (!payingPayout) return;
    if (payoutUtr.trim().length < 4) {
      showToast('Please enter a valid UTR reference');
      return;
    }
    try {
      const res = await adminFetch(`${API_BASE}/admin/payouts/${payingPayout.id}/pay`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ utr: payoutUtr.trim() }),
      });
      const data = await res.json();
      if (data.success) {
        showToast('Payout marked as PAID and creator notified');
        setPayingPayout(null);
        setPayoutUtr('');
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to mark payout paid');
      }
    } catch {
      showToast('Error marking payout paid');
    }
  };

  const handleRejectPayout = async () => {
    if (!rejectingPayout) return;
    if (payoutRejectReason.trim().length < 3) {
      showToast('Please enter a rejection reason');
      return;
    }
    try {
      const res = await adminFetch(`${API_BASE}/admin/payouts/${rejectingPayout.id}/reject`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason: payoutRejectReason.trim() }),
      });
      const data = await res.json();
      if (data.success) {
        showToast('Payout rejected and coins refunded to creator');
        setRejectingPayout(null);
        setPayoutRejectReason('');
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to reject payout');
      }
    } catch {
      showToast('Error rejecting payout');
    }
  };

  const handleReportAction = async (
    reportId: string,
    action: 'DISMISS' | 'WARN' | 'SUSPEND' | 'REMOVE_PHOTO',
    photoUrl?: string,
    adminNote?: string
  ) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/reports/${reportId}/action`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ action, photoUrl, adminNote }),
      });
      const data = await res.json();
      if (data.success) {
        showToast(`Report action (${action}) applied`);
        setSelectedReport(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to apply report action');
      }
    } catch {
      showToast('Error applying report action');
    }
  };

  const handleExportTransactionsCsv = () => {
    const headers = ['ID', 'User', 'Contact', 'Type', 'Coins', 'AmountINR', 'Status', 'Date'];
    const rows = allTxns.map((t) => [
      t.id,
      `"${String(t.userName || '').replace(/"/g, '""')}"`,
      `"${String(t.userContact || '').replace(/"/g, '""')}"`,
      t.type,
      t.coins,
      t.amountInr,
      t.status,
      new Date(t.createdAt).toISOString(),
    ]);
    const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `linkup-transactions-${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const handleApproveCreator = async (appId: string) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${appId}/approve`, {
        method: 'POST',
      });
      const data = await res.json();
      if (data.success) {
        showToast('Creator Approved! Profile is now LIVE on mobile app Home Feed.');
        setSelectedKycApp(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to approve creator');
      }
    } catch (e) {
      showToast('Error approving creator application');
    }
  };

  const handleRejectCreator = async () => {
    if (!rejectingAppId) return;
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${rejectingAppId}/reject`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason: rejectionReason || 'KYC documentation could not be verified.' }),
      });
      const data = await res.json();
      if (data.success) {
        showToast('Application rejected with feedback');
        setRejectingAppId(null);
        setRejectionReason('');
        loadDashboardData();
      }
    } catch (e) {
      showToast('Error rejecting application');
    }
  };

  const handleToggleUserBlock = async (userId: string) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/users/${userId}/toggle-status`, { method: 'PUT' });
      const data = await res.json();
      if (data.success) {
        showToast(data.message || 'User status updated');
        loadDashboardData();
      }
    } catch (e) {
      showToast('Failed to update user status');
    }
  };

  const handleConfirmDelete = async () => {
    if (!deletingUser) return;
    setIsDeleting(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/users/${deletingUser.id}`, {
        method: 'DELETE',
      });
      const data = await res.json();
      if (data.success) {
        const fbStatus = data.firebaseDeleted ? 'Supabase & Firebase Auth' : 'Supabase DB';
        showToast(`Account "${deletingUser.name}" deleted from ${fbStatus}.`);
        setDeletingUser(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to delete user');
      }
    } catch (e) {
      showToast('Error deleting user account');
    } finally {
      setIsDeleting(false);
    }
  };

  const handleSaveCreatorRates = async () => {
    if (!editingCreatorRates) return;
    if (editingCreatorRates.videoCallPrice <= 0 || editingCreatorRates.voiceCallPrice <= 0) {
      showToast('Enter valid coin rates above 0');
      return;
    }
    setIsSavingRates(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${editingCreatorRates.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          videoCallPrice: Number(editingCreatorRates.videoCallPrice),
          voiceCallPrice: Number(editingCreatorRates.voiceCallPrice),
        }),
      });
      const data = await res.json();
      if (data.success) {
        showToast(`Updated ${editingCreatorRates.name}'s call rates — live in app!`);
        setEditingCreatorRates(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to update rates');
      }
    } catch {
      showToast('Error updating creator call rates');
    } finally {
      setIsSavingRates(false);
    }
  };

  const handleToggleCreatorActive = async (creatorId: string, current: boolean) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${creatorId}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ isActive: !current }),
      });
      if (res.ok) {
        showToast(`Creator ${!current ? 'Activated' : 'Deactivated'}`);
        loadDashboardData();
      }
    } catch (e) {
      showToast('Failed to toggle creator status');
    }
  };

  const handleToggleFeatured = async (creatorId: string, current: boolean) => {
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${creatorId}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ isFeatured: !current }),
      });
      if (res.ok) {
        showToast(`Creator ${!current ? 'Pinned to Featured' : 'Removed from Featured'}`);
        loadDashboardData();
      }
    } catch (e) {
      showToast('Failed to update featured status');
    }
  };

  const CREATOR_CATEGORIES = [
    'Lifestyle & Dating',
    'Entertainment',
    'Fitness & Wellness',
    'Music & Art',
    'Tech & Career',
    'Fashion & Beauty',
  ];
  const CREATOR_LANGUAGES = ['English', 'Tamil', 'Hindi', 'Telugu', 'Malayalam', 'Kannada'];

  const handleCreatorPhotoUpload = async (
    file: File,
    onUrl: (url: string) => void,
  ) => {
    setCreatorFormError('');
    if (!['image/jpeg', 'image/jpg', 'image/png'].includes(file.type.toLowerCase())) {
      setCreatorFormError('Profile photo must be a JPG or PNG file.');
      return;
    }
    if (file.size > 2 * 1024 * 1024) {
      setCreatorFormError('Profile photo must be 2 MB or smaller.');
      return;
    }
    setIsUploadingCreatorPhoto(true);
    try {
      const base64 = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result || ''));
        reader.onerror = () => reject(new Error('Failed to read file'));
        reader.readAsDataURL(file);
      });
      const res = await adminFetch(`${API_BASE}/upload/creator-avatar`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ imageBase64: base64, filename: file.name }),
      });
      const data = await res.json();
      if (res.ok && data.success && data.url) {
        onUrl(data.url);
        showToast('Photo uploaded');
      } else {
        setCreatorFormError(data.error || 'Photo upload failed');
      }
    } catch {
      setCreatorFormError('Error uploading profile photo');
    } finally {
      setIsUploadingCreatorPhoto(false);
    }
  };

  const handleDirectCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    setCreatorFormError('');
    const name = newCreatorForm.name.trim();
    const phoneDigits = newCreatorForm.phone.replace(/\D/g, '');
    const upi = newCreatorForm.upiId.trim();
    if (name.length < 2 || name.length > 60) {
      setCreatorFormError('Name must be between 2 and 60 characters.');
      return;
    }
    if (phoneDigits.length < 10) {
      setCreatorFormError('Enter a valid 10-digit Indian phone number (+91).');
      return;
    }
    if (!/^[\w.\-]+@[\w.\-]+$/.test(upi)) {
      setCreatorFormError('Enter a valid UPI ID (e.g. name@bank).');
      return;
    }
    if (newCreatorForm.bio.trim().length > 300) {
      setCreatorFormError('Bio must be 300 characters or fewer.');
      return;
    }

    setIsCreatingCreator(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name,
          phone: newCreatorForm.phone.trim(),
          email: newCreatorForm.email.trim(),
          upiId: upi,
          photoUrl: newCreatorForm.photoUrl.trim(),
          bio: newCreatorForm.bio.trim(),
          category: newCreatorForm.profession,
          languages: newCreatorForm.languages,
          videoCallPrice: Number(newCreatorForm.videoCallPrice) || settings?.minCallRate || 50,
          isActive: newCreatorForm.isActive,
          isFeatured: newCreatorForm.isFeatured,
        }),
      });
      const data = await res.json();
      if (res.ok && data.success) {
        showToast('Creator created & published LIVE to Mobile App!');
        setNewCreatorForm({
          name: '',
          phone: '',
          email: '',
          upiId: '',
          age: 23,
          profession: 'Lifestyle & Dating',
          photoUrl: '',
          videoCallPrice: settings?.minCallRate || 50,
          voiceCallPrice: 30,
          bio: 'Official LinkUp Creator ready to connect 1-on-1.',
          languages: ['English', 'Tamil'],
          isActive: true,
          isFeatured: false,
        });
        setCreatorSubTab('directory');
        loadDashboardData();
      } else if (data.code === 'USER_EXISTS_CAN_PROMOTE' && data.existingUser) {
        setPromoteCandidate(data.existingUser);
      } else if (data.code === 'PENDING_APPLICATION_EXISTS' && data.application) {
        setPendingAppCandidate(data.application);
      } else {
        setCreatorFormError(data.error || 'Failed to create creator');
      }
    } catch (err: any) {
      setCreatorFormError(err?.message || 'Error creating creator');
    } finally {
      setIsCreatingCreator(false);
    }
  };

  const handleConfirmPromoteCreator = async () => {
    if (!promoteCandidate) return;
    setIsCreatingCreator(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/promote`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          userId: promoteCandidate.id,
          name: newCreatorForm.name.trim() || promoteCandidate.name,
          upiId: newCreatorForm.upiId.trim(),
          photoUrl: newCreatorForm.photoUrl.trim(),
          bio: newCreatorForm.bio.trim(),
          category: newCreatorForm.profession,
          languages: newCreatorForm.languages,
          isActive: newCreatorForm.isActive,
        }),
      });
      const data = await res.json();
      if (res.ok && data.success) {
        showToast(`${promoteCandidate.name} promoted to Creator (wallet preserved)!`);
        setPromoteCandidate(null);
        setCreatorSubTab('directory');
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to promote user');
      }
    } catch {
      showToast('Error promoting user to creator');
    } finally {
      setIsCreatingCreator(false);
    }
  };

  const handleSaveEditedCreator = async () => {
    if (!editingCreator) return;
    if (editingCreator.name.trim().length < 2 || editingCreator.name.trim().length > 60) {
      showToast('Name must be 2-60 characters');
      return;
    }
    if (editingCreator.upiId.trim() && !/^[\w.\-]+@[\w.\-]+$/.test(editingCreator.upiId.trim())) {
      showToast('Enter a valid UPI ID (name@bank)');
      return;
    }
    setIsSavingRates(true);
    try {
      const res = await adminFetch(`${API_BASE}/admin/creators/${editingCreator.id}`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: editingCreator.name.trim(),
          upiId: editingCreator.upiId.trim() || undefined,
          bio: editingCreator.bio.trim(),
          category: editingCreator.category,
          languages: editingCreator.languages,
          photoUrl: editingCreator.photoUrl.trim(),
          isActive: editingCreator.isActive,
        }),
      });
      const data = await res.json();
      if (res.ok && data.success) {
        showToast(`Updated ${editingCreator.name}'s creator profile`);
        setEditingCreator(null);
        loadDashboardData();
      } else {
        showToast(data.error || 'Failed to update creator');
      }
    } catch {
      showToast('Error updating creator');
    } finally {
      setIsSavingRates(false);
    }
  };

  const filteredCreators = creatorsList.filter((c) => {
    if (creatorStatusFilter === 'ACTIVE' && !c.isActive) return false;
    if (creatorStatusFilter === 'INACTIVE' && c.isActive) return false;
    const q = creatorSearchQuery.trim().toLowerCase();
    if (!q) return true;
    return (
      c.name.toLowerCase().includes(q) ||
      (c.phone || '').toLowerCase().includes(q) ||
      (c.email || '').toLowerCase().includes(q) ||
      (c.profession || '').toLowerCase().includes(q)
    );
  });
  const CREATORS_PER_PAGE = 10;
  const creatorTotalPages = Math.max(1, Math.ceil(filteredCreators.length / CREATORS_PER_PAGE));
  const paginatedCreators = filteredCreators.slice(
    (creatorPage - 1) * CREATORS_PER_PAGE,
    creatorPage * CREATORS_PER_PAGE,
  );

  // Filtered users by role selector (ALL / CREATORS / USERS) & search query
  const filteredUsers = usersList.filter((u) => {
    const isCreatorAccount = u.isCreator || u.role === 'CREATOR';
    if (userRoleFilter === 'CREATORS' && !isCreatorAccount) return false;
    if (userRoleFilter === 'USERS' && isCreatorAccount) return false;
    const matchesSearch =
      u.name.toLowerCase().includes(userSearchQuery.toLowerCase()) ||
      u.phone.includes(userSearchQuery) ||
      u.email.toLowerCase().includes(userSearchQuery.toLowerCase());
    return matchesSearch;
  });

  if (!adminToken) {
    return (
      <AdminLoginPage
        apiBase={API_BASE}
        onLoginSuccess={(token, admin) => {
          localStorage.setItem('linkup_admin_jwt', token);
          localStorage.setItem('linkup_admin_user', JSON.stringify(admin));
          setAdminToken(token);
          setAdminUser(admin);
          setAuthRequired(false);
          showToast(`Welcome back, ${admin.name}`);
        }}
      />
    );
  }

  return (
    <div className="flex h-screen bg-[#F8FAFC] text-slate-800 font-sans antialiased overflow-hidden">
      {/* Toast Notification */}
      {toastMessage && (
        <div className="fixed bottom-6 right-6 z-50 bg-black text-white px-5 py-3.5 rounded-2xl shadow-2xl flex items-center gap-3 border border-slate-700 animate-slide-up">
          <CheckCircle2 className="w-5 h-5 text-emerald-400" />
          <span className="text-sm font-bold">{toastMessage}</span>
        </div>
      )}

      {/* -------------------------------------------------------------------- */}
      {/* SIDEBAR: Purely SaaS Light Theme with Rounded Black Active Pill       */}
      {/* -------------------------------------------------------------------- */}
      <aside className="w-64 bg-white border-r border-slate-200/80 flex flex-col justify-between p-5 select-none z-20">
        <div>
          {/* Logo Header */}
          <div className="flex items-center gap-3 px-3 py-2 mb-8">
            <div className="w-10 h-10 rounded-2xl bg-gradient-to-tr from-[#635BFF] via-[#84CC16] to-[#10B981] flex items-center justify-center shadow-md shadow-indigo-500/20">
              <Sparkles className="w-5 h-5 text-white" />
            </div>
            <div>
              <h1 className="text-xl font-black tracking-tight text-slate-900 flex items-center gap-1.5">
                LinkUp
                <span className="text-[10px] font-black uppercase tracking-wider bg-slate-100 text-slate-600 px-2 py-0.5 rounded-md">
                  Admin
                </span>
              </h1>
              <p className="text-[11px] font-semibold text-slate-400">LinkUp SaaS Platform</p>
            </div>
          </div>

          {/* Menu Section Header */}
          <div className="px-3 mb-3">
            <span className="text-[11px] font-black uppercase tracking-wider text-slate-400">
              Menu
            </span>
          </div>

          {/* Navigation Items with Purely Pill Style */}
          <nav className="space-y-1.5">
            <SidebarPill
              icon={<LayoutDashboard className="w-4 h-4" />}
              label="Dashboard"
              active={activeMenu === 'dashboard'}
              onClick={() => setActiveMenu('dashboard')}
            />
            <SidebarPill
              icon={<Users className="w-4 h-4" />}
              label="Customers"
              sublabel="Users"
              active={activeMenu === 'users'}
              badge={stats.totalUsers > 0 ? stats.totalUsers : undefined}
              onClick={() => setActiveMenu('users')}
            />
            <SidebarPill
              icon={<Sparkles className="w-4 h-4" />}
              label="Creators"
              active={activeMenu === 'creators'}
              badge={pendingApps.length > 0 ? pendingApps.length : undefined}
              badgeColor="bg-emerald-500"
              onClick={() => setActiveMenu('creators')}
            />
            <SidebarPill
              icon={<Coins className="w-4 h-4" />}
              label="Store & Wallet"
              active={activeMenu === 'wallet'}
              onClick={() => setActiveMenu('wallet')}
            />
            <SidebarPill
              icon={<CircleDollarSign className="w-4 h-4" />}
              label="Creator Payouts"
              active={activeMenu === 'payouts'}
              badge={payouts.filter((p) => p.status === 'PENDING').length || undefined}
              badgeColor="bg-amber-500 text-white"
              onClick={() => setActiveMenu('payouts')}
            />
            <SidebarPill
              icon={<ShieldAlert className="w-4 h-4" />}
              label="Safety Reports"
              active={activeMenu === 'reports'}
              badge={reports.filter((r) => r.status === 'OPEN').length || undefined}
              badgeColor="bg-rose-500 text-white"
              onClick={() => setActiveMenu('reports')}
            />
            <SidebarPill
              icon={<Bell className="w-4 h-4" />}
              label="Push Logs"
              active={activeMenu === 'push-logs'}
              onClick={() => setActiveMenu('push-logs')}
            />
            <SidebarPill
              icon={<Video className="w-4 h-4" />}
              label="Live Calls"
              active={activeMenu === 'calls'}
              badge={stats.liveCreators > 0 ? `${stats.liveCreators} Live` : undefined}
              badgeColor="bg-rose-500"
              onClick={() => setActiveMenu('calls')}
            />
            <SidebarPill
              icon={<CircleDollarSign className="w-4 h-4" />}
              label="Call Pricing & Economy"
              active={activeMenu === 'economy'}
              onClick={() => setActiveMenu('economy')}
            />
            <SidebarPill
              icon={<Settings className="w-4 h-4" />}
              label="Settings"
              active={activeMenu === 'settings'}
              onClick={() => setActiveMenu('settings')}
            />
          </nav>
        </div>

        {/* Footer / System Health Pill */}
        <div className="pt-4 border-t border-slate-100">
          <div className="bg-slate-50 border border-slate-200/70 rounded-2xl p-3.5 flex items-center justify-between">
            <div className="flex items-center gap-2.5">
              <span className={`w-2.5 h-2.5 rounded-full ${apiConnected ? 'bg-emerald-500 animate-pulse' : 'bg-rose-500'}`} />
              <div>
                <p className="text-xs font-bold text-slate-800">
                  {apiConnected ? 'Cloud DB Online' : 'Connecting Cloud'}
                </p>
                <p className="text-[10px] text-slate-500">Supabase &amp; Render Live</p>
              </div>
            </div>
            <div className="flex items-center gap-1">
              <button
                onClick={() => setLiveSync((v) => !v)}
                title={liveSync ? 'Live 8s Sync ON' : 'Live Sync Paused'}
                className={`px-2 py-1 rounded-lg text-[10px] font-black border transition-all ${
                  liveSync
                    ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                    : 'bg-slate-100 text-slate-500 border-slate-200'
                }`}
              >
                {liveSync ? 'LIVE' : 'PAUSED'}
              </button>
              <button
                onClick={handleLogout}
                title={`Sign out (${adminUser?.email || 'Admin'})`}
                className="p-1.5 hover:bg-rose-50 rounded-lg border border-transparent hover:border-rose-200 transition-all text-slate-500 hover:text-rose-600"
              >
                <LogOut className="w-3.5 h-3.5" />
              </button>
              <button
                onClick={loadDashboardData}
                title={lastSyncedAt ? `Last synced: ${lastSyncedAt}` : 'Refresh Live Data'}
                className="p-1.5 hover:bg-white rounded-lg border border-transparent hover:border-slate-200 transition-all text-slate-500 hover:text-slate-800"
              >
                <RefreshCw className={`w-3.5 h-3.5 ${loading ? 'animate-spin text-indigo-600' : ''}`} />
              </button>
            </div>
          </div>
        </div>
      </aside>

      {/* -------------------------------------------------------------------- */}
      {/* MAIN CONTENT AREA                                                    */}
      {/* -------------------------------------------------------------------- */}
      <div className="flex-1 flex flex-col overflow-hidden">
        {/* Top Navbar */}
        <header className="h-20 bg-white border-b border-slate-200/80 px-8 flex items-center justify-between z-10">
          {/* Welcome greeting */}
          <div>
            <h2 className="text-lg font-black text-slate-900 tracking-tight flex items-center gap-2">
              Hey Admin, Welcome Back! 👋
            </h2>
            <p className="text-xs font-semibold text-slate-400">
              Live LinkUp Overview & Verification Portal
            </p>
          </div>

          {/* Search Pill */}
          <div className="flex items-center gap-3">
            <div className="relative w-80">
              <Search className="w-4 h-4 text-slate-400 absolute left-4 top-1/2 -translate-y-1/2" />
              <input
                type="text"
                placeholder="Search Creators, Users..."
                value={userSearchQuery}
                onChange={(e) => setUserSearchQuery(e.target.value)}
                className="w-full pl-11 pr-4 py-2 bg-slate-50 border border-slate-200 rounded-full text-xs font-semibold text-slate-800 focus:outline-none focus:ring-2 focus:ring-black focus:border-transparent transition-all placeholder:text-slate-400"
              />
            </div>

            {/* Live Date Pill */}
            <div className="hidden sm:flex items-center gap-2 bg-slate-50 border border-slate-200 px-3.5 py-2 rounded-full text-xs font-bold text-slate-600">
              <Calendar className="w-3.5 h-3.5 text-slate-400" />
              <span>{new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })}</span>
            </div>

            {/* Notification Bell with Badge */}
            <button
              onClick={() => {
                setActiveMenu('creators');
                setCreatorSubTab('pending');
              }}
              className="relative p-2.5 bg-slate-50 hover:bg-slate-100 rounded-full border border-slate-200 text-slate-600 transition-all"
            >
              <Bell className="w-4 h-4" />
              {pendingApps.length > 0 && (
                <span className="absolute -top-1 -right-1 w-5 h-5 bg-rose-500 text-white rounded-full text-[10px] font-black flex items-center justify-center ring-2 ring-white">
                  {pendingApps.length}
                </span>
              )}
            </button>

            {/* Admin Avatar */}
            <div className="flex items-center gap-2.5 pl-2 border-l border-slate-200">
              <div className="w-9 h-9 rounded-full bg-slate-900 text-white font-extrabold text-xs flex items-center justify-center ring-2 ring-slate-100 shadow-sm">
                AD
              </div>
            </div>
          </div>
        </header>

        {/* Scrollable View Area */}
        <main className="flex-1 overflow-y-auto p-8">
          {/* VIEW 1: DASHBOARD (Sales Overview + Overall Insights + Approval Requests) */}
          {activeMenu === 'dashboard' && (
            <div className="space-y-8 max-w-7xl mx-auto">
              {/* Row 1: Section Title & Filter */}
              <div className="flex items-center justify-between">
                <div>
                  <h3 className="text-2xl font-black text-slate-900 tracking-tight">Sales Overview</h3>
                  <p className="text-xs font-semibold text-slate-400 mt-0.5">Real-time revenue, transactions, and user growth</p>
                </div>
                <div className="flex items-center gap-2">
                  <span className="text-xs font-bold text-slate-500">View:</span>
                  <div className="flex bg-white p-1 rounded-xl border border-slate-200 text-xs font-extrabold shadow-sm">
                    {(['12h', '24h', 'Week', 'Month'] as const).map((p) => (
                      <button
                        key={p}
                        onClick={() => setChartPeriod(p)}
                        className={`px-3 py-1 rounded-lg transition-all ${chartPeriod === p
                            ? 'bg-black text-white shadow-sm'
                            : 'text-slate-500 hover:text-black'
                          }`}
                      >
                        {p}
                      </button>
                    ))}
                  </div>
                </div>
              </div>

              {/* Row 2: Purely Style Top Hero Cards Grid */}
              <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
                {/* 1. Dark Hero Card: Total Revenue */}
                <div className="bg-[#0B0F19] text-white rounded-3xl p-6 relative overflow-hidden shadow-xl shadow-black/10 flex flex-col justify-between min-h-[170px]">
                  <div className="flex items-center justify-between z-10">
                    <span className="text-xs font-bold text-slate-400 tracking-wide uppercase">
                      Total Revenue
                    </span>
                    <span className="bg-[#84CC16]/20 border border-[#84CC16]/30 text-[#84CC16] text-[11px] font-black px-2.5 py-0.5 rounded-full flex items-center gap-1">
                      <ArrowUpRight className="w-3 h-3" /> Live
                    </span>
                  </div>
                  <div className="z-10 my-2">
                    <p className="text-3xl font-black tracking-tight">
                      ₹{stats.totalRevenue.toLocaleString()}
                    </p>
                    <p className="text-[11px] font-semibold text-slate-400 mt-1">
                      From wallet recharges & VIP subscriptions
                    </p>
                  </div>
                  <div className="flex items-center justify-between text-[11px] text-slate-400 pt-2 border-t border-slate-800 z-10">
                    <span>From database</span>
                    <span className="font-bold text-white">Live Sync</span>
                  </div>
                  {/* Decorative glowing gradient sphere */}
                  <div className="absolute -bottom-10 -right-10 w-36 h-36 bg-[#84CC16]/10 rounded-full blur-2xl pointer-events-none" />
                </div>

                {/* 2. Total Transactions Card */}
                <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm flex flex-col justify-between min-h-[170px]">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-bold text-slate-500 uppercase tracking-wide">
                      Total Transactions
                    </span>
                    <span className="bg-emerald-50 border border-emerald-200 text-emerald-700 text-[11px] font-black px-2.5 py-0.5 rounded-full flex items-center gap-1">
                      <ArrowUpRight className="w-3 h-3" /> Real-time
                    </span>
                  </div>
                  <div className="my-2">
                    <p className="text-3xl font-black text-slate-900 tracking-tight">
                      {stats.totalDiamondsSold.toLocaleString()}
                    </p>
                    <p className="text-[11px] font-semibold text-slate-500 mt-1">
                      Diamonds sold to active users
                    </p>
                  </div>
                  <div className="flex items-center justify-between text-[11px] text-slate-400 pt-2 border-t border-slate-100">
                    <span>From database</span>
                    <span className="font-bold text-indigo-600">Wallet Ledger</span>
                  </div>
                </div>

                {/* 3. User Growth Card with Sparkline */}
                <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm flex flex-col justify-between min-h-[170px]">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-bold text-slate-500 uppercase tracking-wide">
                      User Growth
                    </span>
                    <span className="bg-emerald-50 border border-emerald-200 text-emerald-700 text-[11px] font-black px-2.5 py-0.5 rounded-full flex items-center gap-1">
                      <ArrowUpRight className="w-3 h-3" /> DB Verified
                    </span>
                  </div>
                  <div className="my-2 flex items-end justify-between">
                    <div>
                      <p className="text-3xl font-black text-slate-900 tracking-tight">
                        {stats.totalUsers.toLocaleString()}{' '}
                        <span className="text-sm font-bold text-slate-400 ml-1.5">Users</span>
                      </p>
                      <p className="text-[11px] font-semibold text-slate-500 mt-1">
                        Active registered LinkUp accounts
                      </p>
                    </div>

                    {/* SVG Sparkline Curve */}
                    <div className="w-28 h-10">
                      <svg viewBox="0 0 100 35" className="w-full h-full overflow-visible">
                        <defs>
                          <linearGradient id="sparkGradient" x1="0" y1="0" x2="0" y2="1">
                            <stop offset="0%" stopColor="#84CC16" stopOpacity="0.4" />
                            <stop offset="100%" stopColor="#84CC16" stopOpacity="0.0" />
                          </linearGradient>
                        </defs>
                        <path
                          d="M0,25 Q20,28 35,20 T70,12 T100,5 L100,35 L0,35 Z"
                          fill="url(#sparkGradient)"
                        />
                        <path
                          d="M0,25 Q20,28 35,20 T70,12 T100,5"
                          fill="none"
                          stroke="#84CC16"
                          strokeWidth="2.5"
                          strokeLinecap="round"
                        />
                      </svg>
                    </div>
                  </div>
                  <div className="flex items-center justify-between text-[11px] text-slate-400 pt-2 border-t border-slate-100">
                    <span>From database</span>
                    <span className="font-bold text-emerald-600">Verified DB</span>
                  </div>
                </div>
              </div>

              {/* Row 3: Overall Insights 4-Card Grid (Matching User's Image 2) */}
              <div>
                <div className="flex items-center justify-between mb-4">
                  <h4 className="text-lg font-black text-slate-900 tracking-tight">Overall Insights</h4>
                  <div className="flex items-center gap-2">
                    <span className="text-xs font-bold text-slate-400">Database Sync</span>
                    <button
                      onClick={() => setActiveMenu('creators')}
                      className="text-xs font-black bg-slate-900 hover:bg-black text-white px-3.5 py-1.5 rounded-full transition-all"
                    >
                      View all
                    </button>
                  </div>
                </div>

                <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
                  {/* Insight 1: Active Creators */}
                  <div className="bg-white p-5 rounded-2xl border border-slate-200/80 shadow-sm flex items-center gap-4">
                    <div className="w-12 h-12 rounded-2xl bg-emerald-50 border border-emerald-100 flex items-center justify-center shrink-0">
                      <Users className="w-6 h-6 text-emerald-600" />
                    </div>
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="text-2xl font-black text-slate-900">
                          {stats.activeCreators.toLocaleString()}
                        </span>
                        <span className="text-[10px] font-black text-emerald-600 bg-emerald-50 px-1.5 py-0.5 rounded">
                          Live
                        </span>
                      </div>
                      <p className="text-xs font-bold text-slate-400 mt-0.5">Total Active Creators</p>
                    </div>
                  </div>

                  {/* Insight 2: Total Video Calls */}
                  <div className="bg-white p-5 rounded-2xl border border-slate-200/80 shadow-sm flex items-center gap-4">
                    <div className="w-12 h-12 rounded-2xl bg-purple-50 border border-purple-100 flex items-center justify-center shrink-0">
                      <Video className="w-6 h-6 text-purple-600" />
                    </div>
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="text-2xl font-black text-slate-900">
                          {stats.totalCalls.toLocaleString()}
                        </span>
                        <span className="text-[10px] font-black text-purple-600 bg-purple-50 px-1.5 py-0.5 rounded">
                          Sessions
                        </span>
                      </div>
                      <p className="text-xs font-bold text-slate-400 mt-0.5">Total Video Calls</p>
                    </div>
                  </div>

                  {/* Insight 3: People Reach */}
                  <div className="bg-white p-5 rounded-2xl border border-slate-200/80 shadow-sm flex items-center gap-4">
                    <div className="w-12 h-12 rounded-2xl bg-amber-50 border border-amber-100 flex items-center justify-center shrink-0">
                      <CircleDollarSign className="w-6 h-6 text-amber-600" />
                    </div>
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="text-2xl font-black text-slate-900">
                          {stats.totalDiamondsSold.toLocaleString()}
                        </span>
                        <span className="text-[10px] font-black text-amber-600 bg-amber-50 px-1.5 py-0.5 rounded">
                          Coins
                        </span>
                      </div>
                      <p className="text-xs font-bold text-slate-400 mt-0.5">Total Diamonds Reach</p>
                    </div>
                  </div>

                  {/* Insight 4: Engagement */}
                  <div className="bg-white p-5 rounded-2xl border border-slate-200/80 shadow-sm flex items-center gap-4">
                    <div className="w-12 h-12 rounded-2xl bg-blue-50 border border-blue-100 flex items-center justify-center shrink-0">
                      <Sparkles className="w-6 h-6 text-blue-600" />
                    </div>
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="text-2xl font-black text-slate-900">
                          {stats.completedCalls.toLocaleString()}
                        </span>
                        <span className="text-[10px] font-black text-blue-600 bg-blue-50 px-1.5 py-0.5 rounded">
                          Completed
                        </span>
                      </div>
                      <p className="text-xs font-bold text-slate-400 mt-0.5">Completed Calls</p>
                    </div>
                  </div>
                </div>
              </div>

              {/* Row 4: 2-Column Split: Performance Bar Chart & Active Creators (Left) + Total Earning & Approval Requests (Right) */}
              <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
                {/* Left Column (Span 2) */}
                <div className="lg:col-span-2 space-y-6">
                  {/* Sales & Activity Bar Chart (Purely Style with Lime Green Bars) */}
                  <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                    <div className="flex items-center justify-between mb-6">
                      <div>
                        <h4 className="text-base font-black text-slate-900">Total Sales & Activity</h4>
                        <p className="text-xs font-semibold text-slate-400">Weekly platform activity across LinkUp creators</p>
                      </div>
                      <div className="flex items-center gap-3">
                        <div className="flex items-center gap-1.5 text-xs font-bold text-slate-600">
                          <span className="w-3 h-3 rounded-full bg-[#84CC16]" />
                          <span>Calls & Diamonds</span>
                        </div>
                      </div>
                    </div>

                    {/* Bar Chart Bars with Lime Accent & Tooltip */}
                    <div className="h-48 flex items-end justify-between gap-3 pt-6 px-2">
                      {weeklyChartData.map((bar) => (
                        <div key={bar.day} className="flex-1 flex flex-col items-center gap-2 group relative">
                          {/* Active Bar Tooltip */}
                          {bar.active && (
                            <div className="absolute -top-10 bg-black text-white text-[10px] font-black px-2.5 py-1 rounded-lg shadow-lg flex flex-col items-center">
                              <span>{bar.val}</span>
                              <div className="w-2 h-2 bg-black rotate-45 -mb-1" />
                            </div>
                          )}
                          <div className="w-full bg-slate-100 rounded-xl h-36 flex items-end p-1 overflow-hidden">
                            <div
                              style={{ height: bar.height }}
                              className={`w-full rounded-lg transition-all duration-500 ${bar.active
                                  ? 'bg-[#84CC16] shadow-md shadow-[#84CC16]/30'
                                  : 'bg-[#84CC16]/40 hover:bg-[#84CC16]/70'
                                }`}
                            />
                          </div>
                          <span className="text-[11px] font-bold text-slate-400">{bar.day}</span>
                        </div>
                      ))}
                    </div>
                  </div>

                  {/* Active Creators & Users List Table (Matching Image 2 & 5) */}
                  <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                    {/* Header & Tabs */}
                    <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 mb-6">
                      <div>
                        <h4 className="text-base font-black text-slate-900">Registered Accounts & Creators</h4>
                        <p className="text-xs font-semibold text-slate-400">All real accounts registered directly from the app</p>
                      </div>

                      <div className="flex bg-slate-100 p-1 rounded-xl text-xs font-bold text-slate-600">
                        <button
                          onClick={() => setDashboardTab('creators')}
                          className={`px-3 py-1.5 rounded-lg transition-all ${dashboardTab === 'creators' ? 'bg-white text-black font-black shadow-sm' : 'hover:text-black'
                            }`}
                        >
                          Creators ({creatorsList.length})
                        </button>
                        <button
                          onClick={() => setDashboardTab('users')}
                          className={`px-3 py-1.5 rounded-lg transition-all ${dashboardTab === 'users' ? 'bg-white text-black font-black shadow-sm' : 'hover:text-black'
                            }`}
                        >
                          All Users ({usersList.length})
                        </button>
                      </div>
                    </div>

                    {/* Table View */}
                    <div className="overflow-x-auto">
                      <table className="w-full text-left text-xs">
                        <thead>
                          <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                            <th className="pb-3 px-3">Influencer / User</th>
                            <th className="pb-3 px-3">Role</th>
                            <th className="pb-3 px-3">{dashboardTab === 'creators' ? 'Call Rate' : 'Balance'}</th>
                            <th className="pb-3 px-3">Status</th>
                            <th className="pb-3 px-3 text-right">Action</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-100">
                          {dashboardTab === 'creators' ? (
                            creatorsList.length > 0 ? (
                              creatorsList.slice(0, 5).map((c) => (
                                <tr key={c.id} className="hover:bg-slate-50/70 transition-all">
                                  <td className="py-3.5 px-3">
                                    <div className="flex items-center gap-3">
                                      <AvatarImage
                                        src={c.photoUrl}
                                        alt={c.name}
                                        className="w-10 h-10 rounded-full object-cover ring-2 ring-slate-100 shadow-sm"
                                      />
                                      <div>
                                        <p className="font-black text-slate-900 text-sm">{c.name}</p>
                                        <p className="text-[11px] text-slate-400">{c.profession}</p>
                                      </div>
                                    </div>
                                  </td>
                                  <td className="py-3.5 px-3">
                                    <span className="bg-amber-50 text-amber-800 border border-amber-200/70 text-[10px] font-black px-2 py-0.5 rounded-md">
                                      CREATOR
                                    </span>
                                  </td>
                                  <td className="py-3.5 px-3 font-extrabold text-slate-800">
                                    {c.videoCallPrice} Coins/min
                                  </td>
                                  <td className="py-3.5 px-3">
                                    <span
                                      className={`text-[10px] font-black px-2 py-0.5 rounded-full ${c.isActive ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-100 text-slate-600'
                                        }`}
                                    >
                                      {c.isActive ? 'Active' : 'Inactive'}
                                    </span>
                                  </td>
                                  <td className="py-3.5 px-3 text-right">
                                    <div className="inline-flex items-center justify-end gap-2">
                                      <button
                                        onClick={() => handleToggleCreatorActive(c.id, c.isActive)}
                                        className="text-xs font-bold text-slate-600 hover:text-black underline"
                                      >
                                        {c.isActive ? 'Deactivate' : 'Activate'}
                                      </button>
                                      <button
                                        onClick={() => setDeletingUser({ id: c.userId, name: c.name })}
                                        title="Permanently Delete Creator & Account from DB"
                                        className="px-2.5 py-1 rounded-xl text-xs font-bold text-rose-600 bg-rose-50 hover:bg-rose-100 border border-rose-200/70 transition-all inline-flex items-center gap-1"
                                      >
                                        <Trash2 className="w-3.5 h-3.5" />
                                        <span>Delete</span>
                                      </button>
                                    </div>
                                  </td>
                                </tr>
                              ))
                            ) : (
                              <tr>
                                <td colSpan={5} className="py-8 text-center text-slate-400 font-semibold">
                                  No approved creators yet. Check the "Approval Requests" panel on the right to approve applications!
                                </td>
                              </tr>
                            )
                          ) : (
                            usersList.length > 0 ? (
                              usersList.slice(0, 6).map((u) => (
                                <tr key={u.id} className="hover:bg-slate-50/70 transition-all">
                                  <td className="py-3.5 px-3">
                                    <div className="flex items-center gap-3">
                                      <AvatarImage
                                        src={u.avatarUrl}
                                        alt={u.name}
                                        className="w-10 h-10 rounded-full object-cover ring-2 ring-slate-100 shadow-sm"
                                      />
                                      <div>
                                        <p className="font-black text-slate-900 text-sm">{u.name}</p>
                                        <p className="text-[11px] text-slate-400">{u.phone || u.email || `ID: ${u.id.substring(0, 8)}...`}</p>
                                      </div>
                                    </div>
                                  </td>
                                  <td className="py-3.5 px-3">
                                    <span
                                      className={`text-[10px] font-black px-2 py-0.5 rounded-md ${u.isCreator
                                          ? 'bg-amber-50 text-amber-800 border border-amber-200'
                                          : 'bg-slate-100 text-slate-700'
                                        }`}
                                    >
                                      {u.isCreator ? 'CREATOR' : 'USER'}
                                    </span>
                                  </td>
                                  <td className="py-3.5 px-3 font-extrabold text-slate-900">
                                    {u.walletBalance} Diamonds
                                  </td>
                                  <td className="py-3.5 px-3">
                                    <span
                                      className={`text-[10px] font-black px-2 py-0.5 rounded-full ${u.isActive ? 'bg-emerald-100 text-emerald-800' : 'bg-rose-100 text-rose-800'
                                        }`}
                                    >
                                      {u.isActive ? 'Active' : 'Blocked'}
                                    </span>
                                  </td>
                                  <td className="py-3.5 px-3 text-right">
                                    <div className="flex items-center justify-end gap-1.5">
                                      <button
                                        onClick={() => handleToggleUserBlock(u.id)}
                                        className={`px-2.5 py-1 rounded-lg text-xs font-bold transition-all ${u.isActive
                                            ? 'bg-rose-50 text-rose-600 hover:bg-rose-100'
                                            : 'bg-emerald-50 text-emerald-600 hover:bg-emerald-100'
                                          }`}
                                      >
                                        {u.isActive ? 'Block' : 'Unblock'}
                                      </button>
                                      <button
                                        onClick={() => setDeletingUser({ id: u.id, name: u.name })}
                                        title="Permanently Delete Account from DB"
                                        className="p-1 rounded-lg text-slate-400 hover:text-rose-600 hover:bg-rose-50 transition-all"
                                      >
                                        <Trash2 className="w-3.5 h-3.5" />
                                      </button>
                                    </div>
                                  </td>
                                </tr>
                              ))
                            ) : (
                              <tr>
                                <td colSpan={5} className="py-8 text-center text-slate-400 font-semibold">
                                  Zero dummy users in database. As users register on the mobile app, they will appear here in real-time!
                                </td>
                              </tr>
                            )
                          )}
                        </tbody>
                      </table>
                    </div>
                  </div>
                </div>

                {/* Right Column (Span 1: Total Earning Card & Approval Requests Panel) */}
                <div className="space-y-6">
                  {/* Total Earning Quick Card (From Image 2) */}
                  <div className="bg-gradient-to-br from-blue-500 to-indigo-600 text-white rounded-3xl p-6 shadow-xl shadow-blue-500/20 relative overflow-hidden flex items-center justify-between">
                    <div>
                      <span className="text-xs font-bold text-blue-100 uppercase tracking-wide">
                        Total Earning
                      </span>
                      <p className="text-3xl font-black tracking-tight mt-1">
                        ₹{stats.totalRevenue.toLocaleString()}
                      </p>
                      <p className="text-[11px] font-semibold text-blue-100 mt-1">Platform Wallet Balance</p>
                    </div>
                    <div className="w-14 h-14 rounded-full bg-amber-400/90 text-amber-900 flex items-center justify-center font-black text-2xl shadow-lg ring-4 ring-white/20">
                      ₹
                    </div>
                  </div>

                  {/* Approval Requests Panel (Matching User's Image 2) */}
                  <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                    <div className="flex items-center justify-between mb-4">
                      <div>
                        <h4 className="text-base font-black text-slate-900">Approval Requests</h4>
                        <p className="text-xs font-semibold text-slate-400">KYC creator verification queue</p>
                      </div>
                      <span className="bg-rose-50 text-rose-600 border border-rose-200 text-xs font-black px-2.5 py-0.5 rounded-full">
                        {pendingApps.length} Pending
                      </span>
                    </div>

                    {/* Pending Requests List */}
                    <div className="space-y-4">
                      {pendingApps.length > 0 ? (
                        pendingApps.map((app) => (
                          <div
                            key={app.id}
                            className="p-4 bg-slate-50 border border-slate-200/70 rounded-2xl space-y-3"
                          >
                            <div className="flex items-start gap-3">
                              <AvatarImage
                                src={app.photoUrl}
                                alt={app.legalName}
                                className="w-11 h-11 rounded-full object-cover ring-2 ring-white shadow-sm shrink-0"
                              />
                              <div className="flex-1 min-w-0">
                                <div className="flex items-center justify-between">
                                  <p className="font-black text-slate-900 text-sm truncate">{app.legalName}</p>
                                  <span className="text-[10px] font-bold text-slate-400">Just now</span>
                                </div>
                                <p className="text-xs text-slate-500 truncate">{app.profession}</p>
                                <p className="text-[11px] text-slate-400 mt-0.5">
                                  Plan: <span className="font-bold text-slate-700">{app.subscriptionPlan}</span> • Age: {app.age}
                                </p>
                                <div className="mt-1.5 flex flex-col items-start gap-1">
                                  {app.payment?.status === 'PAID' ? (
                                    <>
                                      <span className="inline-flex items-center gap-1 bg-emerald-50 text-emerald-700 border border-emerald-200 text-[10px] font-black px-2 py-0.5 rounded-full">
                                        <CheckCircle2 className="w-3 h-3 shrink-0" />
                                        PAID • ₹{app.payment.amountInr} ({app.payment.plan || 'SUB'})
                                      </span>
                                      {app.payment.razorpayPaymentId && (
                                        <span className="font-mono text-[10px] text-slate-400 truncate max-w-full">
                                          {app.payment.razorpayPaymentId}
                                        </span>
                                      )}
                                    </>
                                  ) : (
                                    <span className="inline-flex items-center gap-1 bg-amber-50 text-amber-700 border border-amber-200 text-[10px] font-black px-2 py-0.5 rounded-full">
                                      <Clock className="w-3 h-3 shrink-0" />
                                      PAYMENT PENDING
                                    </span>
                                  )}
                                </div>
                              </div>
                            </div>

                            {/* Confirm & Delete Action Buttons (from Image 2) */}
                            <div className="flex items-center gap-2 pt-2 border-t border-slate-200/60">
                              <button
                                onClick={() => handleApproveCreator(app.id)}
                                className="flex-1 bg-blue-600 hover:bg-blue-700 text-white font-black text-xs py-2 px-3 rounded-xl transition-all shadow-sm flex items-center justify-center gap-1.5"
                              >
                                <Check className="w-3.5 h-3.5" />
                                Confirm & Make Live
                              </button>
                              <button
                                onClick={() => {
                                  setRejectingAppId(app.id);
                                  setSelectedKycApp(app);
                                }}
                                className="bg-slate-200 hover:bg-rose-100 hover:text-rose-700 text-slate-700 font-bold text-xs py-2 px-3 rounded-xl transition-all"
                              >
                                Delete
                              </button>
                            </div>
                          </div>
                        ))
                      ) : (
                        <div className="p-8 text-center bg-slate-50 rounded-2xl border border-dashed border-slate-200">
                          <CheckCircle2 className="w-10 h-10 text-emerald-500 mx-auto mb-2" />
                          <p className="text-xs font-black text-slate-800">All Caught Up!</p>
                          <p className="text-[11px] text-slate-400 mt-1">
                            No pending creator approvals. When users apply from the mobile app, their requests appear here for one-click approval!
                          </p>
                        </div>
                      )}
                    </div>
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 2: USERS MANAGEMENT (Full User Directory matching Image 5) */}
          {activeMenu === 'users' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              {/* Header */}
              <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">User Management</h3>
                  <p className="text-xs font-semibold text-slate-400">Manage real registered accounts, wallet balances, and access</p>
                </div>
                <div className="flex items-center gap-3">
                  <select
                    value={userRoleFilter}
                    onChange={(e) => setUserRoleFilter(e.target.value)}
                    className="bg-white border border-slate-200 text-xs font-bold text-slate-700 rounded-xl px-3 py-2 focus:outline-none"
                  >
                    <option value="ALL">All Roles ({usersList.length})</option>
                    <option value="CREATORS">Creators Only</option>
                    <option value="USERS">Standard Users</option>
                  </select>
                </div>
              </div>

              {/* Users Table */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm overflow-hidden">
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">User Details</th>
                        <th className="pb-3 px-4">Role</th>
                        <th className="pb-3 px-4">Profile</th>
                        <th className="pb-3 px-4">Wallet Balance</th>
                        <th className="pb-3 px-4">Status</th>
                        <th className="pb-3 px-4 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {filteredUsers.length > 0 ? (
                        filteredUsers.map((u) => (
                          <tr key={u.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-4 px-4">
                              <div className="flex items-center gap-3.5">
                                <AvatarImage
                                  src={u.avatarUrl}
                                  alt={u.name}
                                  className="w-11 h-11 rounded-full object-cover ring-2 ring-slate-100 shadow-sm"
                                />
                                <div>
                                  <p className="font-black text-slate-900 text-sm">{u.name}</p>
                                  <p className="text-[11px] text-slate-400 font-mono">ID: {u.id.substring(0, 8)}...</p>
                                  <p className="text-[11px] text-slate-500">{u.phone || u.email || 'No contact provided'}</p>
                                </div>
                              </div>
                            </td>
                            <td className="py-4 px-4">
                              <span
                                className={`text-[11px] font-black px-2.5 py-0.5 rounded-md ${u.isCreator
                                    ? 'bg-amber-50 text-amber-800 border border-amber-200'
                                    : 'bg-slate-100 text-slate-700'
                                  }`}
                              >
                                {u.isCreator ? 'CREATOR' : 'USER'}
                              </span>
                            </td>
                            <td className="py-4 px-4">
                              <div className="space-y-1">
                                <span
                                  className={`text-[10px] font-black px-2 py-0.5 rounded-full ${
                                    u.isPublished
                                      ? 'bg-emerald-100 text-emerald-800'
                                      : 'bg-amber-100 text-amber-800'
                                  }`}
                                >
                                  {u.isPublished ? 'Published' : 'Unpublished'}
                                </span>
                                <p className="text-[11px] text-slate-500 font-semibold">
                                  {u.photoCount ?? 0}/6 photos · {u.profileCompleteness ?? 0}%
                                </p>
                              </div>
                            </td>
                            <td className="py-4 px-4 font-black text-slate-900 text-sm">
                              {u.walletBalance} Diamonds
                            </td>
                            <td className="py-4 px-4">
                              <span
                                className={`text-[11px] font-bold px-2.5 py-0.5 rounded-full ${u.isActive ? 'bg-emerald-100 text-emerald-800' : 'bg-rose-100 text-rose-800'
                                  }`}
                              >
                                {u.isActive ? 'Active' : 'Blocked'}
                              </span>
                            </td>
                            <td className="py-4 px-4 text-right">
                              <div className="flex items-center justify-end gap-2">
                                <button
                                  onClick={() => handleToggleUserBlock(u.id)}
                                  className={`px-3.5 py-1.5 rounded-xl text-xs font-bold transition-all ${u.isActive
                                      ? 'bg-rose-50 text-rose-600 hover:bg-rose-100'
                                      : 'bg-emerald-50 text-emerald-600 hover:bg-emerald-100'
                                    }`}
                                >
                                  {u.isActive ? 'Block User' : 'Unblock User'}
                                </button>
                                <button
                                  onClick={() => setDeletingUser({ id: u.id, name: u.name })}
                                  title="Permanently Delete Account from DB"
                                  className="px-3 py-1.5 rounded-xl text-xs font-bold text-rose-600 bg-rose-50 hover:bg-rose-100 border border-rose-200/70 transition-all inline-flex items-center gap-1"
                                >
                                  <Trash2 className="w-3.5 h-3.5" />
                                  <span>Delete</span>
                                </button>
                              </div>
                            </td>
                          </tr>
                        ))
                      ) : (
                        <tr>
                          <td colSpan={6} className="py-12 text-center text-slate-400 font-semibold">
                            No users found matching your search.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 3: CREATORS MANAGEMENT (KYC Queue, Directory, Direct Onboard) */}
          {activeMenu === 'creators' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">Creator Management</h3>
                  <p className="text-xs font-semibold text-slate-400">Review incoming KYC applications and manage live creators</p>
                </div>

                <div className="flex bg-white p-1 rounded-2xl border border-slate-200 text-xs font-extrabold shadow-sm">
                  <button
                    onClick={() => setCreatorSubTab('pending')}
                    className={`px-4 py-2 rounded-xl transition-all flex items-center gap-2 ${creatorSubTab === 'pending' ? 'bg-black text-white shadow-sm' : 'text-slate-500 hover:text-black'
                      }`}
                  >
                    <span>Verification Queue</span>
                    {pendingApps.length > 0 && (
                      <span className="bg-rose-500 text-white text-[10px] px-1.5 py-0.2 rounded-full">
                        {pendingApps.length}
                      </span>
                    )}
                  </button>
                  <button
                    onClick={() => setCreatorSubTab('directory')}
                    className={`px-4 py-2 rounded-xl transition-all ${creatorSubTab === 'directory' ? 'bg-black text-white shadow-sm' : 'text-slate-500 hover:text-black'
                      }`}
                  >
                    Live Creators ({creatorsList.length})
                  </button>
                  <button
                    onClick={() => {
                      setCreatorFormError('');
                      setCreatorSubTab('add');
                    }}
                    className={`px-4 py-2 rounded-xl transition-all flex items-center gap-1.5 ${creatorSubTab === 'add' ? 'bg-black text-white shadow-sm' : 'text-slate-500 hover:text-black'
                      }`}
                  >
                    <Plus className="w-3.5 h-3.5" />
                    <span>Add Creator</span>
                  </button>
                </div>
              </div>

              {/* Sub-tab 1: Pending Verification Queue */}
              {creatorSubTab === 'pending' && (
                <div className="space-y-4">
                  {pendingApps.length > 0 ? (
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                      {pendingApps.map((app) => (
                        <div
                          key={app.id}
                          className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm space-y-4"
                        >
                          <div className="flex items-start gap-4">
                            <AvatarImage
                              src={app.photoUrl}
                              alt={app.legalName}
                              className="w-16 h-16 rounded-2xl object-cover ring-2 ring-slate-100 shadow-md"
                            />
                            <div className="flex-1">
                              <h4 className="text-base font-black text-slate-900">{app.legalName}</h4>
                              <p className="text-xs font-bold text-slate-500">{app.profession}</p>
                              <div className="flex flex-wrap gap-2 mt-2">
                                <span className="bg-indigo-50 text-indigo-700 text-[10px] font-black px-2 py-0.5 rounded-md">
                                  {app.subscriptionPlan}
                                </span>
                                <span className="bg-slate-100 text-slate-600 text-[10px] font-bold px-2 py-0.5 rounded-md">
                                  Age: {app.age}
                                </span>
                                <span className="bg-emerald-50 text-emerald-700 text-[10px] font-bold px-2 py-0.5 rounded-md">
                                  UPI: {app.payoutUpiId || 'Not set'}
                                </span>
                                {app.payment?.status === 'PAID' ? (
                                  <span className="inline-flex items-center gap-1 bg-emerald-50 text-emerald-700 border border-emerald-200 text-[10px] font-black px-2 py-0.5 rounded-full">
                                    <CheckCircle2 className="w-3 h-3 shrink-0" />
                                    PAID • ₹{app.payment.amountInr} ({app.payment.plan || 'SUB'})
                                  </span>
                                ) : (
                                  <span className="inline-flex items-center gap-1 bg-amber-50 text-amber-700 border border-amber-200 text-[10px] font-black px-2 py-0.5 rounded-full">
                                    <Clock className="w-3 h-3 shrink-0" />
                                    PAYMENT PENDING
                                  </span>
                                )}
                              </div>
                              {app.payment?.status === 'PAID' && app.payment.razorpayPaymentId && (
                                <p className="font-mono text-[10px] text-slate-400 mt-1.5">
                                  {app.payment.razorpayPaymentId}
                                </p>
                              )}
                            </div>
                          </div>

                          <div className="bg-slate-50 p-3.5 rounded-2xl border border-slate-200/60 text-xs space-y-1.5">
                            <p className="text-slate-500">
                              <span className="font-bold text-slate-700">Bio:</span> {app.bio || 'No bio provided'}
                            </p>
                            <p className="text-slate-500">
                              <span className="font-bold text-slate-700">Govt ID:</span> {app.govtIdType} (Verified in form)
                            </p>
                            <p className="text-slate-500">
                              <span className="font-bold text-slate-700">Requested Rate:</span> {app.videoCallPrice} Coins/min
                            </p>
                          </div>

                          <div className="flex items-center gap-3 pt-2">
                            <button
                              onClick={() => handleApproveCreator(app.id)}
                              className="flex-1 bg-black hover:bg-slate-800 text-white font-black text-xs py-2.5 px-4 rounded-xl transition-all shadow-md flex items-center justify-center gap-2"
                            >
                              <Check className="w-4 h-4 text-emerald-400" />
                              <span>Approve & Publish Live</span>
                            </button>
                            <button
                              onClick={() => {
                                setRejectingAppId(app.id);
                                setSelectedKycApp(app);
                              }}
                              className="bg-rose-50 hover:bg-rose-100 text-rose-600 font-black text-xs py-2.5 px-4 rounded-xl transition-all"
                            >
                              Reject
                            </button>
                          </div>
                        </div>
                      ))}
                    </div>
                  ) : (
                    <div className="bg-white rounded-3xl p-12 text-center border border-slate-200/80 shadow-sm max-w-lg mx-auto">
                      <CheckCircle2 className="w-12 h-12 text-emerald-500 mx-auto mb-3" />
                      <h4 className="text-base font-black text-slate-900">Zero Pending Applications</h4>
                      <p className="text-xs font-semibold text-slate-400 mt-1">
                        All creator requests have been verified. When new users tap "Become a Creator" in the app, their requests will appear here instantly!
                      </p>
                    </div>
                  )}
                </div>
              )}

              {/* Sub-tab 2: Live Creators Directory */}
              {creatorSubTab === 'directory' && (
                <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm space-y-4">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="flex flex-wrap items-center gap-2.5">
                      <input
                        type="text"
                        value={creatorSearchQuery}
                        onChange={(e) => {
                          setCreatorSearchQuery(e.target.value);
                          setCreatorPage(1);
                        }}
                        placeholder="Search by name, phone, email, category..."
                        className="bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-semibold text-slate-800 w-64"
                      />
                      <select
                        value={creatorStatusFilter}
                        onChange={(e) => {
                          setCreatorStatusFilter(e.target.value as 'ALL' | 'ACTIVE' | 'INACTIVE');
                          setCreatorPage(1);
                        }}
                        className="bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold text-slate-700"
                      >
                        <option value="ALL">All Status ({creatorsList.length})</option>
                        <option value="ACTIVE">Active Only</option>
                        <option value="INACTIVE">Inactive Only</option>
                      </select>
                    </div>
                    <button
                      onClick={() => {
                        setCreatorFormError('');
                        setCreatorSubTab('add');
                      }}
                      className="bg-black hover:bg-slate-800 text-white text-xs font-black px-4 py-2 rounded-xl flex items-center gap-1.5"
                    >
                      <Plus className="w-3.5 h-3.5" />
                      <span>Add Creator</span>
                    </button>
                  </div>

                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-xs">
                      <thead>
                        <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                          <th className="pb-3 px-4">Creator Profile</th>
                          <th className="pb-3 px-4">Rates</th>
                          <th className="pb-3 px-4">Online Status</th>
                          <th className="pb-3 px-4">Status</th>
                          <th className="pb-3 px-4 text-right">Actions</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {paginatedCreators.map((c) => (
                          <tr key={c.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-4 px-4">
                              <div className="flex items-center gap-3.5">
                                <AvatarImage
                                  src={c.photoUrl}
                                  alt={c.name}
                                  className="w-12 h-12 rounded-full object-cover ring-2 ring-slate-100 shadow-sm"
                                />
                                <div>
                                  <p className="font-black text-slate-900 text-sm">{c.name}</p>
                                  <p className="text-[11px] text-slate-500">{c.profession} • Age {c.age}</p>
                                  <p className="text-[11px] text-slate-400">{c.phone || c.email}</p>
                                </div>
                              </div>
                            </td>
                            <td className="py-4 px-4">
                              <p className="font-extrabold text-slate-900">{c.videoCallPrice} Coins/min (Video)</p>
                              <p className="text-[11px] text-slate-400">{c.voiceCallPrice} Coins/min (Voice)</p>
                            </td>
                            <td className="py-4 px-4">
                              <span
                                className={`text-[10px] font-black px-2.5 py-0.5 rounded-full ${c.isOnline ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-100 text-slate-600'
                                  }`}
                              >
                                {c.isOnline ? 'Online' : 'Offline'}
                              </span>
                            </td>
                            <td className="py-4 px-4">
                              <span
                                className={`text-[10px] font-black px-2.5 py-0.5 rounded-full ${c.isActive ? 'bg-indigo-100 text-indigo-800' : 'bg-rose-100 text-rose-800'
                                  }`}
                              >
                                {c.isActive ? 'Active' : 'Inactive'}
                              </span>
                            </td>
                            <td className="py-4 px-4 text-right space-x-2">
                              <button
                                onClick={() =>
                                  setEditingCreator({
                                    id: c.id,
                                    name: c.name,
                                    upiId: c.upiId || '',
                                    bio: c.bio || '',
                                    category: c.category || c.profession || 'Lifestyle & Dating',
                                    languages: c.languages || ['English', 'Tamil'],
                                    videoCallPrice: c.videoCallPrice,
                                    photoUrl: c.photoUrl || '',
                                    isActive: c.isActive,
                                  })
                                }
                                className="px-3 py-1 rounded-xl text-xs font-bold bg-slate-100 text-slate-800 hover:bg-slate-200 transition-all"
                              >
                                Edit
                              </button>
                              <button
                                onClick={() =>
                                  setEditingCreatorRates({
                                    id: c.id,
                                    name: c.name,
                                    videoCallPrice: c.videoCallPrice,
                                    voiceCallPrice: c.voiceCallPrice,
                                  })
                                }
                                className="px-3 py-1 rounded-xl text-xs font-bold bg-teal-50 text-teal-700 hover:bg-teal-100 transition-all"
                              >
                                Edit Rates
                              </button>
                              <button
                                onClick={() =>
                                  setConfirmToggleCreator({
                                    id: c.id,
                                    name: c.name,
                                    currentActive: c.isActive,
                                  })
                                }
                                className={`px-3 py-1 rounded-xl text-xs font-bold transition-all ${c.isActive ? 'bg-amber-50 text-amber-700 hover:bg-amber-100' : 'bg-emerald-50 text-emerald-700 hover:bg-emerald-100'
                                  }`}
                              >
                                {c.isActive ? 'Deactivate' : 'Activate'}
                              </button>
                            </td>
                          </tr>
                        ))}
                        {paginatedCreators.length === 0 && (
                          <tr>
                            <td colSpan={5} className="py-10 text-center text-slate-400 font-semibold">
                              No creators match your search/filter.
                            </td>
                          </tr>
                        )}
                      </tbody>
                    </table>
                  </div>

                  {creatorTotalPages > 1 && (
                    <div className="flex items-center justify-between pt-2 text-xs font-bold text-slate-500">
                      <span>
                        Page {creatorPage} of {creatorTotalPages} ({filteredCreators.length} creators)
                      </span>
                      <div className="flex items-center gap-2">
                        <button
                          disabled={creatorPage <= 1}
                          onClick={() => setCreatorPage((p) => Math.max(1, p - 1))}
                          className="px-3 py-1.5 rounded-xl border border-slate-200 disabled:opacity-40"
                        >
                          Prev
                        </button>
                        <button
                          disabled={creatorPage >= creatorTotalPages}
                          onClick={() => setCreatorPage((p) => Math.min(creatorTotalPages, p + 1))}
                          className="px-3 py-1.5 rounded-xl border border-slate-200 disabled:opacity-40"
                        >
                          Next
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              )}

              {/* Sub-tab 3: Add Creator Form */}
              {creatorSubTab === 'add' && (
                <div className="bg-white rounded-3xl p-8 border border-slate-200/80 shadow-sm max-w-2xl mx-auto">
                  <h4 className="text-lg font-black text-slate-900 mb-1">Add New Creator</h4>
                  <p className="text-xs text-slate-400 mb-6">
                    Creates a verified Creator account &amp; wallet in one transaction. Creator logs in with the exact phone/email below.
                  </p>

                  {creatorFormError && (
                    <div className="mb-4 p-3 rounded-xl bg-rose-50 border border-rose-200 text-rose-700 text-xs font-bold">
                      {creatorFormError}
                    </div>
                  )}

                  <form onSubmit={handleDirectCreate} className="space-y-4">
                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                      <div>
                        <label className="text-xs font-bold text-slate-700 mb-1 block">Full Name * (2-60 chars)</label>
                        <input
                          type="text"
                          required
                          minLength={2}
                          maxLength={60}
                          value={newCreatorForm.name}
                          onChange={(e) => setNewCreatorForm({ ...newCreatorForm, name: e.target.value })}
                          placeholder="e.g. Ananya Sharma"
                          className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                        />
                      </div>
                      <div>
                        <label className="text-xs font-bold text-slate-700 mb-1 block">Phone * (+91, 10 digits)</label>
                        <input
                          type="tel"
                          required
                          value={newCreatorForm.phone}
                          onChange={(e) => setNewCreatorForm({ ...newCreatorForm, phone: e.target.value })}
                          placeholder="+919876543210"
                          className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                        />
                      </div>
                    </div>

                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                      <div>
                        <label className="text-xs font-bold text-slate-700 mb-1 block">Email (Optional)</label>
                        <input
                          type="email"
                          value={newCreatorForm.email}
                          onChange={(e) => setNewCreatorForm({ ...newCreatorForm, email: e.target.value })}
                          placeholder="creator@example.com"
                          className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                        />
                      </div>
                      <div>
                        <label className="text-xs font-bold text-slate-700 mb-1 block">Payout UPI ID * (name@bank)</label>
                        <input
                          type="text"
                          required
                          value={newCreatorForm.upiId}
                          onChange={(e) => setNewCreatorForm({ ...newCreatorForm, upiId: e.target.value })}
                          placeholder="name@okaxis"
                          className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                        />
                      </div>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-700 mb-1 block">Category</label>
                      <select
                        value={newCreatorForm.profession}
                        onChange={(e) => setNewCreatorForm({ ...newCreatorForm, profession: e.target.value })}
                        className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                      >
                        {CREATOR_CATEGORIES.map((cat) => (
                          <option key={cat} value={cat}>{cat}</option>
                        ))}
                      </select>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-700 mb-1.5 block">Languages</label>
                      <div className="flex flex-wrap gap-2">
                        {CREATOR_LANGUAGES.map((lang) => {
                          const selected = newCreatorForm.languages.includes(lang);
                          return (
                            <button
                              type="button"
                              key={lang}
                              onClick={() =>
                                setNewCreatorForm((prev) => ({
                                  ...prev,
                                  languages: selected
                                    ? prev.languages.filter((l) => l !== lang)
                                    : [...prev.languages, lang],
                                }))
                              }
                              className={`px-3 py-1 rounded-full text-xs font-bold border transition-all ${selected ? 'bg-black text-white border-black' : 'bg-slate-50 text-slate-600 border-slate-200'}`}
                            >
                              {lang}
                            </button>
                          );
                        })}
                      </div>
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-700 mb-1 block">Profile Photo (JPG/PNG, max 2 MB, Optional)</label>
                      <div className="flex flex-wrap items-center gap-3">
                        <input
                          type="file"
                          accept="image/jpeg,image/png"
                          disabled={isUploadingCreatorPhoto}
                          onChange={(e) => {
                            const f = e.target.files?.[0];
                            if (f) {
                              handleCreatorPhotoUpload(f, (url) =>
                                setNewCreatorForm((prev) => ({ ...prev, photoUrl: url })),
                              );
                            }
                          }}
                          className="text-xs text-slate-600"
                        />
                        {isUploadingCreatorPhoto && <span className="text-xs font-bold text-teal-700">Uploading...</span>}
                      </div>
                      <input
                        type="url"
                        placeholder="Or paste photo URL (https://...)"
                        value={newCreatorForm.photoUrl}
                        onChange={(e) => setNewCreatorForm({ ...newCreatorForm, photoUrl: e.target.value })}
                        className="mt-2 w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                      />
                    </div>

                    <div>
                      <label className="text-xs font-bold text-slate-700 mb-1 block">Bio (Max 300 chars)</label>
                      <textarea
                        rows={2}
                        maxLength={300}
                        value={newCreatorForm.bio}
                        onChange={(e) => setNewCreatorForm({ ...newCreatorForm, bio: e.target.value })}
                        className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2 text-xs font-bold text-slate-800"
                      />
                    </div>

                    <div className="flex items-center justify-between bg-slate-50 border border-slate-200 rounded-xl px-4 py-2.5">
                      <span className="text-xs font-bold text-slate-700">Creator Status *</span>
                      <select
                        value={newCreatorForm.isActive ? 'ACTIVE' : 'INACTIVE'}
                        onChange={(e) => setNewCreatorForm({ ...newCreatorForm, isActive: e.target.value === 'ACTIVE' })}
                        className="bg-white border border-slate-200 rounded-lg px-3 py-1 text-xs font-bold text-slate-800"
                      >
                        <option value="ACTIVE">Active (Live on App)</option>
                        <option value="INACTIVE">Inactive (Hidden)</option>
                      </select>
                    </div>

                    <button
                      type="submit"
                      disabled={isCreatingCreator || isUploadingCreatorPhoto}
                      className="w-full bg-black hover:bg-slate-800 disabled:opacity-50 text-white font-black text-xs py-3 rounded-xl transition-all mt-4"
                    >
                      {isCreatingCreator ? 'Saving Creator...' : 'Save & Publish Creator'}
                    </button>
                  </form>
                </div>
              )}
            </div>
          )}

          {/* VIEW 4: STORE, COIN PACKS & REVENUE */}
          {activeMenu === 'wallet' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">Store, Coin Packs & Revenue</h3>
                  <p className="text-xs font-semibold text-slate-400">Manage coin packages, ledger revenue summary, and wallet transactions</p>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                  <input
                    type="date"
                    value={revDateFrom}
                    onChange={(e) => setRevDateFrom(e.target.value)}
                    className="bg-white border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold text-slate-700"
                  />
                  <span className="text-xs text-slate-400 font-bold">to</span>
                  <input
                    type="date"
                    value={revDateTo}
                    onChange={(e) => setRevDateTo(e.target.value)}
                    className="bg-white border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold text-slate-700"
                  />
                  <button
                    onClick={loadDashboardData}
                    className="bg-black text-white text-xs font-black px-3.5 py-1.5 rounded-xl hover:bg-slate-800"
                  >
                    Filter
                  </button>
                  {(revDateFrom || revDateTo) && (
                    <button
                      onClick={() => {
                        setRevDateFrom('');
                        setRevDateTo('');
                      }}
                      className="bg-slate-100 text-slate-700 text-xs font-bold px-3 py-1.5 rounded-xl hover:bg-slate-200"
                    >
                      Clear
                    </button>
                  )}
                </div>
              </div>

              {/* Ledger Revenue Summary */}
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Coin Purchases Revenue</p>
                  <p className="text-2xl font-black text-slate-900 mt-1">
                    ₹{((revenueSummary?.coinPurchaseTotalPaise ?? 0) / 100).toFixed(2)}
                  </p>
                  <p className="text-xs font-semibold text-emerald-600 mt-1">
                    {revenueSummary?.coinPurchaseCoins ?? 0} Coins · {revenueSummary?.coinPurchaseCount ?? 0} orders
                  </p>
                </div>

                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Creator Subscriptions</p>
                  <p className="text-2xl font-black text-slate-900 mt-1">
                    ₹{((revenueSummary?.creatorSubscriptionTotalPaise ?? 0) / 100).toFixed(2)}
                  </p>
                  <p className="text-xs font-semibold text-indigo-600 mt-1">
                    {revenueSummary?.creatorSubscriptionCount ?? 0} paid subscriptions
                  </p>
                </div>

                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Call Commission Earned</p>
                  <p className="text-2xl font-black text-slate-900 mt-1">
                    {revenueSummary?.commissionCoins ?? 0} Coins
                  </p>
                  <p className="text-xs font-semibold text-slate-500 mt-1">
                    Across {revenueSummary?.commissionCount ?? 0} billed minutes
                  </p>
                </div>

                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Pending Payouts</p>
                  <p className="text-2xl font-black text-amber-600 mt-1">
                    ₹{((revenueSummary?.pendingPayoutsPaise ?? 0) / 100).toFixed(2)}
                  </p>
                  <p className="text-xs font-semibold text-slate-500 mt-1">
                    {revenueSummary?.pendingPayoutsCount ?? 0} requests awaiting UTR
                  </p>
                </div>

                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Paid Payouts</p>
                  <p className="text-2xl font-black text-emerald-600 mt-1">
                    ₹{((revenueSummary?.paidPayoutsPaise ?? 0) / 100).toFixed(2)}
                  </p>
                  <p className="text-xs font-semibold text-slate-500 mt-1">
                    {revenueSummary?.paidPayoutsCount ?? 0} settled withdrawals
                  </p>
                </div>

                <div className="bg-white rounded-3xl p-5 border border-slate-200/80 shadow-sm">
                  <p className="text-[11px] font-bold text-slate-400 uppercase tracking-wider">Total Creator Balances</p>
                  <p className="text-2xl font-black text-slate-900 mt-1">
                    {revenueSummary?.totalCreatorBalancesCoins ?? 0} Coins
                  </p>
                  <p className="text-xs font-semibold text-slate-500 mt-1">
                    Held across all creator wallets
                  </p>
                </div>
              </div>

              {/* Coin Packs CRUD */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="flex flex-wrap items-center justify-between gap-3 mb-4">
                  <div>
                    <h4 className="text-base font-black text-slate-900">Coin Packs ({coinPacks.filter((p) => p.isActive).length}/6 Active)</h4>
                    <p className="text-[11px] font-semibold text-slate-400">Synced live to app /api/v1/config (max 6 active packs allowed)</p>
                  </div>
                  <button
                    onClick={() => {
                      setEditingPack(null);
                      setPackForm({
                        name: '',
                        priceInr: 99,
                        coins: 105,
                        bonusLabel: '5% Bonus',
                        isActive: true,
                        showOnHome: true,
                        sortOrder: coinPacks.length,
                      });
                      setPackModalOpen(true);
                    }}
                    className="bg-black hover:bg-slate-800 text-white text-xs font-black px-4 py-2 rounded-xl flex items-center gap-1.5"
                  >
                    <Plus className="w-4 h-4" />
                    <span>Add Coin Pack</span>
                  </button>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-3">Order</th>
                        <th className="pb-3 px-3">Name</th>
                        <th className="pb-3 px-3">Price</th>
                        <th className="pb-3 px-3">Coins</th>
                        <th className="pb-3 px-3">Bonus Label</th>
                        <th className="pb-3 px-3">Active</th>
                        <th className="pb-3 px-3">Show On Home</th>
                        <th className="pb-3 px-3 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {coinPacks.map((pkg) => (
                        <tr key={pkg.id} className="hover:bg-slate-50/70 transition-all">
                          <td className="py-3 px-3 font-mono text-slate-500">#{pkg.sortOrder}</td>
                          <td className="py-3 px-3 font-black text-slate-900">{pkg.name}</td>
                          <td className="py-3 px-3 font-black text-indigo-600">₹{pkg.priceInr}</td>
                          <td className="py-3 px-3 font-bold text-slate-800">{pkg.coins}</td>
                          <td className="py-3 px-3">
                            {pkg.bonusLabel ? (
                              <span className="bg-amber-50 text-amber-700 text-[10px] font-bold px-2 py-0.5 rounded-md">
                                {pkg.bonusLabel}
                              </span>
                            ) : (
                              <span className="text-slate-400">-</span>
                            )}
                          </td>
                          <td className="py-3 px-3">
                            <button
                              onClick={() => handleToggleCoinPack(pkg, 'isActive')}
                              className={`text-[10px] font-black px-2.5 py-1 rounded-full ${
                                pkg.isActive ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-100 text-slate-500'
                              }`}
                            >
                              {pkg.isActive ? 'Active' : 'Disabled'}
                            </button>
                          </td>
                          <td className="py-3 px-3">
                            <button
                              onClick={() => handleToggleCoinPack(pkg, 'showOnHome')}
                              className={`text-[10px] font-black px-2.5 py-1 rounded-full ${
                                pkg.showOnHome ? 'bg-indigo-100 text-indigo-800' : 'bg-slate-100 text-slate-500'
                              }`}
                            >
                              {pkg.showOnHome ? 'Home' : 'More'}
                            </button>
                          </td>
                          <td className="py-3 px-3 text-right space-x-2">
                            <button
                              onClick={() => {
                                setEditingPack(pkg);
                                setPackForm({
                                  name: pkg.name,
                                  priceInr: pkg.priceInr,
                                  coins: pkg.coins,
                                  bonusLabel: pkg.bonusLabel || '',
                                  isActive: pkg.isActive,
                                  showOnHome: pkg.showOnHome,
                                  sortOrder: pkg.sortOrder,
                                });
                                setPackModalOpen(true);
                              }}
                              className="text-xs font-bold text-indigo-600 hover:underline"
                            >
                              Edit
                            </button>
                            <button
                              onClick={() => handleDeleteCoinPack(pkg.id)}
                              className="text-xs font-bold text-rose-600 hover:underline"
                            >
                              Delete
                            </button>
                          </td>
                        </tr>
                      ))}
                      {coinPacks.length === 0 && (
                        <tr>
                          <td colSpan={8} className="py-8 text-center text-slate-400 font-semibold">
                            No coin packs configured.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>

              {/* Transactions Ledger */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="flex items-center justify-between mb-4">
                  <h4 className="text-base font-black text-slate-900">Wallet Ledger Transactions</h4>
                  <button
                    onClick={handleExportTransactionsCsv}
                    className="bg-slate-100 hover:bg-slate-200 text-slate-800 text-xs font-black px-3.5 py-1.5 rounded-xl"
                  >
                    Export CSV
                  </button>
                </div>
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">User</th>
                        <th className="pb-3 px-4">Amount</th>
                        <th className="pb-3 px-4">Type</th>
                        <th className="pb-3 px-4">Status</th>
                        <th className="pb-3 px-4 text-right">Date</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {allTxns.length > 0 ? (
                        allTxns.slice(0, 50).map((t) => (
                          <tr key={t.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-3 px-4">
                              <p className="font-bold text-slate-900">{t.userName || 'Customer'}</p>
                              <p className="text-[10px] text-slate-400 font-mono">TXN: {t.id.substring(0, 8)}</p>
                            </td>
                            <td className="py-3 px-4 font-black text-slate-900">
                              {t.coins} Coins (₹{t.amountInr})
                            </td>
                            <td className="py-3 px-4">
                              <span className="bg-slate-100 text-slate-700 text-[10px] font-bold px-2 py-0.5 rounded-md">
                                {t.type}
                              </span>
                            </td>
                            <td className="py-3 px-4">
                              <span className="bg-emerald-100 text-emerald-800 text-[10px] font-bold px-2 py-0.5 rounded-full">
                                {t.status}
                              </span>
                            </td>
                            <td className="py-3 px-4 text-right text-[11px] text-slate-400">
                              {new Date(t.createdAt).toLocaleDateString()}
                            </td>
                          </tr>
                        ))
                      ) : (
                        <tr>
                          <td colSpan={5} className="py-8 text-center text-slate-400 font-semibold">
                            No wallet transactions yet.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 4B: CREATOR PAYOUTS */}
          {activeMenu === 'payouts' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">Creator Payouts</h3>
                  <p className="text-xs font-semibold text-slate-400">Review withdrawal requests, record UTRs, or reject with instant coin refund</p>
                </div>
                <div className="flex items-center gap-2 bg-white p-1 rounded-2xl border border-slate-200">
                  {(['ALL', 'PENDING', 'PAID', 'REJECTED'] as const).map((statusTab) => (
                    <button
                      key={statusTab}
                      onClick={() => setPayoutFilter(statusTab)}
                      className={`px-3.5 py-1.5 rounded-xl text-xs font-black transition-all ${
                        payoutFilter === statusTab ? 'bg-black text-white' : 'text-slate-500 hover:text-black'
                      }`}
                    >
                      {statusTab}
                    </button>
                  ))}
                </div>
              </div>

              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">Creator</th>
                        <th className="pb-3 px-4">UPI ID</th>
                        <th className="pb-3 px-4">Coins / Rate</th>
                        <th className="pb-3 px-4">Payout INR</th>
                        <th className="pb-3 px-4">Status</th>
                        <th className="pb-3 px-4">Reference / Reason</th>
                        <th className="pb-3 px-4 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {payouts
                        .filter((p) => payoutFilter === 'ALL' || p.status === payoutFilter)
                        .map((p) => (
                          <tr key={p.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-3.5 px-4">
                              <p className="font-bold text-slate-900">{p.creatorName}</p>
                              <p className="text-[10px] text-slate-400">{new Date(p.createdAt).toLocaleString()}</p>
                            </td>
                            <td className="py-3.5 px-4 font-mono font-bold text-slate-700">{p.upiId}</td>
                            <td className="py-3.5 px-4">
                              <span className="font-black text-slate-900">{p.coins}</span>
                              <span className="text-[10px] text-slate-400 ml-1">(@ ₹{p.rateSnapshot})</span>
                            </td>
                            <td className="py-3.5 px-4 font-black text-indigo-600">₹{p.amountInr}</td>
                            <td className="py-3.5 px-4">
                              <span
                                className={`text-[10px] font-black px-2.5 py-0.5 rounded-full ${
                                  p.status === 'PAID'
                                    ? 'bg-emerald-100 text-emerald-800'
                                    : p.status === 'REJECTED'
                                    ? 'bg-rose-100 text-rose-800'
                                    : 'bg-amber-100 text-amber-800'
                                }`}
                              >
                                {p.status}
                              </span>
                            </td>
                            <td className="py-3.5 px-4 text-[11px] text-slate-600">
                              {p.utr ? `UTR: ${p.utr}` : p.rejectReason ? `Reason: ${p.rejectReason}` : '-'}
                            </td>
                            <td className="py-3.5 px-4 text-right">
                              {p.status === 'PENDING' ? (
                                <div className="flex items-center justify-end gap-2">
                                  <button
                                    onClick={() => {
                                      setPayingPayout(p);
                                      setPayoutUtr('');
                                    }}
                                    className="bg-emerald-600 hover:bg-emerald-700 text-white text-[11px] font-black px-3 py-1.5 rounded-xl"
                                  >
                                    Mark Paid
                                  </button>
                                  <button
                                    onClick={() => {
                                      setRejectingPayout(p);
                                      setPayoutRejectReason('');
                                    }}
                                    className="bg-rose-50 hover:bg-rose-100 text-rose-600 text-[11px] font-black px-3 py-1.5 rounded-xl"
                                  >
                                    Reject
                                  </button>
                                </div>
                              ) : (
                                <span className="text-[10px] text-slate-400">
                                  {p.processedAt ? new Date(p.processedAt).toLocaleDateString() : 'Done'}
                                </span>
                              )}
                            </td>
                          </tr>
                        ))}
                      {payouts.filter((p) => payoutFilter === 'ALL' || p.status === payoutFilter).length === 0 && (
                        <tr>
                          <td colSpan={7} className="py-8 text-center text-slate-400 font-semibold">
                            No payout requests found.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 5: LIVE CALLS */}
          {activeMenu === 'calls' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div>
                <h3 className="text-2xl font-black text-slate-900">Live & Completed Calls</h3>
                <p className="text-xs font-semibold text-slate-400">Live video connection sessions and coin deductions</p>
              </div>

              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">Caller</th>
                        <th className="pb-3 px-4">Creator</th>
                        <th className="pb-3 px-4">Type</th>
                        <th className="pb-3 px-4">Duration</th>
                        <th className="pb-3 px-4">Coins Deducted</th>
                        <th className="pb-3 px-4 text-right">Status</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {allCalls.length > 0 ? (
                        allCalls.map((c) => (
                          <tr key={c.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-3.5 px-4 font-bold text-slate-900">{c.callerName}</td>
                            <td className="py-3.5 px-4 font-bold text-indigo-600">{c.creatorName}</td>
                            <td className="py-3.5 px-4 font-semibold text-slate-600">{c.callType}</td>
                            <td className="py-3.5 px-4 font-mono text-slate-600">{c.durationFormatted}</td>
                            <td className="py-3.5 px-4 font-black text-slate-900">{c.coins} Diamonds</td>
                            <td className="py-3.5 px-4 text-right">
                              <span className="bg-emerald-100 text-emerald-800 text-[10px] font-bold px-2 py-0.5 rounded-full">
                                {c.status}
                              </span>
                            </td>
                          </tr>
                        ))
                      ) : (
                        <tr>
                          <td colSpan={6} className="py-8 text-center text-slate-400 font-semibold">
                            No call sessions recorded yet.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 7: SAFETY REPORTS */}
          {activeMenu === 'reports' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">Safety Reports & Moderation</h3>
                  <p className="text-xs font-semibold text-slate-400">Review user/creator reports, inspect photos, warn, suspend, or remove photos</p>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                  <select
                    value={reportStatusFilter}
                    onChange={(e) => setReportStatusFilter(e.target.value as any)}
                    className="bg-white border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold"
                  >
                    <option value="ALL">All Statuses</option>
                    <option value="OPEN">OPEN</option>
                    <option value="REVIEWED">REVIEWED</option>
                    <option value="ACTIONED">ACTIONED</option>
                  </select>
                  <select
                    value={reportReasonFilter}
                    onChange={(e) => setReportReasonFilter(e.target.value)}
                    className="bg-white border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold"
                  >
                    <option value="ALL">All Reasons</option>
                    <option value="FAKE_PROFILE">FAKE_PROFILE</option>
                    <option value="INAPPROPRIATE_PHOTOS">INAPPROPRIATE_PHOTOS</option>
                    <option value="HARASSMENT">HARASSMENT</option>
                    <option value="UNDERAGE">UNDERAGE</option>
                    <option value="OFF_PLATFORM_CONTACT">OFF_PLATFORM_CONTACT</option>
                    <option value="SPAM">SPAM</option>
                    <option value="OTHER">OTHER</option>
                  </select>
                  <select
                    value={reportContextFilter}
                    onChange={(e) => setReportContextFilter(e.target.value as any)}
                    className="bg-white border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold"
                  >
                    <option value="ALL">All Contexts</option>
                    <option value="PROFILE">PROFILE</option>
                    <option value="CALL">CALL</option>
                  </select>
                </div>
              </div>

              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">Reported User</th>
                        <th className="pb-3 px-4">Reporter</th>
                        <th className="pb-3 px-4">Reason / Context</th>
                        <th className="pb-3 px-4">Note</th>
                        <th className="pb-3 px-4">Status</th>
                        <th className="pb-3 px-4 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {reports
                        .filter((r) => reportStatusFilter === 'ALL' || r.status === reportStatusFilter)
                        .filter((r) => reportReasonFilter === 'ALL' || r.reason === reportReasonFilter)
                        .filter((r) => reportContextFilter === 'ALL' || r.context === reportContextFilter)
                        .map((r) => (
                          <tr key={r.id} className="hover:bg-slate-50/70 transition-all">
                            <td className="py-3.5 px-4">
                              <p className="font-bold text-slate-900">{r.reportedUserName}</p>
                              <p className="text-[10px] text-slate-400">
                                {r.reportedUserPhotoCount}/6 photos · {r.reportedUserActive ? 'Active' : 'Suspended'}
                              </p>
                            </td>
                            <td className="py-3.5 px-4 font-semibold text-slate-700">{r.reporterName}</td>
                            <td className="py-3.5 px-4">
                              <span className="bg-rose-50 text-rose-700 text-[10px] font-black px-2 py-0.5 rounded-md">
                                {r.reason}
                              </span>
                              <span className="ml-1.5 text-[10px] font-bold text-slate-500">({r.context})</span>
                            </td>
                            <td className="py-3.5 px-4 text-slate-600 max-w-xs truncate">{r.note || '-'}</td>
                            <td className="py-3.5 px-4">
                              <span
                                className={`text-[10px] font-black px-2.5 py-0.5 rounded-full ${
                                  r.status === 'OPEN'
                                    ? 'bg-amber-100 text-amber-800'
                                    : r.status === 'ACTIONED'
                                    ? 'bg-rose-100 text-rose-800'
                                    : 'bg-slate-100 text-slate-700'
                                }`}
                              >
                                {r.status}
                              </span>
                            </td>
                            <td className="py-3.5 px-4 text-right">
                              <button
                                onClick={() => setSelectedReport(r)}
                                className="bg-black text-white text-[11px] font-black px-3 py-1.5 rounded-xl hover:bg-slate-800"
                              >
                                Inspect & Act
                              </button>
                            </td>
                          </tr>
                        ))}
                      {reports
                        .filter((r) => reportStatusFilter === 'ALL' || r.status === reportStatusFilter)
                        .filter((r) => reportReasonFilter === 'ALL' || r.reason === reportReasonFilter)
                        .filter((r) => reportContextFilter === 'ALL' || r.context === reportContextFilter)
                        .length === 0 && (
                        <tr>
                          <td colSpan={6} className="py-10 text-center text-slate-400 font-semibold">
                            No reports match the current filters.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 8: PUSH LOGS */}
          {activeMenu === 'push-logs' && (
            <div className="space-y-6 max-w-7xl mx-auto">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div>
                  <h3 className="text-2xl font-black text-slate-900">Push Notification Logs</h3>
                  <p className="text-xs font-semibold text-slate-400">Last 200 FCM push attempts & invalid token cleanup stats</p>
                </div>
                <div className="bg-white rounded-2xl px-4 py-2.5 border border-slate-200 shadow-sm">
                  <span className="text-[11px] font-bold text-slate-400 uppercase tracking-wider block">Tokens Removed (24h)</span>
                  <span className="text-lg font-black text-rose-600">{tokensRemoved24h}</span>
                </div>
              </div>

              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-slate-100 text-slate-400 font-extrabold uppercase tracking-wider text-[10px]">
                        <th className="pb-3 px-4">Type</th>
                        <th className="pb-3 px-4">User ID</th>
                        <th className="pb-3 px-4">Status</th>
                        <th className="pb-3 px-4">Tokens (Tried / Removed)</th>
                        <th className="pb-3 px-4">Error Code</th>
                        <th className="pb-3 px-4 text-right">Time</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {pushLogs.map((l) => (
                        <tr key={l.id} className="hover:bg-slate-50/70 transition-all">
                          <td className="py-3 px-4 font-black text-slate-900">{l.type}</td>
                          <td className="py-3 px-4 font-mono text-[11px] text-slate-600">{l.userId.substring(0, 8)}...</td>
                          <td className="py-3 px-4">
                            <span
                              className={`text-[10px] font-black px-2.5 py-0.5 rounded-full ${
                                l.status === 'SENT'
                                  ? 'bg-emerald-100 text-emerald-800'
                                  : l.status === 'SKIPPED'
                                  ? 'bg-amber-100 text-amber-800'
                                  : 'bg-rose-100 text-rose-800'
                              }`}
                            >
                              {l.status}
                            </span>
                          </td>
                          <td className="py-3 px-4 font-bold text-slate-700">
                            {l.tokensTried} / {l.tokensRemoved}
                          </td>
                          <td className="py-3 px-4 text-[11px] text-slate-500">{l.errorCode || '-'}</td>
                          <td className="py-3 px-4 text-right text-[11px] text-slate-400">
                            {new Date(l.createdAt).toLocaleString()}
                          </td>
                        </tr>
                      ))}
                      {pushLogs.length === 0 && (
                        <tr>
                          <td colSpan={6} className="py-10 text-center text-slate-400 font-semibold">
                            No push logs recorded yet.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* VIEW: CALL PRICING & ECONOMY (Dedicated Sidebar Tab) */}
          {activeMenu === 'economy' && !settingsDraft && (
            <div className="max-w-xl mx-auto bg-white rounded-3xl p-8 border border-slate-200/80 shadow-sm text-center space-y-4">
              <div className="w-10 h-10 mx-auto rounded-full border-4 border-slate-200 border-t-black animate-spin" />
              <div>
                <h3 className="text-lg font-black text-slate-900">Connecting to Backend...</h3>
                <p className="text-xs font-semibold text-slate-500 mt-1">
                  Loading live call pricing &amp; economy settings from Render. Free tier cold start can take 30–60s.
                </p>
              </div>
              <button
                type="button"
                onClick={loadDashboardData}
                className="bg-black hover:bg-slate-800 text-white font-black text-xs px-5 py-2.5 rounded-xl"
              >
                Retry Connection
              </button>
            </div>
          )}

          {activeMenu === 'economy' && settingsDraft && (
            <div className="space-y-6 max-w-4xl mx-auto">
              <div>
                <h3 className="text-2xl font-black text-slate-900">Call Pricing &amp; Economy</h3>
                <p className="text-xs font-semibold text-slate-400">
                  Custom call durations, coin amounts, and economy rules — updates reflect immediately in the mobile app
                </p>
              </div>

              {/* Live Editable Call Packages */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm space-y-4">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div>
                    <h4 className="text-sm font-black text-slate-900">Live Call Packages (Custom Time &amp; Coins)</h4>
                    <p className="text-[11px] text-slate-400">
                      Edit call durations (minutes) &amp; coin amounts shown in the app · Split: {settingsDraft.creatorSharePercent}% Creator / {settingsDraft.commissionPercent}% Admin
                    </p>
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        const current = settingsDraft.callPackages && settingsDraft.callPackages.length > 0
                          ? settingsDraft.callPackages
                          : [{ minutes: 3, coins: 300 }, { minutes: 5, coins: 500 }, { minutes: 10, coins: 1000 }];
                        if (current.length >= 6) {
                          showToast('Maximum 6 call packages allowed');
                          return;
                        }
                        setSettingsDraft({
                          ...settingsDraft,
                          callPackages: [...current, { minutes: 15, coins: 1500 }],
                        });
                      }}
                      className="bg-slate-100 hover:bg-slate-200 text-slate-800 font-bold text-xs px-3.5 py-2 rounded-xl"
                    >
                      + Add Package
                    </button>
                    <button
                      type="button"
                      onClick={() => handleUpdateSettings(settingsDraft)}
                      className="bg-black hover:bg-slate-800 text-white font-black text-xs px-5 py-2 rounded-xl transition-all"
                    >
                      Save &amp; Sync to App
                    </button>
                  </div>
                </div>

                <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                  {(settingsDraft.callPackages && settingsDraft.callPackages.length > 0
                    ? settingsDraft.callPackages
                    : [{ minutes: 3, coins: 300 }, { minutes: 5, coins: 500 }, { minutes: 10, coins: 1000 }]
                  ).map((pkg, idx, arr) => {
                    const perMin = pkg.minutes > 0 ? Math.round(pkg.coins / pkg.minutes) : pkg.coins;
                    const adminCut = Math.round((pkg.coins * settingsDraft.commissionPercent) / 100);
                    return (
                      <div key={idx} className="bg-slate-50 border border-slate-200 rounded-2xl p-4 space-y-3">
                        <div className="flex items-center justify-between">
                          <span className="text-xs font-black text-slate-900">Package #{idx + 1}</span>
                          {arr.length > 1 && (
                            <button
                              type="button"
                              onClick={() =>
                                setSettingsDraft({
                                  ...settingsDraft,
                                  callPackages: arr.filter((_, i) => i !== idx),
                                })
                              }
                              className="text-[11px] font-bold text-rose-600 hover:underline"
                            >
                              Remove
                            </button>
                          )}
                        </div>
                        <div className="grid grid-cols-2 gap-2">
                          <div>
                            <label className="text-[10px] font-bold text-slate-500 block mb-1">Time (Mins)</label>
                            <input
                              type="number"
                              min={1}
                              max={180}
                              value={pkg.minutes}
                              onChange={(e) => {
                                const next = [...arr];
                                next[idx] = { ...next[idx], minutes: Math.max(1, Number(e.target.value)) };
                                setSettingsDraft({ ...settingsDraft, callPackages: next });
                              }}
                              className="w-full bg-white border border-slate-200 rounded-xl px-2.5 py-1.5 text-xs font-black text-slate-900"
                            />
                          </div>
                          <div>
                            <label className="text-[10px] font-bold text-slate-500 block mb-1">Coins Amount</label>
                            <input
                              type="number"
                              min={1}
                              value={pkg.coins}
                              onChange={(e) => {
                                const next = [...arr];
                                next[idx] = { ...next[idx], coins: Math.max(1, Number(e.target.value)) };
                                setSettingsDraft({ ...settingsDraft, callPackages: next });
                              }}
                              className="w-full bg-white border border-slate-200 rounded-xl px-2.5 py-1.5 text-xs font-black text-indigo-700"
                            />
                          </div>
                        </div>
                        <p className="text-[11px] font-semibold text-slate-500">
                          ~{perMin} Coins/min · Admin ({settingsDraft.commissionPercent}%): {adminCut} Coins
                        </p>
                      </div>
                    );
                  })}
                </div>
              </div>

              {/* Economy, Call Engine & Promotions */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm space-y-6">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div>
                    <h4 className="text-sm font-black text-slate-900">Economy, Call Engine &amp; Promotions</h4>
                    <p className="text-[11px] text-slate-400">Live configuration served to the app via /api/v1/config</p>
                  </div>
                  <button
                    onClick={() => handleUpdateSettings(settingsDraft)}
                    className="bg-black hover:bg-slate-800 text-white font-black text-xs px-5 py-2.5 rounded-xl transition-all"
                  >
                    Save Economy Settings
                  </button>
                </div>

                {(settingsDraft.commissionPercent < 10 || settingsDraft.withdrawRateInrPerCoin > 1.0) && (
                  <div className="bg-amber-50 border border-amber-200 rounded-2xl p-3.5 text-xs font-bold text-amber-800 space-y-1">
                    {settingsDraft.commissionPercent < 10 && (
                      <p>Warning: Commission is below 10% ({settingsDraft.commissionPercent}%). Platform margin may be negative after payment gateway fees.</p>
                    )}
                    {settingsDraft.withdrawRateInrPerCoin > 1.0 && (
                      <p>Warning: Withdraw rate (₹{settingsDraft.withdrawRateInrPerCoin}/coin) exceeds ₹1.00/coin purchase value, which can cause a loss.</p>
                    )}
                  </div>
                )}

                <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Creator Share (%)</label>
                    <input
                      type="number"
                      value={settingsDraft.creatorSharePercent}
                      onChange={(e) => {
                        const val = Number(e.target.value);
                        setSettingsDraft({ ...settingsDraft, creatorSharePercent: val, commissionPercent: 100 - val });
                      }}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Platform Commission (%)</label>
                    <input
                      type="number"
                      value={settingsDraft.commissionPercent}
                      onChange={(e) => {
                        const val = Number(e.target.value);
                        setSettingsDraft({ ...settingsDraft, commissionPercent: val, creatorSharePercent: 100 - val });
                      }}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Withdraw Rate (INR / Coin)</label>
                    <input
                      type="number"
                      step="0.1"
                      value={settingsDraft.withdrawRateInrPerCoin}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, withdrawRateInrPerCoin: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Min Withdraw (INR)</label>
                    <input
                      type="number"
                      value={settingsDraft.minWithdrawInr}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, minWithdrawInr: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Min Call Rate (Coins/min)</label>
                    <input
                      type="number"
                      value={settingsDraft.minCallRate}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, minCallRate: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Max Call Rate (Coins/min)</label>
                    <input
                      type="number"
                      value={settingsDraft.maxCallRate}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, maxCallRate: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Min Balance Minutes</label>
                    <input
                      type="number"
                      value={settingsDraft.minBalanceMinutes}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, minBalanceMinutes: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Max Call Duration (mins)</label>
                    <input
                      type="number"
                      value={settingsDraft.maxCallDurationMinutes}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, maxCallDurationMinutes: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Invite Expiry (secs)</label>
                    <input
                      type="number"
                      value={settingsDraft.inviteExpirySeconds}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, inviteExpirySeconds: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Creator Monthly Fee (INR)</label>
                    <input
                      type="number"
                      value={settingsDraft.creatorFeeMonthlyInr}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, creatorFeeMonthlyInr: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Creator Yearly Fee (INR)</label>
                    <input
                      type="number"
                      value={settingsDraft.creatorFeeYearlyInr}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, creatorFeeYearlyInr: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Boost Duration (mins)</label>
                    <input
                      type="number"
                      value={settingsDraft.boostDurationMinutes}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, boostDurationMinutes: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Boost Cooldown (hours)</label>
                    <input
                      type="number"
                      value={settingsDraft.boostCooldownHours}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, boostCooldownHours: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Boost Max / Day</label>
                    <input
                      type="number"
                      value={settingsDraft.boostMaxPerDay}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, boostMaxPerDay: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Boost Cost (Coins)</label>
                    <input
                      type="number"
                      value={settingsDraft.boostCostCoins}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, boostCostCoins: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Happy Hour Discount (%)</label>
                    <input
                      type="number"
                      value={settingsDraft.happyHourDiscountPercent}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, happyHourDiscountPercent: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Happy Hour Duration (mins)</label>
                    <input
                      type="number"
                      value={settingsDraft.happyHourDurationMinutes}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, happyHourDurationMinutes: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 block mb-1">Happy Hour Max / Day</label>
                    <input
                      type="number"
                      value={settingsDraft.happyHourMaxPerDay}
                      onChange={(e) => setSettingsDraft({ ...settingsDraft, happyHourMaxPerDay: Number(e.target.value) })}
                      className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                    />
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* VIEW 6: APP SETTINGS */}
          {activeMenu === 'settings' && (
            <div className="space-y-6 max-w-4xl mx-auto">
              <div>
                <h3 className="text-2xl font-black text-slate-900">App & Wallet Controls</h3>
                <p className="text-xs font-semibold text-slate-400">Global configurations requested by administrator</p>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                {/* Setting A: Freeze Balance */}
                <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm flex flex-col justify-between">
                  <div>
                    <div className="flex items-center gap-3 mb-3">
                      <div className="w-10 h-10 rounded-2xl bg-amber-50 text-amber-600 flex items-center justify-center">
                        <Lock className="w-5 h-5" />
                      </div>
                      <div>
                        <h4 className="text-sm font-black text-slate-900">A. Freeze Balance</h4>
                        <p className="text-[11px] text-slate-400">Restrict wallet balance usage</p>
                      </div>
                    </div>
                    <p className="text-xs text-slate-500 leading-relaxed">
                      When enabled, user wallet balances are frozen and cannot be spent on calls or gifts according to safety rules.
                    </p>
                  </div>

                  <div className="mt-6 flex items-center justify-between pt-4 border-t border-slate-100">
                    <span className="text-xs font-bold text-slate-600">
                      Current: {settings.isFreezeBalance ? 'Frozen' : 'Allowed'}
                    </span>
                    <button
                      onClick={() => handleUpdateSettings({ isFreezeBalance: !settings.isFreezeBalance })}
                      className={`px-4 py-2 rounded-xl text-xs font-black transition-all ${settings.isFreezeBalance
                          ? 'bg-rose-600 text-white'
                          : 'bg-black text-white hover:bg-slate-800'
                        }`}
                    >
                      {settings.isFreezeBalance ? 'Disable Freeze' : 'Enable Freeze'}
                    </button>
                  </div>
                </div>

                {/* Setting B: Video Connection Control */}
                <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm flex flex-col justify-between">
                  <div>
                    <div className="flex items-center gap-3 mb-3">
                      <div className="w-10 h-10 rounded-2xl bg-indigo-50 text-indigo-600 flex items-center justify-center">
                        <Video className="w-5 h-5" />
                      </div>
                      <div>
                        <h4 className="text-sm font-black text-slate-900">B. Video Connection Control</h4>
                        <p className="text-[11px] text-slate-400">Enable / Disable video calls</p>
                      </div>
                    </div>
                    <p className="text-xs text-slate-500 leading-relaxed">
                      When enabled, users can initiate Live video sessions. When disabled, new video connections are temporarily blocked.
                    </p>
                  </div>

                  <div className="mt-6 flex items-center justify-between pt-4 border-t border-slate-100">
                    <span className="text-xs font-bold text-slate-600">
                      Current: {settings.isVideoConnectionEnabled ? 'Enabled' : 'Disabled'}
                    </span>
                    <button
                      onClick={() => handleUpdateSettings({ isVideoConnectionEnabled: !settings.isVideoConnectionEnabled })}
                      className={`px-4 py-2 rounded-xl text-xs font-black transition-all ${settings.isVideoConnectionEnabled
                          ? 'bg-emerald-600 text-white'
                          : 'bg-black text-white hover:bg-slate-800'
                        }`}
                    >
                      {settings.isVideoConnectionEnabled ? 'Turn OFF' : 'Turn ON'}
                    </button>
                  </div>
                </div>
              </div>

              {/* Setting C: Payment Account Configuration */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm">
                <div className="flex items-center gap-3 mb-4">
                  <div className="w-10 h-10 rounded-2xl bg-emerald-50 text-emerald-600 flex items-center justify-center">
                    <CreditCard className="w-5 h-5" />
                  </div>
                  <div>
                    <h4 className="text-sm font-black text-slate-900">C. Payment Account Configuration</h4>
                    <p className="text-[11px] text-slate-400">Configure administrator UPI ID for creator subscriptions & coin recharges</p>
                  </div>
                </div>

                <div className="max-w-md space-y-3">
                  <label className="text-xs font-bold text-slate-700 block">Administrator UPI ID</label>
                  <div className="flex items-center gap-3">
                    <input
                      type="text"
                      value={upiInput}
                      onChange={(e) => setUpiInput(e.target.value)}
                      placeholder="e.g. XYX12438383@ybl"
                      className="flex-1 bg-slate-50 border border-slate-200 rounded-xl px-4 py-2.5 text-xs font-bold text-slate-900 focus:outline-none focus:ring-2 focus:ring-black"
                    />
                    <button
                      onClick={() => handleUpdateSettings({ paymentUpiId: upiInput })}
                      className="bg-black hover:bg-slate-800 text-white font-black text-xs px-5 py-2.5 rounded-xl transition-all"
                    >
                      Save UPI
                    </button>
                  </div>
                  <p className="text-[11px] text-slate-400">
                    Payment configuration is securely stored in PostgreSQL and used for automated in-app payment confirmation.
                  </p>
                </div>
              </div>

              {/* Setting F: Broadcast Push Announcement */}
              <div className="bg-white rounded-3xl p-6 border border-slate-200/80 shadow-sm space-y-4">
                <div className="flex items-center justify-between">
                  <div>
                    <h4 className="text-sm font-black text-slate-900">F. Broadcast Announcement Push</h4>
                    <p className="text-[11px] text-slate-400">Send instant push alerts (offers, maintenance, updates) via social_v2</p>
                  </div>
                  <select
                    value={broadcastTarget}
                    onChange={(e) => setBroadcastTarget(e.target.value as 'ALL' | 'CREATORS' | 'USERS')}
                    className="bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  >
                    <option value="ALL">All Active Accounts</option>
                    <option value="CREATORS">Creators Only</option>
                    <option value="USERS">Users Only</option>
                  </select>
                </div>
                <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                  <input
                    type="text"
                    placeholder="Title (e.g. Weekend Bonus!)"
                    value={broadcastTitle}
                    onChange={(e) => setBroadcastTitle(e.target.value)}
                    className="bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                  <input
                    type="text"
                    placeholder="Message body..."
                    value={broadcastBody}
                    onChange={(e) => setBroadcastBody(e.target.value)}
                    className="md:col-span-2 bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                </div>
                <button
                  onClick={handleSendBroadcast}
                  disabled={isBroadcasting}
                  className="bg-indigo-600 hover:bg-indigo-700 disabled:opacity-50 text-white font-black text-xs px-5 py-2.5 rounded-xl transition-all"
                >
                  {isBroadcasting ? 'Sending Broadcast...' : 'Send Broadcast Push'}
                </button>
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Report Inspection & Action Modal */}
      {selectedReport && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-2xl w-full shadow-2xl space-y-4 max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between">
              <div>
                <h4 className="text-base font-black text-slate-900">
                  Report: {selectedReport.reportedUserName}
                </h4>
                <p className="text-xs text-slate-500">
                  Reason: <strong>{selectedReport.reason}</strong> ({selectedReport.context}) · Reported by {selectedReport.reporterName}
                </p>
              </div>
              <button onClick={() => setSelectedReport(null)} className="text-slate-400 hover:text-black">
                <X className="w-5 h-5" />
              </button>
            </div>

            {selectedReport.note && (
              <div className="bg-slate-50 p-3 rounded-xl text-xs text-slate-700 border border-slate-200">
                <strong>Reporter note:</strong> {selectedReport.note}
              </div>
            )}

            <div className="text-xs text-slate-600">
              <strong>Bio:</strong> {selectedReport.reportedUserBio || 'None'} · <strong>City:</strong> {selectedReport.reportedUserCity || 'N/A'} ·{' '}
              <strong>Status:</strong> {selectedReport.reportedUserPublished ? 'Published' : 'Unpublished'} ({selectedReport.reportedUserPhotoCount}/6 photos)
            </div>

            <div>
              <p className="text-xs font-bold text-slate-700 mb-2">Reported User Photos (click Remove to drop from profile)</p>
              <div className="grid grid-cols-3 gap-3">
                {selectedReport.reportedUserPhotos.map((photo, idx) => (
                  <div key={idx} className="relative rounded-xl overflow-hidden border border-slate-200">
                    <img src={photo} alt="" className="w-full h-28 object-cover" />
                    <button
                      onClick={() => handleReportAction(selectedReport.id, 'REMOVE_PHOTO', photo)}
                      className="absolute bottom-1.5 right-1.5 bg-rose-600 text-white text-[10px] font-black px-2 py-1 rounded-lg shadow"
                    >
                      Remove Photo
                    </button>
                  </div>
                ))}
                {selectedReport.reportedUserPhotos.length === 0 && (
                  <p className="col-span-3 text-xs text-slate-400">No photos on profile.</p>
                )}
              </div>
            </div>

            <div className="flex flex-wrap justify-end gap-2 pt-2 border-t border-slate-100">
              <button
                onClick={() => handleReportAction(selectedReport.id, 'DISMISS')}
                className="px-4 py-2 rounded-xl text-xs font-bold bg-slate-100 text-slate-700 hover:bg-slate-200"
              >
                Dismiss Report
              </button>
              <button
                onClick={() => handleReportAction(selectedReport.id, 'WARN')}
                className="px-4 py-2 rounded-xl text-xs font-black bg-amber-500 text-white hover:bg-amber-600"
              >
                Send Warning
              </button>
              <button
                onClick={() => handleReportAction(selectedReport.id, 'SUSPEND')}
                className="px-4 py-2 rounded-xl text-xs font-black bg-rose-600 text-white hover:bg-rose-700"
              >
                Suspend User
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Coin Pack Modal */}
      {packModalOpen && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <form onSubmit={handleSaveCoinPack} className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">
              {editingPack ? 'Edit Coin Pack' : 'Create Coin Pack'}
            </h4>
            <div className="space-y-3">
              <div>
                <label className="text-xs font-bold text-slate-700 block mb-1">Pack Name</label>
                <input
                  required
                  type="text"
                  value={packForm.name}
                  onChange={(e) => setPackForm({ ...packForm, name: e.target.value })}
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                />
              </div>
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-bold text-slate-700 block mb-1">Price (INR)</label>
                  <input
                    required
                    type="number"
                    value={packForm.priceInr}
                    onChange={(e) => setPackForm({ ...packForm, priceInr: Number(e.target.value) })}
                    className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="text-xs font-bold text-slate-700 block mb-1">Coins</label>
                  <input
                    required
                    type="number"
                    value={packForm.coins}
                    onChange={(e) => setPackForm({ ...packForm, coins: Number(e.target.value) })}
                    className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                </div>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-bold text-slate-700 block mb-1">Bonus Label</label>
                  <input
                    type="text"
                    placeholder="e.g. 10% Extra"
                    value={packForm.bonusLabel}
                    onChange={(e) => setPackForm({ ...packForm, bonusLabel: e.target.value })}
                    className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="text-xs font-bold text-slate-700 block mb-1">Sort Order</label>
                  <input
                    type="number"
                    value={packForm.sortOrder}
                    onChange={(e) => setPackForm({ ...packForm, sortOrder: Number(e.target.value) })}
                    className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                  />
                </div>
              </div>
              <div className="flex items-center gap-6 pt-1">
                <label className="flex items-center gap-2 text-xs font-bold text-slate-700">
                  <input
                    type="checkbox"
                    checked={packForm.isActive}
                    onChange={(e) => setPackForm({ ...packForm, isActive: e.target.checked })}
                  />
                  Active
                </label>
                <label className="flex items-center gap-2 text-xs font-bold text-slate-700">
                  <input
                    type="checkbox"
                    checked={packForm.showOnHome}
                    onChange={(e) => setPackForm({ ...packForm, showOnHome: e.target.checked })}
                  />
                  Show on Home
                </label>
              </div>
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button
                type="button"
                onClick={() => setPackModalOpen(false)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                type="submit"
                className="px-4 py-2 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800"
              >
                Save Pack
              </button>
            </div>
          </form>
        </div>
      )}

      {/* Mark Payout Paid Modal */}
      {payingPayout && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">Confirm Payout Settlement</h4>
            <p className="text-xs text-slate-500">
              Send <strong>₹{payingPayout.amountInr}</strong> to <strong>{payingPayout.upiId}</strong> ({payingPayout.creatorName}), then enter the bank UTR reference below.
            </p>
            <input
              type="text"
              value={payoutUtr}
              onChange={(e) => setPayoutUtr(e.target.value)}
              placeholder="Enter UTR / Transaction Ref"
              className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2.5 text-xs font-bold"
            />
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setPayingPayout(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                onClick={handleMarkPayoutPaid}
                className="px-4 py-2 rounded-xl text-xs font-black bg-emerald-600 text-white hover:bg-emerald-700"
              >
                Mark Paid
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Reject Payout Modal */}
      {rejectingPayout && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">Reject Payout Request</h4>
            <p className="text-xs text-slate-500">
              Rejecting will immediately refund <strong>{rejectingPayout.coins} Coins</strong> back to {rejectingPayout.creatorName}'s wallet.
            </p>
            <textarea
              rows={3}
              value={payoutRejectReason}
              onChange={(e) => setPayoutRejectReason(e.target.value)}
              placeholder="Reason (e.g. Invalid UPI ID)"
              className="w-full bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs font-semibold"
            />
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setRejectingPayout(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                onClick={handleRejectPayout}
                className="px-4 py-2 rounded-xl text-xs font-black bg-rose-600 text-white hover:bg-rose-700"
              >
                Reject & Refund
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Reject Modal */}
      {rejectingAppId && (
        <div className="fixed inset-0 bg-black/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">Reject Creator Application</h4>
            <p className="text-xs text-slate-500">
              Provide feedback reason to the applicant. They can update and re-submit.
            </p>
            <textarea
              rows={3}
              value={rejectionReason}
              onChange={(e) => setRejectionReason(e.target.value)}
              placeholder="e.g. Please provide a clear profile photo..."
              className="w-full bg-slate-50 border border-slate-200 rounded-2xl p-3 text-xs font-semibold text-slate-800 focus:outline-none focus:ring-2 focus:ring-black"
            />
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                onClick={() => setRejectingAppId(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                onClick={handleRejectCreator}
                className="px-4 py-2 rounded-xl text-xs font-black bg-rose-600 text-white hover:bg-rose-700"
              >
                Confirm Rejection
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Promote Existing User to Creator Modal */}
      {promoteCandidate && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">User Already Exists</h4>
            <p className="text-xs text-slate-500 leading-relaxed">
              <strong className="text-slate-900">{promoteCandidate.name}</strong> ({promoteCandidate.phone}) already has a standard user account. Promote them to Creator? Their existing wallet balance &amp; transaction history will remain untouched.
            </p>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                onClick={() => setPromoteCandidate(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                disabled={isCreatingCreator}
                onClick={handleConfirmPromoteCreator}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800"
              >
                {isCreatingCreator ? 'Promoting...' : 'Promote to Creator'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Pending Application Exists Modal */}
      {pendingAppCandidate && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">Pending Application Found</h4>
            <p className="text-xs text-slate-500 leading-relaxed">
              <strong className="text-slate-900">{pendingAppCandidate.legalName}</strong> ({pendingAppCandidate.phone}) already applied via the app under <em>{pendingAppCandidate.profession}</em>. Approve their application instead of creating a duplicate?
            </p>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                onClick={() => setPendingAppCandidate(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                onClick={() => {
                  const appId = pendingAppCandidate.id;
                  setPendingAppCandidate(null);
                  handleApproveCreator(appId);
                }}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800"
              >
                Approve Application
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Edit Creator Modal */}
      {editingCreator && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-lg w-full shadow-2xl space-y-4 max-h-[90vh] overflow-y-auto">
            <h4 className="text-base font-black text-slate-900">Edit Creator Details</h4>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="text-xs font-bold text-slate-700 mb-1 block">Name</label>
                <input
                  type="text"
                  value={editingCreator.name}
                  onChange={(e) => setEditingCreator({ ...editingCreator, name: e.target.value })}
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                />
              </div>
              <div>
                <label className="text-xs font-bold text-slate-700 mb-1 block">UPI ID</label>
                <input
                  type="text"
                  value={editingCreator.upiId}
                  onChange={(e) => setEditingCreator({ ...editingCreator, upiId: e.target.value })}
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                />
              </div>
              <div className="sm:col-span-2">
                <label className="text-xs font-bold text-slate-700 mb-1 block">Category</label>
                <select
                  value={editingCreator.category}
                  onChange={(e) => setEditingCreator({ ...editingCreator, category: e.target.value })}
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
                >
                  {CREATOR_CATEGORIES.map((cat) => (
                    <option key={cat} value={cat}>{cat}</option>
                  ))}
                </select>
              </div>
            </div>
            <div>
              <label className="text-xs font-bold text-slate-700 mb-1 block">Bio (Max 300 chars)</label>
              <textarea
                rows={2}
                maxLength={300}
                value={editingCreator.bio}
                onChange={(e) => setEditingCreator({ ...editingCreator, bio: e.target.value })}
                className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3 py-2 text-xs font-bold"
              />
            </div>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                onClick={() => setEditingCreator(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                disabled={isSavingRates}
                onClick={handleSaveEditedCreator}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800"
              >
                {isSavingRates ? 'Saving...' : 'Save Changes'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Confirm Activate / Deactivate Creator Modal */}
      {confirmToggleCreator && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
            <h4 className="text-base font-black text-slate-900">
              {confirmToggleCreator.currentActive ? 'Deactivate Creator?' : 'Activate Creator?'}
            </h4>
            <p className="text-xs text-slate-500 leading-relaxed">
              {confirmToggleCreator.currentActive
                ? `${confirmToggleCreator.name} will be hidden from the app feed and cannot receive new calls. Wallet balance and call history remain safe.`
                : `${confirmToggleCreator.name} will become active and visible on the app feed.`}
            </p>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                onClick={() => setConfirmToggleCreator(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                onClick={() => {
                  const { id, currentActive } = confirmToggleCreator;
                  setConfirmToggleCreator(null);
                  handleToggleCreatorActive(id, currentActive);
                }}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800"
              >
                {confirmToggleCreator.currentActive ? 'Confirm Deactivate' : 'Confirm Activate'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Edit Creator Session Pricing Modal */}
      {editingCreatorRates && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4 border border-slate-100 animate-slide-up">
            <div>
              <h4 className="text-base font-black text-slate-900">Edit Session Pricing</h4>
              <p className="text-xs text-slate-500 mt-1">
                Update per-minute coin rates for <strong className="text-slate-900">{editingCreatorRates.name}</strong>. Changes reflect immediately in the mobile app.
              </p>
            </div>
            <div className="space-y-3">
              <div>
                <label className="text-xs font-bold text-slate-700 mb-1 block">
                  Video Call Rate (Coins / min)
                </label>
                <input
                  type="number"
                  min={1}
                  value={editingCreatorRates.videoCallPrice}
                  onChange={(e) =>
                    setEditingCreatorRates({
                      ...editingCreatorRates,
                      videoCallPrice: Number(e.target.value),
                    })
                  }
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2.5 text-sm font-bold text-slate-900"
                />
              </div>
              <div>
                <label className="text-xs font-bold text-slate-700 mb-1 block">
                  Voice Call Rate (Coins / min)
                </label>
                <input
                  type="number"
                  min={1}
                  value={editingCreatorRates.voiceCallPrice}
                  onChange={(e) =>
                    setEditingCreatorRates({
                      ...editingCreatorRates,
                      voiceCallPrice: Number(e.target.value),
                    })
                  }
                  className="w-full bg-slate-50 border border-slate-200 rounded-xl px-3.5 py-2.5 text-sm font-bold text-slate-900"
                />
              </div>
            </div>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                disabled={isSavingRates}
                onClick={() => setEditingCreatorRates(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                disabled={isSavingRates}
                onClick={handleSaveCreatorRates}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-black text-white hover:bg-slate-800 shadow-md flex items-center gap-1.5"
              >
                {isSavingRates ? (
                  <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Check className="w-3.5 h-3.5 text-emerald-400" />
                )}
                <span>{isSavingRates ? 'Saving...' : 'Save Rates'}</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Permanent Account Deletion Modal */}
      {deletingUser && (
        <div className="fixed inset-0 bg-black/60 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4 border border-slate-100 animate-slide-up">
            <div className="w-12 h-12 rounded-2xl bg-rose-50 border border-rose-200 text-rose-600 flex items-center justify-center">
              <AlertTriangle className="w-6 h-6 text-rose-600" />
            </div>
            <div>
              <h4 className="text-base font-black text-slate-900">Permanently Delete Account?</h4>
              <p className="text-xs text-slate-500 mt-1 leading-relaxed">
                Are you sure you want to permanently delete <strong className="text-slate-900">{deletingUser.name}</strong>?
                This will <span className="font-bold text-rose-600">completely purge</span> the user profile, wallet ledger, call sessions, messages, and creator application from PostgreSQL and the platform.
              </p>
            </div>
            <div className="bg-rose-50 p-3 rounded-2xl border border-rose-200/70 text-[11px] font-bold text-rose-700">
              ⚠️ This action is irreversible. All data in PostgreSQL will be erased immediately.
            </div>
            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                disabled={isDeleting}
                onClick={() => setDeletingUser(null)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 hover:bg-slate-100"
              >
                Cancel
              </button>
              <button
                disabled={isDeleting}
                onClick={handleConfirmDelete}
                className="px-5 py-2.5 rounded-xl text-xs font-black bg-rose-600 text-white hover:bg-rose-700 shadow-md shadow-rose-600/20 flex items-center gap-1.5"
              >
                {isDeleting ? (
                  <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Trash2 className="w-3.5 h-3.5" />
                )}
                <span>Permanent Delete</span>
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Purely Pill-Shaped Sidebar Nav Item
// ---------------------------------------------------------------------------
function SidebarPill({
  icon,
  label,
  sublabel,
  active,
  badge,
  badgeColor = 'bg-[#84CC16]',
  onClick,
}: {
  icon: React.ReactNode;
  label: string;
  sublabel?: string;
  active: boolean;
  badge?: number | string;
  badgeColor?: string;
  onClick: () => void;
}) {
  return (
    <button
      onClick={onClick}
      className={`w-full flex items-center justify-between px-4 py-3 rounded-2xl font-extrabold text-xs transition-all duration-200 ${active
          ? 'bg-black text-white shadow-lg shadow-black/10'
          : 'text-slate-500 hover:text-black hover:bg-slate-100'
        }`}
    >
      <div className="flex items-center gap-3">
        <span className={active ? 'text-white' : 'text-slate-400'}>{icon}</span>
        <span>{label}</span>
      </div>

      {badge !== undefined && (
        <span
          className={`text-[10px] font-black px-2 py-0.5 rounded-full ${active ? 'bg-white/20 text-white' : `${badgeColor} text-white`
            }`}
        >
          {badge}
        </span>
      )}
    </button>
  );
}

// ---------------------------------------------------------------------------
// Bulletproof Avatar Image Component (With Initial Gradient Fallback)
// ---------------------------------------------------------------------------
function AvatarImage({
  src,
  alt,
  className = 'w-10 h-10 rounded-full object-cover',
}: {
  src?: string | null;
  alt: string;
  className?: string;
}) {
  const [hasError, setHasError] = useState(false);

  useEffect(() => {
    setHasError(false);
  }, [src]);

  let cleanUrl = '';
  if (src && typeof src === 'string' && src.trim().length > 0) {
    const s = src.trim();
    if (!s.startsWith('/data/') && !s.startsWith('file:') && !s.startsWith('content:') && !s.startsWith('blob:')) {
      if (s.includes('/uploads/')) {
        cleanUrl = `${LIVE_BACKEND_URL}/uploads/` + s.split('/uploads/')[1];
      } else {
        cleanUrl = s;
      }
    }
  }

  if (!cleanUrl || hasError) {
    const initial = (alt && alt.trim().length > 0 ? alt.trim()[0] : 'U').toUpperCase();
    return (
      <div
        className={`${className} bg-gradient-to-tr from-slate-900 to-indigo-700 text-white font-black text-sm flex items-center justify-center ring-2 ring-slate-100 shadow-sm shrink-0 select-none`}
      >
        {initial}
      </div>
    );
  }

  return (
    <img
      src={cleanUrl}
      alt={alt}
      onError={() => setHasError(true)}
      className={`${className} shrink-0`}
    />
  );
}
