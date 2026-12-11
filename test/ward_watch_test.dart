import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foliomed/clinical/stay.dart';
import 'package:foliomed/models/consult.dart';
import 'package:foliomed/models/patient.dart';
import 'package:foliomed/screens/patients/patient_board.dart';
import 'package:foliomed/widgets/bed_board.dart';
import 'package:foliomed/widgets/guided_tour.dart';
import 'package:foliomed/widgets/patient_row.dart';

final _now = DateTime(2026, 12, 11, 9, 30);

Patient _p(
  String id, {
  String bed = '',
  DateTime? admitted,
  DateTime? operated,
  DateTime? planned,
  AdmissionType? type,
  String? consultant,
  int age = 5,
  AgeUnit unit = AgeUnit.years,
  DateTime? born,
  PatientStatus status = PatientStatus.admitted,
}) =>
    Patient(
      id: id,
      name: 'P$id',
      age: age,
      ageUnit: unit,
      gender: '',
      wardId: 'w',
      bedNumber: bed,
      diagnosis: '',
      admittedAt: admitted ?? _now,
      operatedOn: operated,
      expectedDischargeOn: planned,
      admissionType: type,
      consultant: consultant,
      bornAt: born,
      status: status,
    );

Consult _c(
  String id,
  String patient,
  String specialty, {
  ConsultStatus status = ConsultStatus.requested,
  bool urgent = false,
  Duration ago = const Duration(hours: 1),
  Duration? seenAgo,
}) =>
    Consult(
      id: id,
      patientId: patient,
      wardId: 'w',
      specialty: specialty,
      urgent: urgent,
      status: status,
      requestedAt: _now.subtract(ago),
      seenAt: seenAgo == null ? null : _now.subtract(seenAgo),
      opinion: seenAgo == null ? null : 'Advice',
    );

