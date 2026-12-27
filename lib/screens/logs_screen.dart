import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_logger.dart';
import '../src/rust/api/telemetry.dart';
import '../theme/chicane_theme.dart';

class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key, required this.isDark});

  final bool isDark;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  LogLevel? _filter;
  TelemetryCheckReport? _telemetryReport;
  bool _runningTelemetry = false;

  Future<void> _runTelemetryCheck() async {
    if (_runningTelemetry) return;
    HapticFeedback.selectionClick();
    setState(() => _runningTelemetry = true);
    try {
      final report = await runSyntheticTelemetryCheck();
      AppLogger.instance.info(
        'telemetry',
        'Circle ${report.circleMeasuredDeg.toStringAsFixed(1)}/${report.circleExpectedDeg.toStringAsFixed(1)} deg, '
            'dropout ${report.dropoutHoldDeg.toStringAsFixed(1)} deg, '
            'bias ${report.straightBiasDeg.toStringAsFixed(2)} deg, '
            'trk ${report.compressionRatio.toStringAsFixed(1)}x '
            '(${report.passed ? "PASS" : "FAIL"})',
      );
      if (!mounted) return;
      setState(() {
        _telemetryReport = report;
      });
    } catch (err, stack) {
      AppLogger.instance.error('telemetry', err, stack);
    } finally {
      if (mounted) {
        setState(() => _runningTelemetry = false);
      }
    }
  }

  Future<void> _share() async {
    HapticFeedback.selectionClick();
    try {
      await AppLogger.instance.shareLogs();
    } catch (err) {
      AppLogger.instance.error('logs', 'Share sheet failed: $err');
      await Clipboard.setData(ClipboardData(text: AppLogger.instance.exportText()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Share unavailable. Logs copied to clipboard.')),
      );
    }
  }

  Future<void> _copy() async {
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: AppLogger.instance.exportText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Logs copied to clipboard.')),
    );
  }

  void _showMapCredits() {
    final isDark = widget.isDark;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;

    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            'Map & Data Licenses',
            style: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vector tiles and Liberty base style by OpenFreeMap (OpenMapTiles schema).',
                style: TextStyle(color: ink, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(
                'Map data copyright OpenStreetMap contributors (ODbL).',
                style: TextStyle(color: muted, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              Text(
                'Elevation hillshading from AWS Open Data Terrain Tiles (Terrarium format, Tilezen and contributors).',
                style: TextStyle(color: muted, fontSize: 12, height: 1.4),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('CLOSE', style: ChicaneTheme.monoReadout(color: ink)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? ChicaneColors.asphalt : ChicaneColors.paper;
    final surface = isDark ? ChicaneColors.slate : ChicaneColors.cardLight;
    final border = isDark ? ChicaneColors.hairlineDark : ChicaneColors.hairlineLight;
    final ink = isDark ? ChicaneColors.bone : ChicaneColors.carbon;
    final muted = isDark ? ChicaneColors.mutedDark : ChicaneColors.mutedLight;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: ink,
        elevation: 0,
        title: Text(
          'DIAGNOSTIC LOGS',
          style: TextStyle(
            color: ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Copy logs',
            onPressed: _copy,
            icon: Icon(Icons.copy_outlined, color: ink),
          ),
          IconButton(
            tooltip: 'Clear logs',
            onPressed: () {
              HapticFeedback.selectionClick();
              AppLogger.instance.clear();
            },
            icon: Icon(Icons.delete_outline, color: ink),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: AppLogger.instance,
        builder: (context, _) {
          final all = AppLogger.instance.entries;
          final filtered = _filter == null
              ? all
              : all.where((e) => e.level == _filter).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    _FilterPill(
                      label: 'ALL',
                      selected: _filter == null,
                      ink: ink,
                      muted: muted,
                      border: border,
                      surface: surface,
                      onTap: () => setState(() => _filter = null),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'WARN',
                      selected: _filter == LogLevel.warn,
                      ink: ink,
                      muted: muted,
                      border: border,
                      surface: surface,
                      onTap: () => setState(() => _filter = LogLevel.warn),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'ERR',
                      selected: _filter == LogLevel.error,
                      ink: ChicaneColors.vermilion,
                      muted: muted,
                      border: border,
                      surface: surface,
                      onTap: () => setState(() => _filter = LogLevel.error),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: _runTelemetryCheck,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _telemetryReport == null
                                ? border
                                : (_telemetryReport!.passed ? ink : ChicaneColors.vermilion),
                          ),
                        ),
                        child: Text(
                          _runningTelemetry ? 'TEST...' : 'TEST CORE',
                          style: ChicaneTheme.monoReadout(
                            color: ink,
                            size: 10.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_telemetryReport != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: border),
                    ),
                    child: Text(
                      'RUST CORE ${_telemetryReport!.passed ? "PASS" : "FAIL"}  |  '
                      'Circle ${_telemetryReport!.circleMeasuredDeg.toStringAsFixed(1)}/${_telemetryReport!.circleExpectedDeg.toStringAsFixed(1)} deg  |  '
                      'Dropout ${_telemetryReport!.dropoutHoldDeg.toStringAsFixed(1)} deg  |  '
                      'Bias ${_telemetryReport!.straightBiasDeg.toStringAsFixed(2)} deg  |  '
                      'TRK ${_telemetryReport!.compressionRatio.toStringAsFixed(1)}x',
                      style: ChicaneTheme.monoReadout(
                        color: _telemetryReport!.passed ? ink : ChicaneColors.vermilion,
                        size: 10.5,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No matching entries.',
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => Divider(color: border, height: 1),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final levelColor = item.level == LogLevel.error
                              ? ChicaneColors.vermilion
                              : (item.level == LogLevel.warn ? ink : muted);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      item.level.name.toUpperCase(),
                                      style: ChicaneTheme.monoReadout(
                                        color: levelColor,
                                        size: 11,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      item.source,
                                      style: ChicaneTheme.monoReadout(
                                        color: muted,
                                        size: 11,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      _shortTime(item.timestamp),
                                      style: ChicaneTheme.monoReadout(
                                        color: muted,
                                        size: 10,
                                        weight: FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  item.message,
                                  style: ChicaneTheme.monoReadout(
                                    color: ink,
                                    size: 11.5,
                                    weight: FontWeight.w400,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                height: ChicaneMetrics.gloveTarget,
                child: ElevatedButton.icon(
                  onPressed: _share,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: bg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                    ),
                  ),
                  icon: const Icon(Icons.ios_share_outlined, size: 18),
                  label: Text(
                    'SHARE LOGS',
                    style: ChicaneTheme.monoReadout(
                      color: bg,
                      size: 13,
                      weight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _showMapCredits,
                child: Text(
                  'About & Data Licenses',
                  style: TextStyle(color: muted, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _shortTime(DateTime t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final ss = t.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.ink,
    required this.muted,
    required this.border,
    required this.surface,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color ink;
  final Color muted;
  final Color border;
  final Color surface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? ink : border),
        ),
        child: Text(
          label,
          style: ChicaneTheme.monoReadout(
            color: selected ? ink : muted,
            size: 11,
          ),
        ),
      ),
    );
  }
}
