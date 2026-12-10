import 'package:flutter/material.dart';

class LinkUpTheme {
  static const Color primaryTeal = Color(0xFF007A78);
  static const Color deepTeal = Color(0xFF005E5D);
  static const Color mintAccent = Color(0xFF00A896);
  static const Color darkSlate = Color(0xFF0F2B32);

  // Unified brand colors replacing old pinks across the app
  static const Color activePink = Color(0xFF007A78);
  static const Color mediumPink = Color(0xFF00A896);
  static const Color palePink = Color(0xFFE5F7F4);
  static const Color brandDark = Color(0xFF0F2B32);
  static const Color textMuted = Color(0xFF4A6B74);
  static const Color inputBg = Color(0xFFF7FAFC);
  static const Color inputBorder = Color(0xFFE2EAEF);
  static const Color dividerColor = Color(0xFFE2EAEF);
  static const Color socialBg = Color(0xFFF7F8FA);
  static const Color socialBorder = Color(0xFFE2EAEF);
  static const Color blobYellow = Color(0xFFFFD43B);
  static const Color blobCyan = Color(0xFF2DD4BF);
  static const Color blobBlue = Color(0xFF007A78);
  static const Color blobPurple = Color(0xFF005E5D);

  // App-Wide Unified Hero Gradient (Teal to Mint)
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [
      Color(0xFF0B2B30), // Obsidian Dark Teal
      Color(0xFF005E5D), // Rich Teal
      Color(0xFF007A78), // LinkUp Teal
      Color(0xFF00A896), // Radiant Mint
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // App-Wide Unified Button & CTA Gradient
  static const LinearGradient buttonGradient = LinearGradient(
    colors: [
      Color(0xFF005E5D),
      Color(0xFF00A896),
    ],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  // App-Wide Avatar Ring Gradient
  static const LinearGradient ringGradient = LinearGradient(
    colors: [
      Color(0xFF007A78),
      Color(0xFF00C49F),
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

class LinkUpVectors {
  static const String googleLogoSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path fill="#4285F4" d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.66-5.17 3.66-9.17z"/>
  <path fill="#34A853" d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.1-6.72-4.93H1.25v3.15C3.26 21.36 7.36 24 12 24z"/>
  <path fill="#FBBC05" d="M5.28 14.27c-.25-.72-.38-1.49-.38-2.27s.13-1.55.38-2.27V6.58H1.25C.45 8.18 0 9.99 0 12s.45 3.82 1.25 5.42l4.03-3.15z"/>
  <path fill="#EA4335" d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.36 0 3.26 2.64 1.25 6.58l4.03 3.15c.95-2.83 3.6-4.98 6.72-4.98z"/>
</svg>
''';
}
