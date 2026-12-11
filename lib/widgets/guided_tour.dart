import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_theme.dart';
import '../utils/app_typography.dart';
import '../utils/haptics.dart';
import 'app_sheet.dart';

const _seenKey = 'tour_seen_v1';

class TourStep {
  const TourStep(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

/// A few cards on how the Patients tab reads. Plain words, one idea each.
const List<TourStep> kTourSteps = [
  TourStep(Icons.people_outline, 'Your ward at a glance',
      'Patients lists everyone on the wards you’ve joined, by bed. The dot beside the bed is red for act now, amber for watch and green for settled. Open a patient to see why.'),
  TourStep(Icons.calendar_today_outlined, 'Day and post-op day',
      'Each row shows the hospital day (admission is Day 1) and, once a surgery date is set under Team, the post-op day (surgery is POD 0).'),
  TourStep(Icons.filter_list, 'Counts that filter',
      'The chips above the list count patients who need attention, are due for discharge today or have a new consult. Tap one to see only them; the sort button changes the order.'),
  TourStep(Icons.forum_outlined, 'Consults',
      'Doctors refer from the Consults section of a patient’s page. The specialty shows on the row while the review is awaited and for 48 hours after. Tap it to read the opinion.'),
  TourStep(Icons.grid_view_rounded, 'Bed view',
      'The grid button at the top shows the ward as beds instead of a list.'),
  TourStep(Icons.star_border_rounded, 'My Patients',
      'Tap the star on a patient’s page to follow them. They stay in My Patients for a week after they go home.'),
];

/// Shows the tour once per device. Does nothing in tests or if storage
/// isn't available.
Future<void> maybeShowTour(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_seenKey) ?? false) return;
    await prefs.setBool(_seenKey, true);
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  await showGuidedTour(context);
}

Future<void> showGuidedTour(BuildContext context) => showAppSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const GuidedTourSheet(),
    );

class GuidedTourSheet extends StatefulWidget {
  const GuidedTourSheet({super.key});

  @override
  State<GuidedTourSheet> createState() => _GuidedTourSheetState();
}

class _GuidedTourSheetState extends State<GuidedTourSheet> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    Haptics.selection();
    if (_page == kTourSteps.length - 1) {
      Navigator.pop(context);
      return;
    }
    _pages.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == kTourSteps.length - 1;
    final height = (MediaQuery.sizeOf(context).height * 0.5).clamp(320.0, 460.0);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('${_page + 1} of ${kTourSteps.length}',
                style: AppTypography.footnote(color: AppColors.textSecondary)),
            const Spacer(),
            if (!last)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.pop(context),
                child: const Text('Skip'),
              ),
          ]),
          SizedBox(
            height: height,
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _page = i),
              children: [for (final s in kTourSteps) _StepView(step: s)],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < kTourSteps.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _page ? AppColors.primary : AppColors.fill,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          FilledButton(onPressed: _next, child: Text(last ? 'Done' : 'Next')),
        ]),
      ),
    );
  }
}

class _StepView extends StatelessWidget {
  const _StepView({required this.step});
  final TourStep step;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(step.icon, size: 34, color: AppColors.primary),
            ),
            const SizedBox(height: 20),
            Text(step.title,
                textAlign: TextAlign.center, style: AppTypography.title2(color: AppColors.textPrimary)),
            const SizedBox(height: 10),
            Text(step.body,
                textAlign: TextAlign.center, style: AppTypography.body(color: AppColors.textSecondary)),
          ]),
        ),
      );
}
