import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'chicane_theme.dart';

/// Loads and caches the Liquid Glass GLSL refraction shader once at startup.
class LiquidGlassShader {
  LiquidGlassShader._();

  static ui.FragmentProgram? _program;
  static bool _failed = false;

  static bool get isAvailable =>
      !_failed && _program != null && ui.ImageFilter.isShaderFilterSupported;

  static Future<void> warmUp() async {
    if (_program != null || _failed) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (_) {
      _failed = true;
    }
  }

  static ui.FragmentShader createInstance() {
    return _program!.fragmentShader();
  }
}

/// Lightweight Apple-style Liquid Glass panel using purely local shader UVs.
/// No GlobalKey, no post-frame measuring, and no extra setState rebuilds.
class GlassPanel extends StatefulWidget {
  const GlassPanel({
    super.key,
    required this.isDark,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.borderRadius = ChicaneMetrics.panelRadius,
    this.refraction = 6.5,
  });

  final bool isDark;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double refraction;

  @override
  State<GlassPanel> createState() => _GlassPanelState();
}

class _GlassPanelState extends State<GlassPanel> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (LiquidGlassShader.isAvailable) {
      _shader = LiquidGlassShader.createInstance();
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final isDark = widget.isDark;

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.72);

    final ui.ImageFilter filter;
    final shader = _shader;
    if (shader != null && LiquidGlassShader.isAvailable) {
      // Indices 0 and 1 (vec2 u_size) are auto-populated by Impeller with the exact panel texture size.
      shader.setFloat(2, widget.borderRadius * dpr);
      shader.setFloat(3, dpr);
      shader.setFloat(4, isDark ? 1.0 : 0.0);
      shader.setFloat(5, widget.refraction);
      filter = ui.ImageFilter.shader(shader);
    } else {
      filter = ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10);
    }

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: filter,
            child: Container(
              padding: widget.padding,
              decoration: BoxDecoration(
                borderRadius: radius,
                color: shader != null
                    ? Colors.transparent
                    : (isDark
                        ? ChicaneColors.asphalt.withValues(alpha: 0.42)
                        : ChicaneColors.paper.withValues(alpha: 0.46)),
                border: Border.all(color: borderColor, width: 0.65),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
