import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/ride_record.dart';
import '../services/ride_store.dart';
import '../theme/chicane_theme.dart';
import 'ride_detail_screen.dart';

class RidesScreen extends StatelessWidget {
  const RidesScreen({super.key, required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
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
          'RIDES',
          style: TextStyle(
            color: ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
      ),
      body: AnimatedBuilder(
        animation: RideStore.instance,
        builder: (context, _) {
          final rides = RideStore.instance.rides;
          if (rides.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No recorded rides yet.\nTap REC on the map before rolling out.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 13, height: 1.5),
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(ChicaneMetrics.edgePadding),
            itemCount: rides.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final ride = rides[index];
              final dt = DateTime.fromMillisecondsSinceEpoch(ride.startEpochMs);
              final dateLabel = _formatDate(dt);
              final peakLean = ride.peakLeftDeg >= ride.peakRightDeg
                  ? ride.peakLeftDeg
                  : ride.peakRightDeg;

              return Material(
                color: surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                  side: BorderSide(color: border),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => RideDetailScreen(ride: ride, isDark: isDark),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              dateLabel,
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${(ride.encodedBytes / 1024).toStringAsFixed(1)} KB',
                              style: ChicaneTheme.monoReadout(
                                color: muted,
                                size: 10.5,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.chevron_right, color: muted, size: 18),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _StatCell(
                              label: 'DIST',
                              value: '${ride.distanceKm.toStringAsFixed(2)} km',
                              ink: ink,
                              muted: muted,
                            ),
                            _StatCell(
                              label: 'TIME',
                              value: formatDurationShort(ride.elapsedS),
                              ink: ink,
                              muted: muted,
                            ),
                            _StatCell(
                              label: 'AVG',
                              value: '${ride.avgSpeedKmh.round()} km/h',
                              ink: ink,
                              muted: muted,
                            ),
                            _StatCell(
                              label: 'LEAN',
                              value: '${peakLean.round()} deg',
                              ink: ink,
                              muted: muted,
                            ),
                          ],
                        ),
                        if (ride.hazards.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: ChicaneColors.vermilion,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${ride.hazards.length} hazard mark${ride.hazards.length == 1 ? '' : 's'} queued locally',
                                style: TextStyle(color: muted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  String _formatDate(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}  $hh:$mm';
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    required this.ink,
    required this.muted,
  });

  final String label;
  final String value;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: ChicaneTheme.monoReadout(
              color: muted,
              size: 9.5,
              weight: FontWeight.w600,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: ChicaneTheme.monoReadout(
              color: ink,
              size: 13,
              weight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}
