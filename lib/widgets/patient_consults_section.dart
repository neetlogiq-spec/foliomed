import 'package:flutter/material.dart';

import '../models/consult.dart';
import '../models/patient.dart';
import '../services/consult_service.dart';
import '../utils/app_theme.dart';
import '../utils/app_typography.dart';
import '../utils/formatting.dart';
import '../utils/friendly_error.dart';
import '../utils/haptics.dart';
import 'app_alert_dialog.dart';
import 'app_sheet.dart';
import 'inset_group.dart';

/// Patient page: referrals to other specialties and what they advised.
/// Doctors (and the ward owner) refer, record opinions and close; everyone
/// in the ward reads. Every step is written on the timeline.
class PatientConsultsSection extends StatefulWidget {
  const PatientConsultsSection({super.key, required this.patient, required this.canWrite});
  final Patient patient;

  /// Doctor of the ward, or its owner (the server checks again).
  final bool canWrite;

  @override
  State<PatientConsultsSection> createState() => _PatientConsultsSectionState();
}

class _PatientConsultsSectionState extends State<PatientConsultsSection> {
  late final Stream<List<Consult>> _stream = ConsultService().watch(widget.patient.id);
  bool _showClosed = false;

  Future<void> _refer() => showAppSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ReferSheet(patient: widget.patient),
      );

  Future<void> _open(Consult c) async {
    if (!widget.canWrite || !c.isOpen || !widget.patient.isActive) {
      await showConsultDetails(context, c);
      return;
    }
    final choice = await showOptionSheet<String>(
      context,
      title: c.specialty,
      message: c.awaiting ? 'Review awaited' : 'Seen ${formatDueTime(c.seenAt!)}',
      options: {
        'opinion': c.awaiting ? 'Record Their Opinion' : 'Record a Follow-up Opinion',
        'details': 'Show Details',
        'close': c.awaiting ? 'Close Referral' : 'Signed Off',
      },
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'opinion':
        await showAppSheet(context: context, isScrollControlled: true, builder: (_) => _OpinionSheet(consult: c));
      case 'details':
        await showConsultDetails(context, c);
      case 'close':
        await _close(c);
    }
  }

  Future<void> _close(Consult c) async {
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: Text(c.awaiting ? 'Close the referral to ${c.specialty}?' : '${c.specialty} signed off?'),
        content: Text(c.awaiting
            ? 'Use this when the review is no longer needed. It is noted on the timeline.'
            : 'They won’t show on the ward list any more. You can refer again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ConsultService().close(c.id);
      Haptics.success();
    } catch (e) {
      Haptics.error();
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.danger, content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.patient;
    return StreamBuilder<List<Consult>>(
      stream: _stream,
      builder: (context, snap) {
        final all = snap.data ?? const <Consult>[];
        final open = [for (final c in all.reversed) if (c.isOpen) c];
        final closed = [for (final c in all.reversed) if (!c.isOpen) c];
        if (!p.isActive && all.isEmpty) return const SizedBox.shrink();
        return InsetGroup(
          header: 'Consults',
          footer: open.isEmpty && closed.isEmpty
              ? (widget.canWrite
                  ? 'Refer to another specialty and record what they advise. Awaited and recent reviews show on the ward list.'
                  : 'Doctors record referrals here. Awaited and recent reviews show on the ward list.')
              : null,
          dividerIndent: 16,
          children: [
            if (snap.hasError) const SettingsRow(title: "Couldn't load consults", icon: Icons.cloud_off_outlined),
            for (final c in open) _row(c),
            if (closed.isNotEmpty)
              SettingsRow(
                title: _showClosed ? 'Hide Closed' : 'Closed (${closed.length})',
                showChevron: false,
                trailing: Icon(_showClosed ? Icons.expand_less : Icons.expand_more, color: AppColors.textSecondary),
                onTap: () => setState(() => _showClosed = !_showClosed),
              ),
            if (_showClosed) for (final c in closed) _row(c),
            if (p.isActive && widget.canWrite)
              SettingsRow(icon: Icons.add, title: 'Refer to a Specialty', showChevron: true, onTap: _refer),
          ],
        );
      },
    );
  }

  Widget _row(Consult c) {
    final (status, color) = switch (c.status) {
      ConsultStatus.requested => (c.urgent ? 'Urgent · awaited' : 'Awaited', c.urgent ? AppColors.danger : AppColors.warning),
      ConsultStatus.seen => ('Seen ${formatDueTime(c.seenAt!)}', AppColors.stable),
      ConsultStatus.closed => ('Closed ${c.closedAt == null ? '' : formatDueTime(c.closedAt!)}', AppColors.textSecondary),
    };
    return SettingsRow(
      key: ValueKey(c.id),
      icon: c.awaiting ? Icons.schedule : (c.isOpen ? Icons.check_circle_outline : Icons.done_all),
      iconColor: color,
      title: c.specialty,
      subtitle: [status, if (c.opinion != null) c.opinion!.split('\n').first else if (c.reason != null) c.reason!]
          .join(' · '),
      showChevron: true,
      onTap: () => _open(c),
    );
  }
}

