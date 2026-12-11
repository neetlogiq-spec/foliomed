import 'row_parsing.dart';

enum ConsultStatus {
  /// Referred, not yet seen.
  requested,

  /// Seen at least once; may come back for follow-up.
  seen,

  /// Signed off, or no longer needed.
  closed;

  static ConsultStatus fromName(String? value) =>
      ConsultStatus.values.where((s) => s.name == value).firstOrNull ?? ConsultStatus.requested;
}

/// A referral to another specialty and the opinion they gave
/// (`patient_consults`). Written only through the consult RPCs.
class Consult {
  const Consult({
    required this.id,
    required this.patientId,
    required this.wardId,
    required this.specialty,
    this.reason,
    this.urgent = false,
    this.status = ConsultStatus.requested,
    required this.requestedAt,
    this.requestedByName,
    this.seenAt,
    this.seenBy,
    this.opinion,
    this.recordedByName,
    this.closedAt,
    this.closedByName,
  });

  final String id;
  final String patientId;
  final String wardId;
  final String specialty;
  final String? reason;
  final bool urgent;
  final ConsultStatus status;
  final DateTime requestedAt;
  final String? requestedByName;

  /// When their latest opinion was recorded.
  final DateTime? seenAt;

  /// The visiting doctor's name, as written by the ward.
  final String? seenBy;
  final String? opinion;
  final String? recordedByName;
  final DateTime? closedAt;
  final String? closedByName;

  bool get isOpen => status != ConsultStatus.closed;
  bool get awaiting => status == ConsultStatus.requested;

  factory Consult.fromRow(DbRow row) => Consult(
        id: row['id'] as String? ?? '',
        patientId: row['patient_id'] as String? ?? '',
        wardId: row['ward_id'] as String? ?? '',
        specialty: row['specialty'] as String? ?? '',
        reason: row['reason'] as String?,
        urgent: row['urgent'] as bool? ?? false,
        status: ConsultStatus.fromName(row['status'] as String?),
        requestedAt: parseTimestamp(row['requested_at']),
        requestedByName: row['requested_by_name'] as String?,
        seenAt: parseTimestampOrNull(row['seen_at']),
        seenBy: row['seen_by'] as String?,
        opinion: row['opinion'] as String?,
        recordedByName: row['recorded_by_name'] as String?,
        closedAt: parseTimestampOrNull(row['closed_at']),
        closedByName: row['closed_by_name'] as String?,
      );
}

/// Specialties offered when referring, with the short name the board uses.
/// Anything else can be typed in.
const List<(String, String)> kSpecialties = [
  ('Paediatric Surgery', 'Surgery'),
  ('Cardiology', 'Cardio'),
  ('Neurology', 'Neuro'),
  ('Nephrology', 'Nephro'),
  ('Pulmonology', 'Pulm'),
  ('Gastroenterology', 'GI'),
  ('Endocrinology', 'Endo'),
  ('Haematology', 'Haem'),
  ('Oncology', 'Onc'),
  ('Infectious Diseases', 'ID'),
  ('Neurosurgery', 'Neurosurg'),
  ('Cardiothoracic Surgery', 'CTVS'),
  ('Orthopaedics', 'Ortho'),
  ('Urology', 'Uro'),
  ('ENT', 'ENT'),
  ('Ophthalmology', 'Eye'),
  ('Dermatology', 'Derm'),
  ('Psychiatry', 'Psych'),
  ('Genetics', 'Genetics'),
  ('Physiotherapy', 'Physio'),
  ('Dietetics', 'Diet'),
  ('Anaesthesia', 'Anaes'),
  ('Radiology', 'Radiology'),
  ('Obstetrics', 'Obs'),
  ('Dental', 'Dental'),
  ('Social Work', 'Social'),
];

/// Short name for a chip: from [kSpecialties], else the name cut to 10 letters.
String specialtyShortName(String specialty) {
  final s = specialty.trim();
  for (final (name, short) in kSpecialties) {
    if (name.toLowerCase() == s.toLowerCase()) return short;
  }
  return s.length <= 10 ? s : '${s.substring(0, 9)}…';
}

/// One chip on a patient's row: a specialty waiting to see them, or one
/// that gave an opinion in the last [kConsultChipWindow].
class ConsultChip {
  const ConsultChip(this.consult);
  final Consult consult;

  String get label => specialtyShortName(consult.specialty);
  bool get awaiting => consult.awaiting;
}

/// How long a seen consult stays on the board.
const kConsultChipWindow = Duration(hours: 48);

/// Chips per patient: every referral still waiting, and every specialty seen
/// within [kConsultChipWindow]; urgent and waiting first, then A–Z.
Map<String, List<ConsultChip>> consultChips(Iterable<Consult> consults, DateTime now) {
  final out = <String, List<ConsultChip>>{};
  for (final c in consults) {
    final recent = c.seenAt != null && now.difference(c.seenAt!) <= kConsultChipWindow;
    if ((c.awaiting && c.isOpen) || recent) (out[c.patientId] ??= []).add(ConsultChip(c));
  }
  for (final list in out.values) {
    list.sort((a, b) {
      if (a.awaiting != b.awaiting) return a.awaiting ? -1 : 1;
      if (a.consult.urgent != b.consult.urgent) return a.consult.urgent ? -1 : 1;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
  }
  return out;
}

/// Patients with consult activity — referred or seen — in the last [window].
Set<String> patientsWithNewConsults(Iterable<Consult> consults, DateTime now,
        {Duration window = kConsultChipWindow}) =>
    {
      for (final c in consults)
        if (now.difference(c.requestedAt) <= window || (c.seenAt != null && now.difference(c.seenAt!) <= window))
          c.patientId,
    };
