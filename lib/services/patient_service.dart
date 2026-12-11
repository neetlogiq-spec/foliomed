import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/patient.dart';
import '../models/row_parsing.dart';
import 'usage_counters.dart';
import 'supabase_service.dart';

class PatientService {
  final SupabaseClient _client;

  PatientService({SupabaseClient? client}) : _client = client ?? supabase;

  SupabaseQueryBuilder get _patients => _client.from(Tables.patients);

  /// Even a busy ward rarely has >100 active patients; 200 is a generous cap.
  static const int kPatientsListCap = 200;

  /// Discharged patients shown in the "Discharged" list, newest first.
  static const int kDischargedListCap = 100;

  /// Most recent patients (any status) kept live per ward set.
  static const int kLiveRowCap = 1000;

  /// Patients on [wardIds] with [status]. The live query is filtered on
  /// `ward_id` only — realtime doesn't tell a query filtered on `status`
  /// that a patient was discharged or readmitted, so they'd stay in the
  /// wrong list. Status is applied here; [limit] caps the result.
  Stream<List<Patient>> _byStatus(
    String status,
    Set<String> wardIds, {
    required int limit,
  }) {
    return _patients
        .stream(primaryKey: ['id'])
        .inFilter('ward_id', wardIds.toList())
        .order('admitted_at', ascending: false)
        .limit(kLiveRowCap)
        .map((rows) {
          final out = [
            for (final p in rows.map(Patient.fromRow))
              if (p.status.name == status) p,
          ];
          if (status == 'discharged') {
            out.sort((a, b) => (b.dischargedAt ?? b.admittedAt).compareTo(a.dischargedAt ?? a.admittedAt));
          }
          return out.length > limit ? out.sublist(0, limit) : out;
        });
  }

  Stream<List<Patient>> getActivePatientsForWards(List<String> wardIds) {
    if (wardIds.isEmpty) return Stream.value(const []);
    return _byStatus('admitted', wardIds.toSet(),
        limit: kPatientsListCap);
  }

  Stream<List<Patient>> getPatientsByWard(String wardId) =>
      getActivePatientsForWards([wardId]);

  Stream<List<Patient>> getDischargedPatientsForWards(List<String> wardIds) {
    if (wardIds.isEmpty) return Stream.value(const []);
    return _byStatus('discharged', wardIds.toSet(),
        limit: kDischargedListCap);
  }

  /// Live view of one patient (status, ward and bed change under you when a
  /// teammate discharges or transfers them).
  Stream<Patient?> watchPatient(String patientId) {
    return _patients
        .stream(primaryKey: ['id'])
        .eq('id', patientId)
        .map((rows) => rows.isEmpty ? null : Patient.fromRow(rows.first));
  }

  Future<Patient?> getPatient(String patientId) async {
    final row = await _patients.select().eq('id', patientId).maybeSingle();
    return row == null ? null : Patient.fromRow(row);
  }

  Future<String> addPatient(Patient patient) async {
    final row = await _patients
        .insert({...patient.toRow(), 'unit_id': patient.unitId})
        .select('id')
        .single();
    // No patient details: the activity feed is read across all wards (admins).
    UsageCounters.bump('patient', summary: 'A patient was admitted');
    return row['id'] as String;
  }

  /// Throws if nothing was updated (RLS blocks silently with zero rows).
  Future<void> updatePatient(Patient patient) async {
    final rows = await _patients
        .update(patient.toRow())
        .eq('id', patient.id)
        .select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.",
          code: '42501');
    }
  }

  /// Discharge with an optional summary; logged on the patient's timeline.
  Future<void> dischargePatient(String patientId, {String summary = ''}) =>
      _client.rpc('discharge_patient', params: {
        'p_patient': patientId,
        'p_summary': summary.trim(),
      });

  Future<void> readmitPatient(String patientId) =>
      _client.rpc('readmit_patient', params: {'p_patient': patientId});

  /// Moves the patient — with their notes and replies — to another ward.
  /// The caller must belong to both wards (enforced by the database).
  Future<void> transferPatient(
    String patientId, {
    required String targetWardId,
    String reason = '',
    String? bedNumber,
  }) =>
      _client.rpc('transfer_patient', params: {
        'p_patient': patientId,
        'p_target_ward': targetWardId,
        'p_reason': reason.trim(),
        'p_bed': bedNumber?.trim(),
      });

  /// Moves the patient to [unitId] (null = unassigned); logged on the
  /// timeline.
  Future<void> moveToUnit(String patientId, String? unitId) => _client.rpc(
      'move_patient_unit', params: {'p_patient': patientId, 'p_unit': unitId});

  /// Records the AAP neurotoxicity risk factors (empty list = none).
  Future<void> setNeuroRiskFactors(String patientId, List<String> factors) async {
    final rows = await _patients
        .update({'neuro_risk_factors': factors})
        .eq('id', patientId)
        .select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.",
          code: '42501');
    }
  }

  /// Sets, reviews (same status again) or clears ([acuity] null) the
  /// status and support tags; logged on the timeline.
  Future<void> setStatus(String patientId,
          {required String? acuity, String? reason, List<String> supportTags = const []}) =>
      _client.rpc('set_patient_status', params: {
        'p_patient': patientId,
        'p_acuity': acuity,
        'p_reason': reason,
        'p_tags': supportTags,
      });

  /// I-PASS summary; blank clears it. Who/when are stamped by the server.
  Future<void> setHandoverSummary(String patientId, String summary) async {
    final rows = await _patients
        .update({'handover_summary': summary.trim().isEmpty ? null : summary.trim()})
        .eq('id', patientId)
        .select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.", code: '42501');
    }
  }

  /// Consultant (null clears); any ward member.
  Future<void> setConsultant(String patientId, String? name) async {
    final rows = await _patients
        .update({'consultant': name == null || name.trim().isEmpty ? null : name.trim()})
        .eq('id', patientId)
        .select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.", code: '42501');
    }
  }

  /// Clinical tags; any ward member.
  Future<void> setTags(String patientId, List<String> tags) async {
    final rows = await _patients.update({'tags': tags}).eq('id', patientId).select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.", code: '42501');
    }
  }

  /// Day of surgery for the post-op day (null clears); any ward member.
  Future<void> setSurgeryDate(String patientId, DateTime? day) =>
      _setColumns(patientId, {'operated_on': toDateOrNull(day)});

  /// Planned discharge day (null clears); any ward member.
  Future<void> setPlannedDischarge(String patientId, DateTime? day) =>
      _setColumns(patientId, {'expected_discharge_on': toDateOrNull(day)});

  Future<void> _setColumns(String patientId, Map<String, dynamic> values) async {
    final rows = await _patients.update(values).eq('id', patientId).select('id');
    if (rows.isEmpty) {
      throw const PostgrestException(
          message: "You can't edit this patient — you may no longer be in their ward.", code: '42501');
    }
  }

  /// Notes and their comments cascade-delete in Postgres.
  Future<void> deletePatient(String patientId) async {
    await _patients.delete().eq('id', patientId);
  }

  Stream<int> getPatientCount(String wardId) =>
      getPatientsByWard(wardId).map((patients) => patients.length);
}
