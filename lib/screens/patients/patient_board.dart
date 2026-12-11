import '../../clinical/patient_status.dart';
import '../../clinical/stay.dart';
import '../../models/consult.dart';
import '../../models/newborn_tracking.dart';
import '../../models/note.dart';
import '../../models/observation.dart';
import '../../models/patient.dart';
import '../../models/patient_reminder.dart';
import '../../models/ward.dart';
import '../../models/ward_job.dart';

/// What a patient row shows beside the name — worked out once per list.
class PatientSignals {
  const PatientSignals({
    this.phototherapy = false,
    this.overdueReminders = 0,
    this.openJobs = 0,
    this.urgentJobs = 0,
    this.urgentNotes = 0,
    this.latestWeightG,
    this.status,
    this.followed = false,
    this.involved = false,
    this.consults = const [],
    this.newConsult = false,
  });

  static const none = PatientSignals();

  final bool phototherapy;
  final int overdueReminders;
  final int openJobs;

  /// Open jobs that are urgent or past their time.
  final int urgentJobs;

  /// Urgent notes nobody has confirmed.
  final int urgentNotes;
  final int? latestWeightG;

  /// The status dot (admitted patients on the board), or null.
  final PatientStatusResult? status;

  /// I follow this patient (star).
  final bool followed;

  /// I wrote a note on them in the last 48 h, or have an open job for them.
  final bool involved;

  /// Specialties waiting to see them, or seen in the last 48 h.
  final List<ConsultChip> consults;

  /// Referred or seen by another specialty in the last 48 h.
  final bool newConsult;

  /// In "My patients".
  bool get mine => followed || involved;

  /// Red or amber dot; without a status, any urgent task.
  bool get needsAttention =>
      status?.needsAttention ?? (overdueReminders > 0 || urgentJobs > 0 || urgentNotes > 0);

  /// 3 red, 2 amber, 1 green, 0 grey / none — for "Needs Attention First".
  int get attentionRank => status?.level.index ?? (needsAttention ? StatusLevel.act.index : 0);

  PatientSignals withStatus(PatientStatusResult s, {bool? followed, bool? involved}) => PatientSignals(
        phototherapy: phototherapy,
        overdueReminders: overdueReminders,
        openJobs: openJobs,
        urgentJobs: urgentJobs,
        urgentNotes: urgentNotes,
        latestWeightG: latestWeightG,
        status: s,
        followed: followed ?? this.followed,
        involved: involved ?? this.involved,
        consults: consults,
        newConsult: newConsult,
      );
}

/// Signals for every patient id that has any.
Map<String, PatientSignals> patientSignals({
  required DateTime now,
  required Iterable<PatientReminder> reminders,
  required Iterable<WardJob> jobs,
  required Iterable<Note> notes,
  Set<String> phototherapy = const {},
  Map<String, int> latestWeightG = const {},
  Iterable<Consult> consults = const [],
}) {
  final overdue = <String, int>{}, open = <String, int>{}, urgentJob = <String, int>{}, urgentNote = <String, int>{};
  void bump(Map<String, int> m, String id) => m[id] = (m[id] ?? 0) + 1;
  for (final r in reminders) {
    if (r.isOverdueAt(now)) bump(overdue, r.patientId);
  }
  for (final j in jobs) {
    if (j.isDone) continue;
    bump(open, j.patientId);
    if (j.urgent || j.isOverdueAt(now)) bump(urgentJob, j.patientId);
  }
  for (final n in notes) {
    if (n.isUrgent && !n.isConfirmed) bump(urgentNote, n.patientId);
  }
  final chips = consultChips(consults, now);
  final newConsults = patientsWithNewConsults(consults, now);
  final ids = {
    ...overdue.keys, ...open.keys, ...urgentNote.keys, ...phototherapy, ...latestWeightG.keys,
    ...chips.keys, ...newConsults,
  };
  return {
    for (final id in ids)
      id: PatientSignals(
        phototherapy: phototherapy.contains(id),
        overdueReminders: overdue[id] ?? 0,
        openJobs: open[id] ?? 0,
        urgentJobs: urgentJob[id] ?? 0,
        urgentNotes: urgentNote[id] ?? 0,
        latestWeightG: latestWeightG[id],
        consults: chips[id] ?? const [],
        newConsult: newConsults.contains(id),
      ),
  };
}

/// [signals] plus a status dot for every admitted patient, using their
/// ward's type ([wardKinds] by ward id; unknown wards count as Other).
Map<String, PatientSignals> withStatuses({
  required DateTime now,
  required Iterable<Patient> admitted,
  required Map<String, PatientSignals> signals,
  required Map<String, WardKind> wardKinds,
  Map<String, BilirubinReading> latestBilirubin = const {},
  Map<String, Observation> latestObservation = const {},
  Set<String> followed = const {},
  Set<String> involved = const {},
}) {
  final out = {...signals};
  for (final p in admitted) {
    if (!p.isActive) continue;
    final s = signals[p.id] ?? PatientSignals.none;
    out[p.id] = s.withStatus(patientStatus(StatusInputs(
      patient: p,
      wardKind: wardKinds[p.wardId] ?? WardKind.other,
      now: now,
      urgentNotes: s.urgentNotes,
      overdueReminders: s.overdueReminders,
      urgentJobs: s.urgentJobs,
      latestBilirubin: latestBilirubin[p.id],
      phototherapyRunning: s.phototherapy,
      latestWeightG: s.latestWeightG,
      latestObservation: latestObservation[p.id],
    )), followed: followed.contains(p.id), involved: involved.contains(p.id));
  }
  return out;
}

