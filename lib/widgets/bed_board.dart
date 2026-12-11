import 'package:flutter/material.dart';

import '../clinical/patient_status.dart';
import '../clinical/stay.dart';
import '../models/patient.dart';
import '../screens/patients/patient_board.dart';
import '../screens/patients/patient_screen.dart';
import '../utils/app_theme.dart';
import '../utils/app_typography.dart';
import 'patient_row.dart';
import 'status_dot.dart';

/// The ward as beds: one tile per occupied bed, in bed order, with the
/// status colour, hospital day and anything overdue. Tap a tile for the
/// patient. FolioMed doesn't keep a list of empty beds, so only occupied
/// beds show.
class BedBoard extends StatelessWidget {
  const BedBoard({super.key, required this.patients, required this.signals, this.onReturn});

  final List<Patient> patients;
  final Map<String, PatientSignals> signals;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(builder: (context, box) {
      // About 112 pt per tile, wider when text is larger.
      final columns = (box.maxWidth / (112 * scale.clamp(1, 1.8))).floor().clamp(1, 8);
      const gap = 8.0;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final p in patients)
            SizedBox(
              width: width,
              child: BedTile(
                key: ValueKey(p.id),
                patient: p,
                signals: signals[p.id] ?? PatientSignals.none,
                now: now,
                onReturn: onReturn,
              ),
            ),
        ],
      );
    });
  }
}

class BedTile extends StatelessWidget {
  const BedTile({super.key, required this.patient, required this.signals, required this.now, this.onReturn});

  final Patient patient;
  final PatientSignals signals;
  final DateTime now;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final s = signals;
    final status = s.status;
    final stay = stayBadges(p, now);
    final alerts = s.urgentNotes + s.overdueReminders;
    final tint = status == null ? AppColors.textSecondary : statusColor(status.level);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [
        p.bedNumber.isEmpty ? 'No bed' : 'Bed ${p.bedNumber}',
        p.name,
        if (status != null) status.label,
        if (stay != null) 'Hospital ${stay.day.toLowerCase()}',
        if (stay?.pod != null) 'post-op day ${stay!.pod!.substring(4)}',
        if (alerts > 0) '$alerts overdue or urgent',
        if (s.openJobs > 0) '${s.openJobs} open job${s.openJobs == 1 ? '' : 's'}',
        if (s.consults.any((c) => c.awaiting)) 'Consult awaited',
      ].join('. '),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PatientScreen(patientId: p.id)));
            onReturn?.call();
          },
          child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: tint, width: 4))),
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      p.bedNumber.isEmpty ? '–' : p.bedNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title3(color: AppColors.textPrimary, weight: FontWeight.w700)
                          .copyWith(fontFeatures: AppTypography.tabular),
                    ),
                  ),
                  if (status != null) StatusDot(status: status, size: 10),
                ]),
                const SizedBox(height: 2),
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote(color: AppColors.textPrimary, weight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  if (stay != null) StayBadge(stay.day),
                  if (stay?.pod != null) StayBadge(stay!.pod!, postOp: true),
                  if (alerts > 0) _Count(Icons.alarm, alerts, AppColors.danger),
                  if (s.openJobs > 0) _Count(Icons.checklist, s.openJobs, AppColors.textSecondary),
                  if (s.consults.any((c) => c.awaiting))
                    _Count(Icons.forum_outlined, s.consults.where((c) => c.awaiting).length, AppColors.primary),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.icon, this.count, this.color);
  final IconData icon;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 2),
        Text('$count',
            style: AppTypography.caption2(color: color, weight: FontWeight.w600)
                .copyWith(fontFeatures: AppTypography.tabular)),
      ]);
}
