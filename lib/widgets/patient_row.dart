import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../clinical/patient_status.dart';
import '../clinical/stay.dart';
import '../models/consult.dart';
import '../models/patient.dart';
import '../screens/patients/patient_board.dart';
import '../screens/patients/patient_screen.dart';
import '../utils/app_theme.dart';
import '../utils/app_typography.dart';
import 'patient_consults_section.dart';
import 'status_dot.dart';

/// A patient in a list, read like a ward board: bed on the left, who they
/// are and what's wrong, and status marks on the right.
class PatientRow extends StatelessWidget {
  const PatientRow({super.key, required this.patient, this.signals = PatientSignals.none, this.onReturn});

  final Patient patient;
  final PatientSignals signals;

  /// Called when the patient page closes (the board refreshes its data).
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final s = signals;
    final status = s.status;
    final hours = p.hoursSinceBirth();
    final stay = stayBadges(p, DateTime.now());
    final facts = [
      if (hours != null && hours < 24 * 7) '$hours h' else p.ageLabel,
      if (p.gender.isNotEmpty) p.gender,
      if (s.latestWeightG != null) '${(s.latestWeightG! / 1000).toStringAsFixed(2)} kg'
      else if (p.birthWeightG != null) '${(p.birthWeightG! / 1000).toStringAsFixed(2)} kg',
      if (p.consultant?.isNotEmpty ?? false) p.consultant!,
      if (p.isDischarged && p.dischargedAt != null) 'home ${DateFormat('d MMM').format(p.dischargedAt!)}',
    ].join(' · ');
    final marks = <(IconData, Color, String)>[
      if (s.urgentNotes > 0) (Icons.priority_high, AppColors.danger, '${s.urgentNotes} urgent note'),
      if (s.overdueReminders > 0) (Icons.alarm, AppColors.danger, '${s.overdueReminders} overdue reminder'),
      if (s.phototherapy) (Icons.light_mode, AppColors.warning, 'Under phototherapy'),
      for (final (topic, icon) in [
        (StatusTopic.bilirubin, Icons.show_chart),
        (StatusTopic.weight, Icons.monitor_weight_outlined),
        (StatusTopic.observations, Icons.monitor_heart_outlined),
      ])
        if (status?.reasons.where((r) => r.topic == topic && r.level.index >= StatusLevel.watch.index).firstOrNull
            case final r?)
          (icon, statusColor(r.level), r.text),
    ];

