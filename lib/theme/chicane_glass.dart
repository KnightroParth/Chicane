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

/// Apple-style optical Liquid Glass panel driven by an SDF refraction GLSL shader on Impeller.
/// Uses each panel's exact physical screen rect so background map roads bend around the bevel.
class GlassPanel extends StatefulWidget {
  const GlassPanel({
    super.key,
    required this.isDark,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.borderRadius = ChicaneMetrics.panelRadius,
    this.refraction = 13.0,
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dpr = MediaQuery.devicePixelRatioOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(covariant GlassPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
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

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.24)
        : Colors.white.withValues(alpha: 0.78);

    final shadow = BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
      blurRadius: 18,
      offset: const Offset(0, 6),
    );

    final ui.ImageFilter filter;
    final shader = _shader;
    if (shader != null && LiquidGlassShader.isAvailable) {
      // Indices 0 and 1 (vec2 u_size) are auto-populated by Impeller.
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
      filter = ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12);
    }

    return RepaintBoundary(
      child: DecoratedBox(
        key: _boxKey,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [shadow],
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
