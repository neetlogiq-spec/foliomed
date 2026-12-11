import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../clinical/stay.dart';
import '../../models/consult.dart';
import '../../models/patient.dart';
import '../../models/ward.dart';
import '../../providers/account_provider.dart';
import '../../providers/appearance_provider.dart';
import '../../providers/follows.dart';
import '../../providers/job_board.dart';
import '../../providers/patient_roster.dart';
import '../../providers/reminder_provider.dart';
import '../../providers/unit_provider.dart';
import '../../providers/ward_feed.dart';
import '../../services/consult_service.dart';
import '../../services/patient_service.dart';
import '../../services/tracking_service.dart';
import '../../services/ward_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/app_typography.dart';
import '../../utils/haptics.dart';
import '../../utils/layout.dart';
import '../../utils/stream_cache.dart';
import '../../widgets/bed_board.dart';
import '../../widgets/empty_placeholder.dart';
import '../../widgets/inset_group.dart';
import '../../widgets/large_title_app_bar.dart';
import '../../widgets/patient_row.dart';
import '../../widgets/status_dot.dart';
import '../../widgets/scope_button.dart';
import '../shared/census_screen.dart';
import 'patient_board.dart';
import 'patient_form_screen.dart';

/// Every patient on your wards as a ward board: bed, who, what's wrong and
/// what needs doing. Filter chips narrow it (needs attention, discharges
/// due, new consults, newborns, phototherapy, discharged); a menu changes the
/// order; a button switches between the list and a grid of beds.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  final _wardStreams = StreamCache<List<Ward>>();
  final _dischargedStreams = StreamCache<List<Patient>>();
  String _query = '';
  PatientFilter _filter = PatientFilter.admitted;
  PatientSort _sort = PatientSort.bed;
  String? _consultant;
  String? _tag;

  /// Grid of beds instead of the list (this visit only).
  bool _bedBoard = false;

  /// Phototherapy, weights and recent consults, fetched once per set of
  /// admitted patients. Each half fails on its own.
  String _trackingKey = '';
  Future<_BoardData>? _tracking;

  Future<_BoardData> _trackingFor(List<Patient> patients) {
    final ids = [for (final p in patients) p.id]..sort();
    final key = ids.join(',');
    if (key != _trackingKey || _tracking == null) {
      _trackingKey = key;
      final tracking = TrackingService().snapshot(ids).catchError((Object _) => TrackingSnapshot.empty());
      final consults = ConsultService().forBoard(ids).catchError((Object _) => const <Consult>[]);
      _tracking = Future(() async => _BoardData(await tracking, await consults));
    }
    return _tracking!;
  }

  void _admit(List<Ward> wards) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PatientFormScreen(
          initialWardId: context.read<UnitProvider>().scope.wardId ?? (wards.isEmpty ? null : wards.first.id),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    context.watch<AppearanceProvider>();
    final ids = context.watch<AccountProvider>().currentUser?.wards ?? const <String>[];
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: StreamBuilder<List<Ward>>(
        stream: ids.isEmpty
            ? Stream.value(const <Ward>[])
            : _wardStreams.get(ids.join(','), () => WardService().wardsForUser(ids)),
        builder: (context, wardSnap) {
          final wards = wardSnap.data ?? const <Ward>[];
          final admitted = context.watch<PatientRoster>().patients;
          return FutureBuilder<_BoardData>(
            future: _trackingFor(admitted),
            builder: (context, trackSnap) {
              final t = trackSnap.data?.tracking ?? TrackingSnapshot.empty();
              final now = DateTime.now();
              final signals = withStatuses(
                now: now,
                admitted: admitted,
                signals: patientSignals(
                  now: now,
                  reminders: context.watch<ReminderProvider>().open,
                  jobs: context.watch<JobBoard>().open(),
                  notes: context.watch<WardFeed>().feed,
                  phototherapy: t.runningPhototherapy.keys.toSet(),
                  latestWeightG: {for (final e in t.latestWeight.entries) e.key: e.value.grams},
                  consults: trackSnap.data?.consults ?? const [],
                ),
                wardKinds: {for (final w in wards) w.id: w.kind},
                latestBilirubin: t.latestBilirubin,
                latestObservation: t.latestObservation,
                followed: context.watch<Follows>().ids,
                involved: involvedPatients(
                  uid: context.read<AccountProvider>().currentUser?.uid ?? '',
                  now: now,
                  notes: context.read<WardFeed>().feed,
                  jobs: context.read<JobBoard>().open(),
                ),
              );
              return RefreshIndicator.adaptive(
                edgeOffset: MediaQuery.paddingOf(context).top + 52,
                onRefresh: () async {
                  setState(() => _tracking = null);
                  await _trackingFor(admitted);
                },
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    LargeTitleAppBar(
                      title: 'Patients',
                      eyebrow: _eyebrow(admitted, signals),
                      actions: [
                        if (wards.isNotEmpty)
                          ChromeIconButton(
                            icon: _bedBoard ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
                            tooltip: _bedBoard ? 'Show as list' : 'Show as beds',
                            onPressed: () {
                              Haptics.selection();
                              setState(() => _bedBoard = !_bedBoard);
                            },
                          ),
                        if (wards.isNotEmpty)
                          ChromeIconButton(
                            icon: Icons.assignment_outlined,
                            tooltip: 'Census & handover',
                            onPressed: () => Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => const CensusScreen())),
                          ),
                        if (wards.isNotEmpty)
                          ChromeIconButton(icon: Icons.person_add_alt, tooltip: 'Admit patient', onPressed: () => _admit(wards)),
                      ],
                    ),
                    ..._body(ids, wardSnap, wards, admitted, signals),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  String? _eyebrow(List<Patient> admitted, Map<String, PatientSignals> signals) {
    if (admitted.isEmpty) return null;
    final attention = admitted.where((p) => signals[p.id]?.needsAttention ?? false).length;
    final now = DateTime.now();
    final due = admitted.where((p) => isDischargeDue(p, now)).length;
    return [
      '${admitted.length} admitted',
      if (attention > 0) '$attention need${attention == 1 ? 's' : ''} attention',
      if (due > 0) '$due discharge${due == 1 ? '' : 's'} due',
    ].join(' · ');
  }

  List<Widget> _body(List<String> ids, AsyncSnapshot<List<Ward>> wardSnap, List<Ward> wards, List<Patient> admitted,
      Map<String, PatientSignals> signals) {
    if (wardSnap.hasError) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyPlaceholder(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your wards",
            subtitle: 'Check your connection and pull to try again.',
          ),
        ),
      ];
    }
    if (ids.isEmpty || (wardSnap.hasData && wards.isEmpty)) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyPlaceholder(
            icon: Icons.corporate_fare_outlined,
            title: 'No wards yet',
            subtitle: 'Set up or join a ward in the Wards tab to see patients.',
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(child: _controls(admitted, signals)),
      if (_filter == PatientFilter.discharged)
        StreamBuilder<List<Patient>>(
          stream: _dischargedStreams.get(
              wards.map((w) => w.id).join(','),
              () => PatientService().getDischargedPatientsForWards([for (final w in wards) w.id])),
          builder: (context, snap) {
            if (snap.hasError) return _message("Couldn't load discharged patients", Icons.cloud_off_outlined);
            if (!snap.hasData) {
              return const SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.all(32), child: Center(child: CupertinoActivityIndicator())));
            }
            return _groups(wards, snap.data!, signals, newestFirst: true);
          },
        )
      else ...[
        _groups(wards, admitted, signals),
        if (_filter == PatientFilter.mine) _watchlist(wards),
      ],
    ];
  }

  /// My Patients: people I followed who went home this week. They drop off
  /// seven days after discharge.
  Widget _watchlist(List<Ward> wards) {
    final until = context.watch<Follows>().watchlist;
    if (until.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return StreamBuilder<List<Patient>>(
      stream: _dischargedStreams.get(
          wards.map((w) => w.id).join(','),
          () => PatientService().getDischargedPatientsForWards([for (final w in wards) w.id])),
      builder: (context, snap) {
        final shown = [
          for (final p in snap.data ?? const <Patient>[])
            if (until.containsKey(p.id) && _matches(p)) p
        ]..sort((a, b) => (b.dischargedAt ?? b.admittedAt).compareTo(a.dischargedAt ?? a.admittedAt));
        if (shown.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        return SliverPadding(
          padding: withBottomBarInset(context, const EdgeInsets.fromLTRB(16, 0, 16, 24)),
          sliver: SliverToBoxAdapter(
            child: InsetGroup(
              header: 'Discharged This Week · ${shown.length}',
              footer: 'Patients you follow stay here for 7 days after they go home. Tap the star on their page to stop.',
              dividerIndent: 58,
              children: [for (final p in shown) PatientRow(key: ValueKey('watch-${p.id}'), patient: p)],
            ),
          ),
        );
      },
    );
  }

  Widget _controls(List<Patient> admitted, Map<String, PatientSignals> signals) {
    final now = DateTime.now();
    int count(PatientFilter f) => switch (f) {
          PatientFilter.admitted => admitted.length,
          PatientFilter.discharged => -1,
          _ => admitted.where((p) => f.keeps(p, signals[p.id] ?? PatientSignals.none, now)).length,
        };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupertinoSearchTextField(
            placeholder: 'Name, mother, bed, diagnosis or ID',
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final f in PatientFilter.values)
                if (!f.onlyWhenUsed || _filter == f || count(f) > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(count(f) < 0 ? f.label : '${f.label}  ${count(f)}'),
                    selected: _filter == f,
                    onSelected: (_) {
                      Haptics.selection();
                      setState(() => _filter = f);
                    },
                  ),
                ),
            ]),
          ),
          if (_filter != PatientFilter.discharged) ...[
            const SizedBox(height: 8),
            const StatusLegend(),
          ],
          const SizedBox(height: 6),
          Row(children: [
            const ScopeButton(),
            const Spacer(),
            _teamFilterMenu(admitted),
            MenuAnchor(
              menuChildren: [
                for (final s in PatientSort.values)
                  MenuItemButton(
                    leadingIcon: Icon(s == _sort ? Icons.check : null),
                    onPressed: () => setState(() => _sort = s),
                    child: Text(s.label),
                  ),
              ],
              builder: (context, controller, _) => TextButton.icon(
                onPressed: () => controller.isOpen ? controller.close() : controller.open(),
                icon: const Icon(Icons.swap_vert, size: 18),
                label: Text(sortButtonLabel(_sort)),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  /// Consultant / tag filter (only shown once the ward uses them).
  Widget _teamFilterMenu(List<Patient> admitted) {
    final consultants = consultantsOf(admitted);
    final tags = {for (final p in admitted) ...p.tags}.toList()..sort();
    if (consultants.isEmpty && tags.isEmpty && _consultant == null && _tag == null) return const SizedBox.shrink();
    final active = _consultant != null || _tag != null;
    return MenuAnchor(
      menuChildren: [
        if (active)
          MenuItemButton(
            leadingIcon: const Icon(Icons.clear),
            onPressed: () => setState(() => _consultant = _tag = null),
            child: const Text('Clear filter'),
          ),
        if (consultants.isNotEmpty)
          SubmenuButton(
            menuChildren: [
              for (final c in consultants)
                MenuItemButton(
                  leadingIcon: Icon(c == _consultant ? Icons.check : null),
                  onPressed: () => setState(() => _consultant = c == _consultant ? null : c),
                  child: Text(c),
                ),
            ],
            child: const Text('Consultant'),
          ),
        if (tags.isNotEmpty)
          SubmenuButton(
            menuChildren: [
              for (final t in tags)
                MenuItemButton(
                  leadingIcon: Icon(t == _tag ? Icons.check : null),
                  onPressed: () => setState(() => _tag = t == _tag ? null : t),
                  child: Text(t),
                ),
            ],
            child: const Text('Tag'),
          ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        icon: Icon(active ? Icons.filter_alt : Icons.filter_alt_outlined, size: 18),
        label: Text(active ? [_consultant, _tag].whereType<String>().join(' · ') : 'Filter',
            overflow: TextOverflow.ellipsis),
      ),
    );
  }

  bool _matches(Patient p) {
    final q = _query;
    if (q.isEmpty) return true;
    return p.name.toLowerCase().contains(q) ||
        p.bedNumber.toLowerCase().contains(q) ||
        p.diagnosis.toLowerCase().contains(q) ||
        p.patientCode.toLowerCase().contains(q) ||
        (p.hospitalId?.toLowerCase().contains(q) ?? false) ||
        (p.motherName?.toLowerCase().contains(q) ?? false) ||
        (p.consultant?.toLowerCase().contains(q) ?? false) ||
        p.tags.any((t) => t.toLowerCase().contains(q));
  }

  /// Ward → unit → unassigned groups, each sorted.
  Widget _groups(List<Ward> wards, List<Patient> source, Map<String, PatientSignals> signals,
      {bool newestFirst = false}) {
    final units = context.watch<UnitProvider>();
    final scope = units.scope;
    final now = DateTime.now();
    final shown = source
        .where((p) => scope.includes(wardId: p.wardId, unitId: p.unitId))
        .where((p) => _filter.keeps(p, signals[p.id] ?? PatientSignals.none, now))
        .where((p) => matchesTeamFilter(p, consultant: _consultant, tag: _tag))
        .where(_matches)
        .toList();
    if (shown.isEmpty) {
      return _query.isNotEmpty
          ? _message('Nothing matches “$_query”', Icons.person_search_outlined)
          : switch (_filter) {
              PatientFilter.attention => _message('Nothing needs attention', Icons.task_alt),
              PatientFilter.mine => context.read<Follows>().watchlist.isNotEmpty
                  ? const SliverToBoxAdapter(child: SizedBox(height: 8))
                  : _message(
                      'Star a patient (on their page) to follow them. Patients you’ve written about in the last '
                      '48 hours, or have a job for, appear here too.',
                      Icons.star_border),
              PatientFilter.dischargeDue => _message(
                  'No discharges planned for today. Set a planned discharge in the Team section of a patient’s page.',
                  Icons.event_available_outlined),
              PatientFilter.consults => _message(
                  'No referrals or opinions in the last 48 hours. Doctors refer from the Consults section of a '
                  'patient’s page.',
                  Icons.forum_outlined),
              PatientFilter.newborns => _message('No newborns admitted', Icons.child_care),
              PatientFilter.phototherapy => _message('Nobody is under phototherapy', Icons.light_mode_outlined),
              PatientFilter.discharged => _message('No one discharged yet', Icons.home_outlined),
              PatientFilter.admitted => _message('No patients admitted — tap the person button to admit one',
                  Icons.bed_outlined),
            };
    }
    final sort = newestFirst ? PatientSort.newest : _sort;
    final groups = <(String, List<Patient>)>[];
    for (final w in wards) {
      final inWard = shown.where((p) => p.wardId == w.id).toList();
      if (inWard.isEmpty) continue;
      final wardUnits = units.unitsOf(w.id);
      if (wardUnits.isEmpty) {
        groups.add((w.name, sortPatients(inWard, sort, signals, now)));
        continue;
      }
      for (final u in wardUnits) {
        final inUnit = inWard.where((p) => p.unitId == u.id).toList();
        if (inUnit.isNotEmpty) groups.add(('${w.name} · ${u.name}', sortPatients(inUnit, sort, signals, now)));
      }
      final none = inWard.where((p) => units.unitById(p.unitId) == null).toList();
      if (none.isNotEmpty) groups.add(('${w.name} · No unit', sortPatients(none, sort, signals, now)));
    }
    return SliverPadding(
      padding: withBottomBarInset(context, const EdgeInsets.fromLTRB(16, 0, 16, 24)),
      sliver: SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (_, i) {
          final (title, patients) = groups[i];
          if (_bedBoard && !newestFirst) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text('$title · ${patients.length}'.toUpperCase(),
                      style: AppTypography.footnote(color: AppColors.textSecondary).copyWith(letterSpacing: 0.4)),
                ),
                BedBoard(
                  patients: patients,
                  signals: signals,
                  onReturn: () {
                    if (mounted) setState(() => _tracking = null);
                  },
                ),
              ]),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: InsetGroup(
              header: '$title · ${patients.length}',
              dividerIndent: 58,
              children: [
                for (final p in patients)
                  PatientRow(
                    key: ValueKey(p.id),
                    patient: p,
                    signals: signals[p.id] ?? PatientSignals.none,
                    onReturn: () {
                      if (mounted) setState(() => _tracking = null);
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _message(String text, IconData icon) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
          child: Column(children: [
            Icon(icon, size: 34, color: AppColors.tertiaryLabel),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: AppTypography.subheadline(color: AppColors.textSecondary)),
          ]),
        ),
      );
}

/// What the board fetches besides the live roster.
class _BoardData {
  const _BoardData(this.tracking, this.consults);
  final TrackingSnapshot tracking;
  final List<Consult> consults;
}
