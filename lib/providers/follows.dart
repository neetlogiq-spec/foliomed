import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/row_parsing.dart';
import '../services/supabase_service.dart';
import '../utils/haptics.dart';

/// The patients I follow ("My patients"). Private to me. A follow stays
/// for a week after discharge (the watch list; the database sets `until`),
/// and ends on transfer to a ward I'm not in.
class Follows extends ChangeNotifier {
  Follows({SupabaseClient? client}) : _injected = client;

  final SupabaseClient? _injected;
  SupabaseClient get _client => _injected ?? supabase;

  /// Patient id → end of the follow (null = while admitted).
  Map<String, DateTime?> _until = const {};
  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  String? _uid;

  bool _current(DateTime? until, DateTime now) => until == null || until.isAfter(now);

  /// Everyone I follow right now (admitted, or discharged this week).
  Set<String> get ids {
    final now = DateTime.now();
    return {for (final e in _until.entries) if (_current(e.value, now)) e.key};
  }

  /// Discharged patients I still follow, with when each drops off.
  Map<String, DateTime> get watchlist {
    final now = DateTime.now();
    return {for (final e in _until.entries) if (e.value != null && e.value!.isAfter(now)) e.key: e.value!};
  }

  bool follows(String patientId) => _until.containsKey(patientId) && _current(_until[patientId], DateTime.now());

  void watch(String? uid) {
    if (uid == _uid && _sub != null) return;
    _uid = uid;
    _sub?.cancel();
    _sub = null;
    if (uid == null) {
      _until = const {};
      notifyListeners();
      return;
    }
    _sub = _client
        .from('patient_follows')
        .stream(primaryKey: ['user_id', 'patient_id'])
        .eq('user_id', uid)
        .listen((rows) {
      _until = {for (final r in rows) r['patient_id'] as String: parseTimestampOrNull(r['until'])};
      notifyListeners();
    }, onError: (Object _) {});
  }

  /// Follows or unfollows; returns the new state.
  Future<bool> toggle(String patientId) async {
    final uid = _uid;
    if (uid == null) return false;
    final now = !follows(patientId);
    // Show it straight away; the stream confirms (and sets the end date).
    final before = _until;
    _until = now ? {..._until, patientId: null} : ({..._until}..remove(patientId));
    notifyListeners();
    try {
      if (now) {
        await _client.from('patient_follows').upsert({'user_id': uid, 'patient_id': patientId});
      } else {
        await _client.from('patient_follows').delete().eq('user_id', uid).eq('patient_id', patientId);
      }
      Haptics.selection();
    } catch (_) {
      _until = before;
      notifyListeners();
      rethrow;
    }
    return now;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
