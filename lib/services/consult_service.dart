import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/consult.dart';
import 'supabase_service.dart';

/// Referrals to other specialties and their opinions. Every write goes
/// through an RPC (migration 20261211020000_ward_watch) that stamps who and
/// when and adds a Consult note to the timeline. Doctors and the ward owner
/// write; every ward member reads.
class ConsultService {
  ConsultService({SupabaseClient? client}) : _client = client ?? supabase;
  final SupabaseClient _client;

  Stream<List<Consult>> watch(String patientId) => _client
      .from('patient_consults')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .order('requested_at')
      .map((rows) => rows.map(Consult.fromRow).toList());

  /// For the ward board: referrals still waiting, and anything referred or
  /// seen in the last [kConsultChipWindow].
  Future<List<Consult>> forBoard(List<String> patientIds) async {
    if (patientIds.isEmpty) return const [];
    final since = DateTime.now().subtract(kConsultChipWindow).toUtc().toIso8601String();
    final rows = await _client
        .from('patient_consults')
        .select()
        .inFilter('patient_id', patientIds)
        .or('status.eq.requested,requested_at.gte.$since,seen_at.gte.$since')
        .order('requested_at', ascending: false)
        .limit(2000);
    return rows.map(Consult.fromRow).toList();
  }

  Future<String> request(String patientId, {required String specialty, String? reason, bool urgent = false}) async {
    final id = await _client.rpc('request_consult', params: {
      'p_patient': patientId,
      'p_specialty': specialty,
      'p_reason': reason,
      'p_urgent': urgent,
    });
    return id as String;
  }

  Future<void> recordOpinion(String consultId, {String? seenBy, required String opinion}) =>
      _client.rpc('record_consult_opinion', params: {'p_id': consultId, 'p_seen_by': seenBy, 'p_opinion': opinion});

  Future<void> close(String consultId) => _client.rpc('close_consult', params: {'p_id': consultId});
}
