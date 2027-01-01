import 'package:flutter/material.dart';

/// Design tokens — the single source of truth for the ROVENTIS RETAIL
/// design system. No colour, spacing, radius or type value may be hardcoded
/// in any widget; everything reads from here (see docs/design/DESIGN_SYSTEM.md).
abstract final class AppColors {
  // Light theme (default)
  static const Color bg = Color(0xFFF6F8FC);
  static const Color bgSecondary = Color(0xFFEBEFF7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color sidebarBg = Color(0xFF0A0D14);
  static const Color sidebarText = Color(0xFFB8C2D4);
  static const Color sidebarTextActive = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF0A0D14);
  static const Color textSecondary = Color(0xFF52607A);
  static const Color accent = Color(0xFF1754EE);
  static const Color accentTeal = Color(0xFF0E9F8A);
  static const Color success = Color(0xFF16A36A);
  static const Color warning = Color(0xFFE9A23B);
  static const Color danger = Color(0xFFE5484D);
  static const Color info = Color(0xFF3687DB);
  static const Color border = Color(0xFFDCE3EF);

  // Dark theme
  static const Color darkBg = Color(0xFF070B14);
  static const Color darkBgSecondary = Color(0xFF0C1322);
  static const Color darkSurface = Color(0xFF101A2E);
  static const Color darkSidebarBg = Color(0xFF05080F);
  static const Color darkTextPrimary = Color(0xFFEDF3FA);
  static const Color darkTextSecondary = Color(0xFF9AA8BF);
  static const Color darkAccent = Color(0xFF5B8CFF);
  static const Color darkBorder = Color(0xFF22314C);
}

/// 8pt spacing grid.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
  static const double pagePaddingDesktop = 24;
  static const double pagePaddingMobile = 16;
  static const double cardGap = 16;
  static const double sectionGap = 24;
}

abstract final class AppRadii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double pill = 999;
}

abstract final class AppBreakpoints {
  static const double mobile = 650;
  static const double tablet = 1100;
  static const double maxContentWidth = 1440;
}

/// Typography. Inter is the specified family; until the Inter font asset is
/// bundled (Phase 1 limitation, see PHASE_1_REPORT.md) Flutter falls back
/// to the platform default sans — layout and sizes are unchanged.
abstract final class AppText {
  static const String family = 'Inter';

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 30,
    fontWeight: FontWeight.w800,
    height: 1.15,
    letterSpacing: -0.5,
  );
  static const TextStyle h1 = TextStyle(
    fontFamily: family,
    fontSize: 23,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    height: 1.2,
  );
  static const TextStyle h2 = TextStyle(
    fontFamily: family,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
  static const TextStyle h3 = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
  static const TextStyle bodySmall = TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.4,
    letterSpacing: 0.4,
  );
  static const TextStyle money = TextStyle(
    fontFamily: family,
    fontSize: 23,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    height: 1.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const TextStyle moneyLarge = TextStyle(
    fontFamily: family,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 1.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
