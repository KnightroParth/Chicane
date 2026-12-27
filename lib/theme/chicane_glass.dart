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

/// Shared backdrop group key wrapper so non-overlapping glass panels capture the
/// live map texture once per frame instead of once per panel.
class GlassBackdropScope extends StatelessWidget {
  const GlassBackdropScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return BackdropGroup(child: child);
  }
}

/// Lightweight Apple-style Liquid Glass panel using the exact physical screen rect
/// so convex bezel refraction aligns with each pill's real edges even after resize.
class GlassPanel extends StatefulWidget {
  const GlassPanel({
    super.key,
    required this.isDark,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.borderRadius = ChicaneMetrics.panelRadius,
    this.refraction = 7.5,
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
  final GlobalKey _boxKey = GlobalKey();
  ui.FragmentShader? _shader;
  Rect _panelRectPx = Rect.zero;
  double _dpr = 1.0;

  @override
  void initState() {
    super.initState();
    if (LiquidGlassShader.isAvailable) {
      _shader = LiquidGlassShader.createInstance();
    }
    _scheduleMeasure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dpr = MediaQuery.devicePixelRatioOf(context);
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant GlassPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-measure whenever content or dimensions can change (e.g. "CORE ..." -> "CORE 0.1.0").
    _scheduleMeasure();
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    final ctx = _boxKey.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;
    final next = Rect.fromLTWH(
      origin.dx * _dpr,
      origin.dy * _dpr,
      size.width * _dpr,
      size.height * _dpr,
    );
    if ((next.left - _panelRectPx.left).abs() > 0.5 ||
        (next.top - _panelRectPx.top).abs() > 0.5 ||
        (next.width - _panelRectPx.width).abs() > 0.5 ||
        (next.height - _panelRectPx.height).abs() > 0.5) {
      setState(() {
        _panelRectPx = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    final isDark = widget.isDark;

    final fallbackBorderColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.72);

    final ui.ImageFilter filter;
    final shader = _shader;
    if (shader != null && LiquidGlassShader.isAvailable) {
      shader.setFloat(2, _panelRectPx.left);
      shader.setFloat(3, _panelRectPx.top);
      shader.setFloat(4, _panelRectPx.width);
      shader.setFloat(5, _panelRectPx.height);
      shader.setFloat(6, widget.borderRadius * _dpr);
      shader.setFloat(7, _dpr);
      shader.setFloat(8, isDark ? 1.0 : 0.0);
      shader.setFloat(9, widget.refraction);
      filter = ui.ImageFilter.shader(shader);
    } else {
      filter = ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10);
    }

    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleMeasure();
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: RepaintBoundary(
          child: DecoratedBox(
            key: _boxKey,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.09),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter.grouped(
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
                    // Only draw a fallback border when the optical rim shader is unavailable.
                    border: shader != null
                        ? null
                        : Border.all(color: fallbackBorderColor, width: 0.65),
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp, damped tactile press feedback (subtle scale-down like iOS controls).
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.onTap,
    required this.child,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: Duration(milliseconds: _pressed ? 80 : 180),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