/// The full referral and latest opinion (from the board's chips too).
Future<void> showConsultDetails(BuildContext context, Consult c) => showAppSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(c.specialty, style: AppTypography.title3(color: AppColors.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  switch (c.status) {
                    ConsultStatus.requested => c.urgent ? 'Urgent review awaited' : 'Review awaited',
                    ConsultStatus.seen => 'Seen',
                    ConsultStatus.closed => 'Closed',
                  },
                  style: AppTypography.footnote(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                InsetGroup(
                  header: 'Referral',
                  dividerIndent: 16,
                  children: [
                    SettingsRow(
                      title: 'Referred',
                      value: '${formatDueTime(c.requestedAt)}${c.requestedByName == null ? '' : ' · ${c.requestedByName}'}',
                    ),
                    if (c.reason != null) _TextBlock(c.reason!),
                  ],
                ),
                if (c.opinion != null) ...[
                  const SizedBox(height: 20),
                  InsetGroup(
                    header: 'Latest opinion',
                    footer: 'Earlier opinions are on the timeline.',
                    dividerIndent: 16,
                    children: [
                      SettingsRow(
                        title: c.seenBy ?? 'Seen',
                        value: c.seenAt == null ? null : formatDueTime(c.seenAt!),
                      ),
                      _TextBlock(c.opinion!),
                      if (c.recordedByName != null)
                        SettingsRow(title: 'Written by', value: c.recordedByName),
                    ],
                  ),
                ],
                if (c.closedAt != null) ...[
                  const SizedBox(height: 20),
                  InsetGroup(children: [
                    SettingsRow(
                      title: 'Closed',
                      value: '${formatDueTime(c.closedAt!)}${c.closedByName == null ? '' : ' · ${c.closedByName}'}',
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );

class _TextBlock extends StatelessWidget {
  const _TextBlock(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: SelectableText(text, style: AppTypography.body(color: AppColors.textPrimary)),
      );
}

class _ReferSheet extends StatefulWidget {
  const _ReferSheet({required this.patient});
  final Patient patient;

  @override
  State<_ReferSheet> createState() => _ReferSheetState();
}

class _ReferSheetState extends State<_ReferSheet> {
  final _specialty = TextEditingController();
  final _reason = TextEditingController();
  bool _urgent = false;
  bool _saving = false;

  @override
  void dispose() {
    _specialty.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    const other = '__other__';
    final pick = await showOptionSheet<String>(
      context,
      title: 'Specialty',
      options: {for (final (name, _) in kSpecialties) name: name, other: 'Type another…'},
      selected: _specialty.text,
    );
    if (pick == null || !mounted) return;
    setState(() => _specialty.text = pick == other ? '' : pick);
  }

  Future<void> _save() async {
    final specialty = _specialty.text.trim();
    if (specialty.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await ConsultService().request(widget.patient.id,
          specialty: specialty, reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(), urgent: _urgent);
      Haptics.success();
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text('Referred to $specialty')));
    } catch (e) {
      Haptics.error();
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.danger, content: Text("Couldn't refer: ${friendlyError(e)}")));
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Refer to a Specialty', style: AppTypography.title3(color: AppColors.textPrimary)),
                const SizedBox(height: 16),
                InsetGroup(
                  dividerIndent: 16,
                  footer: 'The specialty shows on the ward list until they’ve seen the patient, then for 48 hours.',
                  children: [
                    SettingsRow(title: 'Choose from list', showChevron: true, onTap: _pick),
                    InsetTextRow(
                      label: 'Specialty',
                      controller: _specialty,
                      placeholder: 'e.g. Cardiology',
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                    ),
                    InsetTextRow(
                      label: 'Question',
                      controller: _reason,
                      placeholder: 'What you’d like them to see (optional)',
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    SettingsRow(
                      title: 'Urgent',
                      showChevron: false,
                      trailing: Switch.adaptive(value: _urgent, onChanged: (v) => setState(() => _urgent = v)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving || _specialty.text.trim().isEmpty ? null : _save,
                  child: const Text('Refer'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _OpinionSheet extends StatefulWidget {
  const _OpinionSheet({required this.consult});
  final Consult consult;

  @override
  State<_OpinionSheet> createState() => _OpinionSheetState();
}

class _OpinionSheetState extends State<_OpinionSheet> {
  late final _seenBy = TextEditingController(text: widget.consult.seenBy ?? '');
  final _opinion = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _seenBy.dispose();
    _opinion.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final opinion = _opinion.text.trim();
    if (opinion.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await ConsultService().recordOpinion(widget.consult.id, seenBy: _seenBy.text.trim(), opinion: opinion);
      Haptics.success();
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text('${widget.consult.specialty} opinion saved')));
    } catch (e) {
      Haptics.error();
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.danger, content: Text("Couldn't save: ${friendlyError(e)}")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.consult;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${c.specialty} Opinion', style: AppTypography.title3(color: AppColors.textPrimary)),
              if (c.reason != null) ...[
                const SizedBox(height: 4),
                Text('Asked: ${c.reason}', style: AppTypography.footnote(color: AppColors.textSecondary)),
              ],
              const SizedBox(height: 16),
              InsetGroup(
                dividerIndent: 16,
                footer: c.opinion == null ? null : 'This replaces the latest opinion; the earlier one stays on the timeline.',
                children: [
                  InsetTextRow(
                    label: 'Seen by',
                    controller: _seenBy,
                    placeholder: 'Their name (optional)',
                    textCapitalization: TextCapitalization.words,
                  ),
                  InsetTextRow(
                    label: 'Advice',
                    controller: _opinion,
                    placeholder: 'What they found and advised',
                    maxLines: 6,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || _opinion.text.trim().isEmpty ? null : _save,
                child: const Text('Save Opinion'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