/// Patients [uid] is involved with: wrote a note on in the last
/// [window], or has an open job assigned for.
Set<String> involvedPatients({
  required String uid,
  required DateTime now,
  required Iterable<Note> notes,
  required Iterable<WardJob> jobs,
  Duration window = const Duration(hours: 48),
}) {
  if (uid.isEmpty) return const {};
  return {
    for (final n in notes)
      if (n.authorId == uid && now.difference(n.createdAt) <= window) n.patientId,
    for (final j in jobs)
      if (!j.isDone && j.assignedTo == uid) j.patientId,
  };
}

/// Consultant and tag filters on the board (null = any).
bool matchesTeamFilter(Patient p, {String? consultant, String? tag}) =>
    (consultant == null || (p.consultant?.trim().toLowerCase() ?? '') == consultant.toLowerCase()) &&
    (tag == null || p.tags.contains(tag));

/// Consultants named on these patients, A–Z (case-insensitive, first spelling kept).
List<String> consultantsOf(Iterable<Patient> patients) {
  final seen = <String, String>{};
  for (final p in patients) {
    final c = p.consultant?.trim() ?? '';
    if (c.isNotEmpty) seen.putIfAbsent(c.toLowerCase(), () => c);
  }
  return seen.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

enum PatientFilter {
  admitted('Admitted'),
  mine('My Patients'),
  attention('Needs Attention'),
  dischargeDue('Discharges Due'),
  consults('New Consults'),
  newborns('Newborns'),
  phototherapy('Phototherapy'),
  discharged('Discharged');

  const PatientFilter(this.label);
  final String label;

  /// Only shown above the list when something matches (or it's selected).
  bool get onlyWhenUsed => this == dischargeDue || this == consults;

  bool keeps(Patient p, PatientSignals s, [DateTime? now]) => switch (this) {
        admitted || discharged => true,
        mine => s.mine,
        attention => s.needsAttention,
        dischargeDue => isDischargeDue(p, now ?? DateTime.now()),
        consults => s.newConsult,
        newborns => p.bornAt != null,
        phototherapy => s.phototherapy,
      };
}

enum PatientSort {
  bed('Bed'),
  name('Name'),
  newest('Newest'),
  attention('Needs Attention First'),
  consultant('Consultant'),
  age('Age, Youngest First'),
  admissionType('Admission Type'),
  postOp('Post-op Day');

  const PatientSort(this.label);
  final String label;
}

/// Beds sort as people read them: 2 before 10, "4A" after "4".
int compareBeds(String a, String b) {
  if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1; // no bed last
  final na = int.tryParse(RegExp(r'^\d+').stringMatch(a) ?? '');
  final nb = int.tryParse(RegExp(r'^\d+').stringMatch(b) ?? '');
  if (na != null && nb != null && na != nb) return na.compareTo(nb);
  if ((na == null) != (nb == null)) return na == null ? 1 : -1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Short label for the sort button.
String sortButtonLabel(PatientSort s) => switch (s) {
      PatientSort.attention => 'Attention',
      PatientSort.age => 'Age',
      PatientSort.admissionType => 'Type',
      PatientSort.postOp => 'POD',
      _ => s.label,
    };

List<Patient> sortPatients(List<Patient> list, PatientSort sort, Map<String, PatientSignals> signals,
    [DateTime? now]) {
  final at = now ?? DateTime.now();
  int byBed(Patient a, Patient b) {
    final c = compareBeds(a.bedNumber, b.bedNumber);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  final out = [...list];
  switch (sort) {
    case PatientSort.bed:
      out.sort(byBed);
    case PatientSort.name:
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    case PatientSort.newest:
      out.sort((a, b) => b.admittedAt.compareTo(a.admittedAt));
    case PatientSort.attention:
      out.sort((a, b) {
        final ra = signals[a.id]?.attentionRank ?? 0, rb = signals[b.id]?.attentionRank ?? 0;
        if (ra != rb) return rb.compareTo(ra);
        return byBed(a, b);
      });
    case PatientSort.consultant:
      // A–Z by consultant, patients without one last.
      out.sort((a, b) {
        final ca = a.consultant?.trim().toLowerCase() ?? '', cb = b.consultant?.trim().toLowerCase() ?? '';
        if (ca.isEmpty != cb.isEmpty) return ca.isEmpty ? 1 : -1;
        final c = ca.compareTo(cb);
        return c != 0 ? c : byBed(a, b);
      });
    case PatientSort.age:
      out.sort((a, b) {
        final c = ageInDays(a, at).compareTo(ageInDays(b, at));
        return c != 0 ? c : byBed(a, b);
      });
    case PatientSort.admissionType:
      // Emergency, elective, referred, then not set.
      out.sort((a, b) {
        final ta = a.admissionType?.index ?? AdmissionType.values.length;
        final tb = b.admissionType?.index ?? AdmissionType.values.length;
        return ta != tb ? ta.compareTo(tb) : byBed(a, b);
      });
    case PatientSort.postOp:
      // Most recent surgery first (POD 0 at the top); no surgery last.
      out.sort((a, b) {
        final pa = postOpDay(a.operatedOn, at), pb = postOpDay(b.operatedOn, at);
        if ((pa == null) != (pb == null)) return pa == null ? 1 : -1;
        if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
        return byBed(a, b);
      });
  }
  return out;
}
