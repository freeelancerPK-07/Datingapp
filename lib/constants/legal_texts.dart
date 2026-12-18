import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const String kSupportEmail = 'neonike007@gmail.com';
const String kTermsVersion = '2026.1';

const String kTermsOfServiceText = '''
LINKUP – TERMS OF SERVICE (v2026.1)
Operator: [COMPANY_NAME]

1. Acceptance of Terms
By creating an account or using LinkUp, you agree to these Terms of Service, our Privacy Policy, and our Refund Policy.

2. 18+ Eligibility & Personal Use
You must be at least 18 years old to register or use LinkUp. Accounts are strictly for personal, non-commercial use. Minors are strictly prohibited.

3. Account Security
You are responsible for keeping your login/OTP credentials confidential and for all activity under your account. Report unauthorized access immediately.

4. Virtual Coins, Call Billing & Non-Transferability
LinkUp Coins are digital in-app credits used solely for 1-on-1 sessions. Coins have no cash value for callers, are non-transferable between accounts, and are deducted per minute at the creator's displayed rate.

5. Creator Revenue Split & Withdrawals
Approved creators earn 70% of eligible session coin revenue (with a 30% platform service fee). Creators may request UPI payouts subject to minimum withdrawal thresholds, KYC verification, and applicable payout rules.

6. Paid Services & Refunds
Coin packs and creator subscription fees are billed upfront via Razorpay at the displayed INR price. See our Refund Policy for failed-payment auto-refunds and unused Coin rules.

7. No Spam & User Content
Spam, off-platform solicitation, harassment, or uploading unauthorized content is strictly prohibited. You confirm you own the rights to all photos and media you upload.

8. Zero-Tolerance CSAE Policy
LinkUp strictly prohibits Child Sexual Abuse and Exploitation (CSAE). Offending accounts are permanently banned immediately and reported to law enforcement authorities.

9. Account Suspension & Termination
LinkUp may suspend or terminate accounts for policy violations, false identity/age info, chargeback abuse, or legal requests. You may delete your account anytime via Settings.

10. Business Contact & Grievance Officer
Support & Grievance Officer: neonike007@gmail.com
''';

const String kPrivacyPolicyText = '''
LINKUP – PRIVACY POLICY
Operator: [COMPANY_NAME] | Address: [COMPANY_ADDRESS]

1. 18+ Data Policy
LinkUp is strictly for adults aged 18+. We do not knowingly collect data from minors and will delete any minor's account immediately upon discovery.

2. Information We Collect
• Account & Profile: Phone number, email, name, 18+ age confirmation, gender, city/state, languages, bio, and photos you upload.
• Creator & Payouts: Legal name, category, and payout UPI ID (only if you apply as a creator).
• Calls, Devices & Wallet: Session timestamps, coin balances, transaction history, and device/FCM push tokens (live video/audio streams are never recorded or stored).

3. Third-Party SDKs & Infrastructure
We never sell your personal data. Limited necessary data is processed by trusted providers strictly to operate LinkUp:
• Agora RTC SDK (1-on-1 encrypted audio/video)
• Razorpay (Coin & creator subscription payments)
• Firebase Auth & Cloud Messaging / Google Sign-In
• MSG91 (Indian mobile OTP SMS)
• Supabase & Render (Database & API hosting)

4. App Permissions
• Camera & Microphone: Used only during active 1-on-1 video calls.
• Photos / Media: Used only when you upload profile or showcase pictures.
• Notifications: Used for incoming calls, requests, and wallet alerts.

5. Data Retention & Account Deletion
You can delete your account anytime via Profile -> Settings & Preferences -> Delete Account. Personal profile data, photos, chat messages, and login credentials are erased, while anonymized payment/payout records required by law are retained.

6. Grievance Officer & Contact (India DPDP Act)
For privacy, data correction, or deletion requests: neonike007@gmail.com
''';

const String kRefundPolicyText = '''
LINKUP – REFUND & CANCELLATION POLICY

1. Failed or Duplicate Payments (Auto-Refund)
If money is debited via Razorpay and Coins are not credited due to a network or gateway failure, Razorpay automatically refunds the amount to your original payment method within 5-7 business days.

2. Unused Coin Packs
Purchased LinkUp Coin packs are digital consumables delivered instantly and are generally non-refundable and non-transferable once credited, except where required by law or verified duplicate charges.

3. Creator Subscription Fees
Monthly or yearly creator onboarding fees are non-refundable once the creator profile is reviewed/activated, unless rejected prior to activation without policy violation or required by law.

4. Unanswered / Missed Call Sessions
Coins are only billed when a call connects and per-minute session ticks occur. Unanswered or declined call requests do not deduct Coins.

5. Refund Support
Email your Razorpay Payment ID, registered phone/email, and transaction date to neonike007@gmail.com.
''';

const String kBusinessDetailsText = '''
LINKUP – BUSINESS DETAILS & GRIEVANCE OFFICER

Legal Entity Name: [COMPANY_NAME]
Registered Address: [COMPANY_ADDRESS]
Support Email: neonike007@gmail.com
Support Phone: [SUPPORT_PHONE]

Grievance Officer (India IT Rules & DPDP Act):
Name: [GRIEVANCE_OFFICER_NAME]
Designation: Grievance Officer, LinkUp
Email: neonike007@gmail.com
Response SLA: Acknowledgement within 24-48 hours; resolution within 15 days.

Notice: Replace bracketed placeholders with final registered entity details and have legal counsel review all policies before public launch.
''';

class LegalConsentCheckbox extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const LegalConsentCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: Checkbox(
            key: const ValueKey('legal_consent_checkbox'),
            value: value,
            activeColor: const Color(0xFF111111),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            onChanged: (v) => onChanged(v ?? false),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                height: 1.4,
                color: const Color(0xFF475569),
                fontWeight: FontWeight.w500,
              ),
              children: [
                const TextSpan(text: 'I confirm I am '),
                const TextSpan(
                  text: '18+ years old',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F2B32),
                  ),
                ),
                const TextSpan(text: ' and agree to the '),
                TextSpan(
                  text: 'Terms of Service',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF007A78),
                    decoration: TextDecoration.underline,
                  ),
                  recognizer: TapGestureRecognizer()
                    ..onTap = () => showLegalDocumentModal(
                          context,
                          'LinkUp Terms of Service',
                          kTermsOfServiceText,
                        ),
                ),
                const TextSpan(text: ' & '),
                TextSpan(
                  text: 'Privacy Policy',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF007A78),
                    decoration: TextDecoration.underline,
                  ),
                  recognizer: TapGestureRecognizer()
                    ..onTap = () => showLegalDocumentModal(
                          context,
                          'LinkUp Privacy Policy',
                          kPrivacyPolicyText,
                        ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

void showLegalDocumentModal(BuildContext context, String title, String content) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      height: MediaQuery.of(context).size.height * 0.78,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F2B32),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, color: Color(0xFF475569)),
              ),
            ],
          ),
          const Divider(),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                content,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  height: 1.55,
                  color: const Color(0xFF334155),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
