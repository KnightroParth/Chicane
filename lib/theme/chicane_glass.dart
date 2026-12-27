import 'dart:ui';

import 'package:flutter/material.dart';

import 'chicane_theme.dart';

/// Two glass rendering paths tested live on Android hardware during M0:
/// - liveBlur: BackdropFilter over the MapLibre platform view (may fail or drop frames).
/// - frosted: zero-readback translucent layered alternative with specular edges and depth.
enum GlassRenderMode { liveBlur, frosted }

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.isDark,
    required this.mode,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.borderRadius = ChicaneMetrics.panelRadius,
  });

  final bool isDark;
  final GlassRenderMode mode;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);

    // Translucent layered fills tuned for dark asphalt vs sunlit paper.
    final topFill = isDark
        ? const Color(0xFF20252E).withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.44 : 0.78)
        : const Color(0xFFFFFFFF).withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.46 : 0.80);
    final bottomFill = isDark
        ? ChicaneColors.asphalt.withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.56 : 0.88)
        : ChicaneColors.paper.withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.58 : 0.88);

    // Thin light edge simulating specular rim light on glass.
    final edgeColor = isDark
        ? Colors.white.withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.22 : 0.18)
        : Colors.white.withValues(alpha: mode == GlassRenderMode.liveBlur ? 0.72 : 0.82);

    final innerRim = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    final shadow = BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.14),
      blurRadius: 18,
      offset: const Offset(0, 8),
    );

    final panel = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topFill, bottomFill],
        ),
        border: Border.all(color: edgeColor, width: 1.0),
        boxShadow: [shadow],
      ),
      child: Stack(
        children: [
          // Subtle top specular highlight band for the frosted fallback path.
          if (mode == GlassRenderMode.frosted)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      innerRim,
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );

    if (mode == GlassRenderMode.liveBlur) {
      return ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: panel,
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: panel,
    );
  }
}
