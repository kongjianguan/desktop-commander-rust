import 'dart:ui';
import 'package:flutter/material.dart';

class AccentOption {
  final String label;
  final Color color;
  final bool isMulti;
  const AccentOption(this.label, this.color, {this.isMulti = false});
}

const kAccentOptions = <AccentOption>[
  AccentOption('多色', Color(0xFF0A84FF), isMulti: true),
  AccentOption('蓝色', Color(0xFF0A84FF)),
  AccentOption('紫色', Color(0xFFBF5AF2)),
  AccentOption('粉色', Color(0xFFFF375F)),
  AccentOption('红色', Color(0xFFFF453A)),
  AccentOption('橙色', Color(0xFFFF9F0A)),
  AccentOption('黄色', Color(0xFFFFD60A)),
  AccentOption('绿色', Color(0xFF30D158)),
  AccentOption('石墨', Color(0xFF8E8E93)),
];

class GlassPalette {
  final bool isDark;
  final Color accent;

  const GlassPalette({required this.isDark, required this.accent});

  Color get windowBgTop => isDark ? const Color(0xFF1A191E) : const Color(0xFFECEEF4);
  Color get windowBgBottom => isDark ? const Color(0xFF131316) : const Color(0xFFE1E5EF);
  Color get sidebarBg => isDark
      ? const Color(0xFF232227).withValues(alpha: 0.72)
      : const Color(0xFFF6F7FB).withValues(alpha: 0.72);
  Color get cardBg => isDark
      ? const Color(0xFF2B2A30).withValues(alpha: 0.62)
      : Colors.white.withValues(alpha: 0.68);
  Color get innerCardBg => isDark
      ? const Color(0xFF35343B).withValues(alpha: 0.52)
      : const Color(0xFFF7F8FC).withValues(alpha: 0.75);
  Color get capsuleBg => isDark
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.white.withValues(alpha: 0.65);
  Color get border => isDark
      ? Colors.white.withValues(alpha: 0.12)
      : Colors.white.withValues(alpha: 0.85);
  Color get outerHairline => isDark
      ? Colors.black.withValues(alpha: 0.45)
      : Colors.black.withValues(alpha: 0.08);
  Color get divider => isDark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.07);
  Color get textPrimary => isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
  Color get textSecondary => isDark ? const Color(0xFFA1A1A6) : const Color(0xFF6E6E73);
  Color get online => isDark ? const Color(0xFF30D158) : const Color(0xFF059669);
  Color get warning => isDark ? const Color(0xFFFF9F0A) : const Color(0xFFD97706);
  Color get danger => isDark ? const Color(0xFFFF453A) : const Color(0xFFDC2626);
}

class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final GlassPalette palette;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double borderRadius;
  final Color? tint;

  const LiquidGlassCard({
    super.key,
    required this.child,
    required this.palette,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.only(bottom: 14),
    this.borderRadius = 18,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: tint ?? palette.cardBg,
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(color: palette.border, width: 1),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class LiquidCapsule extends StatelessWidget {
  final Widget child;
  final GlassPalette palette;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? fillColor;

  const LiquidCapsule({
    super.key,
    required this.child,
    required this.palette,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    this.onTap,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fillColor ?? palette.capsuleBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.border, width: 0.9),
          ),
          child: child,
        ),
      ),
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

class GlassSectionHeader extends StatelessWidget {
  final String title;
  final GlassPalette palette;
  final Widget? trailing;

  const GlassSectionHeader({
    super.key,
    required this.title,
    required this.palette,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8, top: 4),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
              letterSpacing: 0.2,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