void main() {
  group('stay', () {
    test('admission day is Day 1, counting calendar days', () {
      expect(hospitalDay(DateTime(2026, 12, 11, 0, 5), _now), 1);
      expect(hospitalDay(DateTime(2026, 12, 10, 23, 55), _now), 2);
      expect(hospitalDay(DateTime(2026, 12, 7, 14), _now), 5);
      // A clock a little ahead never gives Day 0.
      expect(hospitalDay(DateTime(2026, 12, 12, 1), _now), 1);
    });

    test('surgery day is POD 0; none before surgery or without a date', () {
      expect(postOpDay(DateTime(2026, 12, 11), _now), 0);
      expect(postOpDay(DateTime(2026, 12, 9), _now), 2);
      expect(postOpDay(DateTime(2026, 12, 12), _now), isNull);
      expect(postOpDay(null, _now), isNull);
    });

    test('badges only for admitted patients', () {
      final p = _p('a', admitted: DateTime(2026, 12, 7, 14), operated: DateTime(2026, 12, 9));
      final b = stayBadges(p, _now)!;
      expect(b.day, 'Day 5');
      expect(b.pod, 'POD 2');
      expect(stayBadges(_p('b'), _now)!.pod, isNull);
      expect(stayBadges(_p('c', status: PatientStatus.discharged), _now), isNull);
    });

    test('discharge due on or after the planned day, admitted only', () {
      expect(isDischargeDue(_p('a', planned: DateTime(2026, 12, 11)), _now), isTrue);
      expect(isDischargeDue(_p('a', planned: DateTime(2026, 12, 10)), _now), isTrue);
      expect(isDischargeDue(_p('a', planned: DateTime(2026, 12, 12)), _now), isFalse);
      expect(isDischargeDue(_p('a'), _now), isFalse);
      expect(
          isDischargeDue(_p('a', planned: DateTime(2026, 12, 10), status: PatientStatus.discharged), _now), isFalse);
    });

    test('relative day labels', () {
      expect(relativeDayLabel(DateTime(2026, 12, 11), _now), 'Today');
      expect(relativeDayLabel(DateTime(2026, 12, 12), _now), 'Tomorrow');
      expect(relativeDayLabel(DateTime(2026, 12, 10), _now), 'Yesterday');
      expect(relativeDayLabel(DateTime(2026, 12, 14), _now), 'In 3 days');
      expect(relativeDayLabel(DateTime(2026, 12, 8), _now), '3 days ago');
    });

    test('age in days uses birth time when known', () {
      expect(ageInDays(_p('a', age: 10, unit: AgeUnit.days), _now), 10);
      expect(ageInDays(_p('a', age: 2, unit: AgeUnit.years), _now), closeTo(730.5, 0.01));
      expect(ageInDays(_p('a', born: _now.subtract(const Duration(hours: 36))), _now), closeTo(1.5, 0.01));
    });
  });

  group('consults', () {
    test('chips: awaited, and seen within 48 h; urgent awaited first', () {
      final chips = consultChips([
        _c('1', 'a', 'Neurology'),
        _c('2', 'a', 'Cardiology', urgent: true),
        _c('3', 'a', 'Nephrology', status: ConsultStatus.seen, seenAgo: const Duration(hours: 5)),
        _c('4', 'a', 'Dermatology', status: ConsultStatus.seen, ago: const Duration(days: 5), seenAgo: const Duration(hours: 50)),
        _c('5', 'b', 'Orthopaedics', status: ConsultStatus.closed, ago: const Duration(days: 3)),
      ], _now);
      expect(chips['a']!.map((c) => c.label), ['Cardio', 'Neuro', 'Nephro']);
      expect(chips['a']!.first.awaiting, isTrue);
      expect(chips['a']!.last.awaiting, isFalse);
      expect(chips.containsKey('b'), isFalse);
    });

    test('short names: known specialties, typed ones cut to fit', () {
      expect(specialtyShortName('paediatric surgery'), 'Surgery');
      expect(specialtyShortName('Sleep'), 'Sleep');
      expect(specialtyShortName('Adolescent medicine'), 'Adolescen…');
    });

    test('new consults: referred or seen in the last 48 h', () {
      final ids = patientsWithNewConsults([
        _c('1', 'a', 'Neurology', ago: const Duration(hours: 10)),
        _c('2', 'b', 'Cardiology', status: ConsultStatus.seen, ago: const Duration(days: 4), seenAgo: const Duration(hours: 2)),
        _c('3', 'c', 'Nephrology', ago: const Duration(days: 4)),
      ], _now);
      expect(ids, {'a', 'b'});
    });

    test('row mapping', () {
      final c = Consult.fromRow({
        'id': 'k',
        'patient_id': 'p',
        'ward_id': 'w',
        'specialty': 'Cardiology',
        'reason': 'Murmur',
        'urgent': true,
        'status': 'seen',
        'requested_at': '2026-12-10T08:00:00Z',
        'seen_at': '2026-12-10T12:00:00Z',
        'seen_by': 'Dr Rao',
        'opinion': 'Echo normal',
      });
      expect(c.status, ConsultStatus.seen);
      expect(c.isOpen, isTrue);
      expect(c.awaiting, isFalse);
      expect(c.urgent, isTrue);
      expect(c.seenAt!.toUtc().hour, 12);
      expect(Consult.fromRow({'status': 'nonsense', 'requested_at': '2026-12-10T08:00:00Z'}).status,
          ConsultStatus.requested);
    });

    test('signals carry chips and the new-consult flag', () {
      final s = patientSignals(
        now: _now,
        reminders: const [],
        jobs: const [],
        notes: const [],
        consults: [_c('1', 'a', 'Neurology')],
      );
      expect(s['a']!.consults.single.label, 'Neuro');
      expect(s['a']!.newConsult, isTrue);
      expect(PatientFilter.consults.keeps(_p('a'), s['a']!), isTrue);
      expect(PatientFilter.consults.keeps(_p('b'), PatientSignals.none), isFalse);
    });
  });

  group('board', () {
    test('discharges due filter, and the new filters hide until used', () {
      final due = _p('a', planned: DateTime(2026, 12, 11));
      expect(PatientFilter.dischargeDue.keeps(due, PatientSignals.none, _now), isTrue);
      expect(PatientFilter.dischargeDue.keeps(_p('b'), PatientSignals.none, _now), isFalse);
      expect(PatientFilter.dischargeDue.onlyWhenUsed, isTrue);
      expect(PatientFilter.consults.onlyWhenUsed, isTrue);
      expect(PatientFilter.attention.onlyWhenUsed, isFalse);
    });

    test('new sorts', () {
      final list = [
        _p('a', bed: '3', consultant: 'Dr Zed', type: AdmissionType.referred, age: 8, operated: DateTime(2026, 12, 5)),
        _p('b', bed: '1', consultant: 'dr alpha', type: AdmissionType.elective, age: 3, unit: AgeUnit.months),
        _p('c', bed: '2', type: AdmissionType.emergency, age: 2, operated: DateTime(2026, 12, 10)),
        _p('d', bed: '4', consultant: 'Dr Alpha', age: 20, unit: AgeUnit.days),
      ];
      const none = <String, PatientSignals>{};
      List<String> ids(PatientSort s) => sortPatients(list, s, none, _now).map((p) => p.id).toList();
      expect(ids(PatientSort.consultant), ['b', 'd', 'a', 'c']);
      expect(ids(PatientSort.age), ['d', 'b', 'c', 'a']);
      expect(ids(PatientSort.admissionType), ['c', 'b', 'a', 'd']);
      expect(ids(PatientSort.postOp), ['c', 'a', 'b', 'd']);
      expect(sortButtonLabel(PatientSort.postOp), 'POD');
      expect(sortButtonLabel(PatientSort.consultant), 'Consultant');
    });
  });

  group('patient row mapping', () {
    test('admission type is saved by the form; dates are not', () {
      final p = Patient.fromRow({
        'id': 'p',
        'name': 'A',
        'ward_id': 'w',
        'admitted_at': '2026-12-01T08:00:00Z',
        'admission_type': 'elective',
        'operated_on': '2026-12-09',
        'expected_discharge_on': '2026-12-12',
      });
      expect(p.admissionType, AdmissionType.elective);
      expect(p.operatedOn, DateTime(2026, 12, 9));
      expect(p.expectedDischargeOn, DateTime(2026, 12, 12));
      final row = p.toRow();
      expect(row['admission_type'], 'elective');
      expect(row.containsKey('operated_on'), isFalse);
      expect(row.containsKey('expected_discharge_on'), isFalse);
      expect(AdmissionType.fromName('nonsense'), isNull);
      final copy = p.copyWith(name: 'B');
      expect(copy.operatedOn, p.operatedOn);
      expect(copy.admissionType, AdmissionType.elective);
    });
  });

  group('widgets', () {
    Future<void> pump(WidgetTester t, Widget child) =>
        t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Column(children: [child])))));

    testWidgets('row shows the hospital day, post-op day and consult chips, and reads them out', (t) async {
      final now = DateTime.now();
      final p = _p('a',
          bed: '4',
          admitted: now.subtract(const Duration(days: 2)),
          operated: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1)),
          type: AdmissionType.emergency);
      final consult = Consult(id: 'k', patientId: 'a', wardId: 'w', specialty: 'Cardiology', requestedAt: now);
      final handle = t.ensureSemantics();
      await pump(t, PatientRow(patient: p, signals: PatientSignals(consults: [ConsultChip(consult)])));
      expect(find.text('Day 3'), findsOneWidget);
      expect(find.text('POD 1'), findsOneWidget);
      expect(find.text('Cardio'), findsOneWidget);
      expect(find.text('Emergency'), findsOneWidget);
      expect(
          find.bySemanticsLabel(
              RegExp(r'Bed 4\. Pa\. Hospital day 3, post-op day 1\. Emergency admission\..*Consults: Cardiology awaited')),
          findsOneWidget);
      handle.dispose();
    });

    testWidgets('no day badge once discharged', (t) async {
      await pump(t, PatientRow(patient: _p('a', status: PatientStatus.discharged)));
      expect(find.byType(StayBadge), findsNothing);
    });

    testWidgets('bed board shows one tile per patient', (t) async {
      final now = DateTime.now();
      await pump(
          t,
          BedBoard(patients: [
            _p('a', bed: '1', admitted: now),
            _p('b', bed: '2', admitted: now),
          ], signals: const {}));
      expect(find.byType(BedTile), findsNWidgets(2));
      expect(find.text('Pa'), findsOneWidget);
      expect(find.text('Day 1'), findsNWidgets(2));
    });

    testWidgets('tour steps through to Done', (t) async {
      await t.pumpWidget(MaterialApp(home: Builder(builder: (context) {
        return Scaffold(body: Center(child: TextButton(onPressed: () => showGuidedTour(context), child: const Text('Go'))));
      })));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      expect(find.text('Your ward at a glance'), findsOneWidget);
      for (var i = 1; i < kTourSteps.length; i++) {
        await t.tap(find.text('Next'));
        await t.pumpAndSettle();
      }
      expect(find.text(kTourSteps.last.title), findsOneWidget);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.byType(GuidedTourSheet), findsNothing);
    });
  });
}
