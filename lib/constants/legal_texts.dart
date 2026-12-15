import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const String kSupportEmail = 'neonike007@gmail.com';

const String kTermsOfServiceText = '''
LINKUP – TERMS OF SERVICE

1. Acceptance of Terms
By accessing or using LinkUp, you agree to these Terms of Service and our Privacy Policy. Continued use after any update means you accept the revised terms.

2. 18+ Eligibility & Personal Use
You must be at least 18 years old to register or use LinkUp. Accounts are strictly for personal, non-commercial use.

3. Account Security
You are responsible for keeping your login/OTP credentials confidential and for all activity under your account. Report unauthorized access immediately.

4. Paid Services & Coins
Coin recharges and creator subscriptions are billed upfront at the displayed price and are generally non-refundable unless required by law or approved by LinkUp.

5. No Spam Policy
Spam, commercial promotions, or unsolicited advertising are strictly prohibited and may result in immediate account termination.

6. User Content & Rights
You are solely responsible for any photos, bios, or video streams you share and confirm you own the rights to them. LinkUp may remove violating or objectionable content anytime.

7. Zero-Tolerance CSAE Policy
LinkUp strictly prohibits any Child Sexual Abuse and Exploitation (CSAE). Offending accounts are banned immediately and reported to law enforcement authorities.

8. Service Availability & Termination
LinkUp may modify, suspend, or terminate access for policy violations, false profile info, extended inactivity, security issues, or legal requests.

9. Disclaimer & Indemnity
LinkUp is provided "as is" and "as available." You agree to indemnify LinkUp against any claims arising from your content, actions, or violation of these Terms.

10. DMCA & Contact Us
For copyright notices (DMCA) or support inquiries, email us at:
neonike007@gmail.com
''';

const String kPrivacyPolicyText = '''
LINKUP – PRIVACY POLICY

1. 18+ Data Policy
LinkUp is strictly for adults aged 18+. We do not knowingly collect data from minors and will delete any minor's account immediately upon discovery.

2. Information We Collect
• Account & Profile: Phone number (OTP), name, age/DOB, gender, city, languages, bio, and photos you upload.
• Creator & Payouts: Legal name, verification details, and payout UPI ID (if you apply as a creator).
• Calls & Wallet: Session timestamps, coin balances, and transaction history (live video/audio streams are never recorded or stored).

3. How We Use Data
To verify your account, connect 1-on-1 Agora video calls, deliver incoming call notifications, process Razorpay payments/payouts, and enforce user safety.

4. App Permissions
• Camera & Microphone: Used only during active 1-on-1 video calls.
• Photos: Used only when you upload profile or gallery pictures.
• Notifications: Used for incoming calls, requests, and wallet updates.

5. No Data Selling
We never sell your personal data. Limited necessary data is shared only with trusted infrastructure providers (Agora, Razorpay, MSG91, Firebase, Supabase, Render) or law enforcement when legally required.

6. Instant Account Deletion
You can edit your privacy settings or permanently delete your account, photos, and data anytime via Profile -> Settings & Preferences -> Delete Account.

7. Contact Us
Questions or privacy requests: neonike007@gmail.com
''';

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
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded, color: Color(0xFF6B7280)),
              ),
            ],
          ),
          const Divider(height: 16, color: Color(0xFFE5E7EB)),
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                content,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  height: 1.55,
                  color: const Color(0xFF374151),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