    return Semantics(
      button: true,
      label: [
        if (status != null)
          '${status.label}${status.needsReview ? ', review status' : ''}'
              '${status.reasons.isEmpty ? '' : ': ${status.reasons.where((r) => r.level.index >= StatusLevel.watch.index).map((r) => r.text).join(', ')}'}',
        if (p.bedNumber.isNotEmpty) 'Bed ${p.bedNumber}',
        p.name,
        if (s.followed) 'Following',
        if (stay != null) 'Hospital ${stay.day.toLowerCase()}${stay.pod == null ? '' : ', post-op day ${stay.pod!.substring(4)}'}',
        if (p.admissionType != null) '${p.admissionType!.label} admission',
        if (p.tags.isNotEmpty) 'Tags: ${p.tags.join(', ')}',
        facts,
        if (p.diagnosis.isNotEmpty) p.diagnosis,
        for (final m in marks) m.$3,
        if (s.openJobs > 0) '${s.openJobs} open job${s.openJobs == 1 ? '' : 's'}',
        if (s.consults.isNotEmpty)
          'Consults: ${s.consults.map((c) => '${c.consult.specialty} ${c.awaiting ? 'awaited' : 'seen'}').join(', ')}',
      ].join('. '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PatientScreen(patientId: p.id)));
          onReturn?.call();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                child: Row(children: [
                  SizedBox(
                    width: 16,
                    child: status == null
                        ? null
                        : Align(alignment: Alignment.centerRight, child: StatusDot(status: status, size: 10)),
                  ),
                  Expanded(
                    child: Text(
                      p.bedNumber.isEmpty ? '–' : p.bedNumber,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title3(
                        color: p.bedNumber.isEmpty ? AppColors.tertiaryLabel : AppColors.textPrimary,
                      ).copyWith(fontFeatures: AppTypography.tabular),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(color: AppColors.textPrimary, weight: FontWeight.w600)),
                      ),
                      if (s.followed)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(Icons.star_rounded, size: 16, color: AppColors.warning),
                        ),
                      if (stay != null) ...[
                        const SizedBox(width: 6),
                        StayBadge(stay.day),
                        if (stay.pod != null) ...[const SizedBox(width: 4), StayBadge(stay.pod!, postOp: true)],
                      ],
                    ]),
                    Text(facts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote(color: AppColors.textSecondary)),
                    if (p.diagnosis.isNotEmpty)
                      Text(p.diagnosis,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote(color: AppColors.textSecondary)),
                    if (p.tags.isNotEmpty || p.admissionType != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Wrap(spacing: 4, runSpacing: 3, children: [
                          if (p.admissionType != null) TagChip(p.admissionType!.label, muted: true),
                          for (final t in p.tags.take(4)) TagChip(t),
                          if (p.tags.length > 4) TagChip('+${p.tags.length - 4}'),
                        ]),
                      ),
                    if (s.consults.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(spacing: 4, runSpacing: 4, children: [
                          for (final c in s.consults) ConsultChipView(c, onTap: () => showConsultDetails(context, c.consult)),
                        ]),
                      ),
                  ],
                ),
              ),
              for (final (icon, color, _) in marks)
                Padding(padding: const EdgeInsets.only(left: 6), child: Icon(icon, size: 19, color: color)),
              if (s.openJobs > 0)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.checklist, size: 14, color: AppColors.textSecondary),
                    const SizedBox(width: 3),
                    Text('${s.openJobs}', style: AppTypography.caption1(color: AppColors.textSecondary, weight: FontWeight.w600)),
                  ]),
                ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: AppColors.tertiaryLabel),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small clinical-tag chip ("NPO", "Isolation"); [muted] for facts such
/// as the admission type.
class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.muted = false});
  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = muted ? AppColors.textSecondary : AppColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: muted ? AppColors.fill : AppColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(label, style: AppTypography.caption2(color: color, weight: FontWeight.w600)),
    );
  }
}

/// "Day 5" (hospital day) or "POD 2" (post-op day) beside the name.
class StayBadge extends StatelessWidget {
  const StayBadge(this.label, {super.key, this.postOp = false});
  final String label;
  final bool postOp;

  @override
  Widget build(BuildContext context) {
    final color = postOp ? AppColors.warning : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.5), width: 0.8),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(label,
          maxLines: 1,
          style: AppTypography.caption2(color: color, weight: FontWeight.w600)
              .copyWith(fontFeatures: AppTypography.tabular)),
    );
  }
}

/// A specialty on the board: outlined while their review is awaited,
/// filled once they've seen the patient (last 48 h). Tap for the opinion.
class ConsultChipView extends StatelessWidget {
  const ConsultChipView(this.chip, {super.key, this.onTap});
  final ConsultChip chip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = chip.consult;
    final color = c.urgent && chip.awaiting ? AppColors.danger : (AppColors.isDark ? AppColors.darkPrimary : AppColors.primary);
    return Tooltip(
      message: chip.awaiting ? '${c.specialty}: review awaited' : '${c.specialty}: seen',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 24),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: chip.awaiting ? null : color.withValues(alpha: 0.14),
            border: Border.all(color: color.withValues(alpha: chip.awaiting ? 0.7 : 0), width: 1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(chip.awaiting ? Icons.schedule : Icons.check, size: 12, color: color),
            const SizedBox(width: 3),
            Text(chip.label, style: AppTypography.caption1(color: color, weight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}
