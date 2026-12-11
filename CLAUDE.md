# FolioMed — Project Context for Claude

## What is FolioMed
A real-time clinical notes app for hospital ward teams. Flutter app on a
Supabase backend. Targets Android (Play Store), iOS (App Store via
Codemagic or `tools/release_ios.sh`) and Web — see `docs/RELEASING.md`. **Free for everyone** — no paid tier.

**Developer:** Kashyap Anand (kashyap2k007@gmail.com)
**Landing page:** https://www.foliomed.app
**Web app:** https://www.foliomed.app/app/
**Status page:** https://www.foliomed.app/status/
**Support link:** https://www.foliomed.app/support
**GitHub:** https://github.com/neetlogiq-spec/foliomed (legacy Next.js app on branch `archive/nextjs-app`)
**Supabase project:** https://zfnucugpbpyrymyyrary.supabase.co
**Bundle ID (Android + iOS):** com.foliomed.app

---

## Tech Stack
- **Flutter** (Dart) — Android, iOS, Web
- **Supabase Auth** — Google (Supabase-hosted OAuth + `com.foliomed.app://login-callback` deep link) and Apple (iOS, nonce flow) only; no passwords. Admin role is granted only via `set_user_role` (or SQL); new users pick doctor/nurse once (`confirm_my_role`).
- **Supabase Postgres** — data, row-level security, triggers, RPCs
- **Supabase Realtime** — live lists (`.stream()`) + in-app note alerts (`LiveNoteAlerts`)
- **GitHub Pages** — landing + status + Flutter web app (see `.github/workflows/deploy.yml`)
- **Provider** — state management
- **Codemagic** — iOS → TestFlight on `ios-v*` tags (`codemagic.yaml`)
- **GitHub Actions** — Flutter + database tests on every push; publishes the site from `main`

## Configuration
Build-time values come from `--dart-define-from-file=env.json` (gitignored;
template in `env.example.json`), read in `lib/config/supabase_config.dart`.
Without `SUPABASE_ANON_KEY` the app shows a "missing configuration" screen.

```bash
flutter run --dart-define-from-file=env.json
```

The landing/status pages read public counters with the anon key set in
`landing/supabase-public.js`.

---

## Database (supabase/migrations/)
Firestore → Postgres mapping: `users`→`profiles`, `wards`, `patients`,
`notes`, `notes/*/comments`→`note_comments`, `monitor_vitals` (+`_history`),
`metrics`, `recent_activity`. Columns are snake_case; models map them in
`fromRow` / `toRow`.

- Profiles are created by the `handle_new_user` trigger from sign-up metadata (`name`, `role`, `ward_id`).
- Ward codes are random 5-digit strings (PK collision → retry in `WardService.createWard`).
- Join / leave go through `join_ward()` / `leave_ward()` RPCs (keep `profiles.ward_ids` and `wards.member_ids` in sync).
- Deleting a ward / patient / note cascades in Postgres; a trigger strips deleted ward codes from profiles.
- `delete_my_account()` deletes the auth user and cascades everything they own.
- `dashboard_counts()` is admin-only; `public_activity()` exposes type + time only (summaries can contain patient names).
- RLS: ward members only for patients / notes / comments; profiles are readable by yourself, wardmates and admins. Through the API you can change only your own name, photo and specialty (`guard_profile_self_edit`); membership changes only via `join_ward` / `leave_ward`, and sign-up metadata never grants a ward (migration `20261211000000_access_hardening`).
- Notes and replies: author (and patient name, confirmer) are stamped by the database; only the author edits a note's text; a note or reply is deleted by its author, the ward owner or an admin; replies can't be edited. When a ward's creator deletes their account, ownership passes to another member (doctors first). `recent_activity` is admin-only and never carries patient names.
- `join_ward()` refuses after 10 wrong codes in 15 minutes (`ward_join_attempts`, no client access); a new ward's creator can always join it. Push and reminder notifications are `PRIVATE` on Android, so a locked phone hides patient names and note text.

- Patients: `patient_code` (FM000123) is assigned by the database, system-wide unique and immutable; `hospital_id` is optional free text; `age` + `age_unit` (days/months/years).
- Lifecycle goes through RPCs only: `discharge_patient`, `readmit_patient`, `transfer_patient` (caller must be in both wards; notes and replies move with the patient). Each writes a timeline note (category Discharge / Admission / Transfer). `status` drives `is_active` via trigger.

- Newborns: `patients.born_at` (date + time of birth) overrides `age` for display (hours in week one).
- `patient_reminders`: ward-shared due-at reminders (RLS = ward members; `ward_id` must match the patient's). `done_by`/`done_by_name`/`created_by` are stamped by triggers; snooze = `snoozed_until`. They move with the patient on transfer.
- Alerts: **server push** (migration `20261020030000`, setup in `docs/PUSH_SETUP.md`) — notes trigger and `enqueue_due_reminders()` (pg_cron) fill `push_outbox`; Edge Function `supabase/functions/push-dispatch` sends via FCM to ward members' `push_tokens`. App: `PushRegistration` (Firebase options from env.json `FIREBASE_*`, no google-services file). Until `push_enabled()` is true, `ReminderNotifications` schedules **local** reminder alarms instead (never both). The in-app "has this been done?" prompt comes from `ReminderProvider.onDue`.

- Newborn investigations (`newborn_screens`, migration `20261020000000`): planned at 48/72 h of life with an 8/12 h heads-up. RPC-only writes: `plan_newborn_screen`, `mark_newborn_screen_sent`, `remind_newborn_results`, `save_newborn_results` (each also writes reminders with `kind` newborn_prep/send/results and a timeline note, category Investigation). Results are JSON owned by `NewbornResults` (`lib/models/newborn_screen.dart`). UI: `NewbornFlow`, `NewbornSection`, `NewbornResultsScreen`.
- Birth details (migration `20261020010000`): birth weight, AGA/SGA/LGA (manual — no growth-chart data built in), delivery mode + indication, APGAR 1/5, resuscitation, mother's blood group. `birthSummaryLine()` (`lib/clinical/birth_summary.dart`) composes "TERM/MALE/AGA/LSCS (CPD) on 19/10/2026 at 10:19pm with birth weight of 3.1kgs"; maturity is derived from gestation (WHO bands). It fills the diagnosis when that is blank or was the previous composed line.
- Units (teams) inside a ward (migration `20261020020000`): `ward_units` (owner writes, members read), `patients.unit_id` (trigger keeps it in the patient's ward; transfer clears it), `move_patient_unit` RPC logs "Moved from Unit A to Unit B". App: `UnitProvider` (units + shared `PatientScope` filter + per-device "My unit"), `ScopeButton` / `UnitCountsLine` (`lib/widgets/scope_button.dart`), `ScopeFilter` maps notes/reminders to units via their patient.
- Bilirubin decision support: `lib/clinical/bilirubin.dart` — NICE CG98 Table 1 (≥38 wk, linear interpolation, flat from 96 h) + preterm graphs (22–37 wk) and AAP 2022 (≥35 wk; hourly tables in `assets/clinical/aap2022_bilirubin.json`, completed-hour lookup, plateau after the table, "at or above", escalation = exchange − 2 mg/dL; needs `patients.neuro_risk_factors` — null = not assessed → AAP refuses). The AAP dataset is `verified: false` until checked against the supplemental tables (`docs/AAP_DATA_VERIFICATION.md`); flip it only after that check. `test/guideline_reference_test.dart` pins every NICE table cell and 120 AAP anchor values — update it together with any data change. `lib/clinical/bilirubin_assess.dart`: guideline chosen by gestation — NICE below 35 weeks, AAP 2022 from 35, no fallback (`guidelineForGestation`, `assessReading`/`assessForPatient`) — and chart lines (`linesForPatient`). NICE below 38 weeks uses the preterm graph lines (40→weeks×10−100 phototherapy, 80→weeks×10 exchange, linear to 72 h then flat, 22 weeks up — the formulas in NICE's "Treatment threshold graphs" spreadsheet); `NiceCg98.pretermVerified = false` until checked against the NICE graphs. Neurotoxicity risk factors are picked in `showRiskFactorsSheet` (`lib/widgets/risk_factors_sheet.dart`) from the Bilirubin section and from the results screen (saved with the results). Rate of rise from the last two serum readings (AAP rapid rise ≥0.3/≥0.2 mg/dL/h). Never present as diagnosis; UI always shows the disclaimer.

- Newborn tracking (migration `20261021000000`): `bilirubin_readings` (results add one per screen), `phototherapy_sessions` (one running per baby; start/stop on timeline), `weights`, mother name/age/G-P. UI: `NewbornTrackingSection`, `BilirubinChart` (CustomPainter vs NICE lines), `CensusScreen` (census + shareable handover; logic in `lib/clinical/handover.dart`). Lab-report OCR → results fields: `lib/clinical/lab_report_parser.dart`.

- Ward jobs (migration `20261023000000`): `ward_jobs` (patient required; optional `due_by`, `assigned_to`; creator/assignee/completer names stamped by trigger `stamp_ward_job`; assignee must be a ward member; jobs follow the patient's ward via a `patients` trigger, dropping non-member assignees). Assigning someone else queues a push with `push_outbox.only_user` (push-dispatch honours it). App: `WardJob`, `JobService`, `JobBoard` (live, done-since-midnight), `JobRow`, `JobsScreen` (Mine/Ward/Done), `showAddJob`, `PatientJobsSection`, Today Up Next. `ScopeFilter.job` hides jobs of patients no longer admitted. Notification taps open the patient (`PushRegistration.onOpenPatient`).

- Discharge checklist (migration `20261024000000`): `discharge_checks` stores only staff-ticked items (key per `kManualDischargeItems`; who/when stamped; untick = delete). Worked-out lines (investigations, TSH, blood group, OAE, bilirubin ≤24 h vs guideline, phototherapy, weight ≤24 h) come from `dischargeChecklist()` in `lib/clinical/discharge_checklist.dart` (pure, tested). `DischargeCheckService.watch(patient)` combines the live sources. UI: `DischargeReadinessRow` on newborn pages → `DischargeChecklistScreen`; discharging a newborn lists open items first (Review / Discharge Anyway).

- Patient status dots (migration `20261026000000`): `wards.kind` (pnc/nicu/picu/paeds/adult/other → `WardKind`, chosen when the ward is set up (`WardActions.create`, pre-selected by `WardKind.guessFrom(name)`), owner changes it on the ward page via `WardService.setKind`; `Ward.toRow` never writes it), `patients.acuity` (stable/watch/sick, null = not set) + `acuity_reason`, `support_tags` (PICU; `SupportTag`); who/when stamped by trigger `stamp_patient_status` (ordinary patient edits keep the stamp). Writes go through `set_patient_status` RPC (same status again = review; null clears), which logs a timeline note (category Status). Logic: `patientStatus()` in `lib/clinical/patient_status.dart` (pure, tested) — the most serious of hand-set status, ward tasks (urgent unconfirmed notes, overdue reminders, urgent/overdue jobs → red) and ward-type rules (PNC/NICU and Other under 28 days: bilirubin vs `assessForPatient` with readings ≤72 h, phototherapy, weight loss 7/10%, missing GA/risk factors, NICU birth weight not regained by day 14; PICU: ventilated/inotropes while Stable → amber). Staff-led wards (PICU/paeds/adult) show grey with no status; a hand-set status older than 12 h (PICU) / 24 h is drawn faded (`needsReview`). Board: `withStatuses()` in `patient_board.dart` (drives Needs Attention filter/sort/count), `StatusDot` / `StatusLegend` (`lib/widgets/status_dot.dart`), `PatientRow`; patient page: `PatientStatusCard`. Observations (migration `20261027000000`): `observations` table (ward-scoped like weights, recorder stamped, follows the patient on transfer; all vitals optional + PEWS parts 0–3). `lib/clinical/early_warning.dart` (pure, tested in `test/early_warning_test.dart`): NEWS2 (RCP 2017) from 16 years, Brighton PEWS (staff score each part from the chart; no built-in normal ranges) from 28 days, none for newborns; `kEarlyWarningVerified = false` until sign-off (`docs/EARLY_WARNING_VERIFICATION.md`). On paeds/adult/Other wards the latest set (≤12 h) colours the dot: NEWS2 ≥5 / PEWS ≥4 or any 3 red, single NEWS2 3 / PEWS 3 amber; incomplete sets only raise it. App: `Observation`, `ObservationService`, `ObservationsSection` + `ObservationSheet` (`lib/widgets/observations_section.dart`); the board gets latest observations from `TrackingService.snapshot`.

- Shift handover, I-PASS (migration `20261028000000`): `patients.handover_summary` (who/when stamped by trigger; `PatientService.setHandoverSummary`), `patient_contingencies` (If/Then, ward-scoped, stamped, follow transfer), `handovers` + `handover_entries` (client read-only; `start_handover(ward, unit)` captures admitted patients in bed order, `receive_handover_entry(entry, question)`, `unreceive_handover_entry`, `finish_handover` — unreceived = missed, finished = locked). Logic: `HandoverItem` / `handoverText` / `compareHandover(sickestFirst:)` in `lib/clinical/handover.dart` (I = status dot, P = summary or diagnosis, A = reminders + jobs, S = If/Then). App: `HandoverService`, `HandoverExtras` + `handoverItems()` (`lib/screens/shared/handover_data.dart`), `HandoverCard`, Census ▸ Handover (Start, in progress, recent), `HandoverSessionScreen` (live; Received / Question / Undo / Finish), `HandoverBanner` on Today for others' open handovers (≤12 h), `PatientHandoverSection` on the patient page.

- My patients (migration `20261029000000`): `patient_follows` (private per user; trigger `patients_prune_follows` ends follows on discharge and for non-members on transfer), `patients.consultant` (free text, in `toRow` and the form; `PatientService.setConsultant`), `patients.tags` (`setTags`, never in `toRow`), `wards.tag_options` (owner; starter list `kDefaultTagOptions`; `WardService.setTagOptions`). App: `Follows` provider (watched from `HomeShell`), `PatientFilter.mine` = followed or `involvedPatients()` (my notes ≤48 h, my open jobs), `matchesTeamFilter` / `consultantsOf` + Filter menu on Patients, `TagChip` + star on `PatientRow`, `FollowButton` + `PatientTeamSection` on the patient page, tag list editor on the ward page.

- Clinical photos (migration `20261030000000`): private bucket `clinical-photos` (JPEG only, 3 MB cap), path `<patient_id>/<photo_id>.jpg` + `_t.jpg` thumbnail; storage policies check `patient_ward(folder)` so access follows transfer. `patient_photos` (read/delete by ward members; insert only via `add_patient_photo` — consent required, logs a Photo timeline note). App: `preparePhoto()` (`lib/services/photo_prep.dart`, pure, tested: long side 1600 px q72 / high detail 2560 px q80, EXIF dropped, 360 px thumbnail), `PhotoService` (upload, 10-min signed links, delete files then row), `PatientPhotosSection`, `AddPhotoScreen`, `PhotoViewerScreen`; `SecureScreen` → Android `FLAG_SECURE` via `MainActivity` channel `com.foliomed.app/secure` (iOS/web can't block). Deleting a patient or ward cascades the rows but leaves the files in storage (needs a cleanup job).

- Workload report (migration `20261031000000`): `wards.shift_starts` (minutes after local midnight, default 480/840/1200; owner, `WardService.setShiftStarts`), `ward_workload(ward, from, to)` (owner or admin, ≤31 days) returns raw timings for jobs, urgent notes (posted → confirmed), reminders (due → done) and handovers (patients/missed). Grouping and maths in `lib/clinical/workload.dart` (pure, tested: `shiftAt` wraps the night past midnight, `WorkloadStats`, `byShift`, people A–Z). UI: `WorkloadScreen` from the ward page (owner/admin) and the admin ward page; shift editor on the ward page.

- Drugs (migration `20261101000000_drugs`): starter list `kDrugs` in `lib/tools/drugs/drug_list.dart` (NICU/PICU one-off doses with dilutions and max doses, infusions with usual ranges and a standard syringe "1 mL/h gives X" per setting; each drug has a `source`); maths in `drug_model.dart` (`bolusDose`, `mixture` — switches to a diluted stock under 0.1 mL — `rateFor`/`doseFor`, `doseSteps`, rounding). Every value is pinned in `test/drugs_test.dart`; sign-off sheet `docs/DRUG_VERIFICATION.md`. Our own wording only — never copy text, tables or code from other apps or drug books. Per ward: `ward_drug_settings` (owner: `set_ward_drug` vial / standard syringe / note / hidden; doctors or owner: `check_ward_drug` with the app's `drugSignature` — FNV-1a, web-safe — so a sign-off lapses when anything shown changes; changing vial or syringe also clears it server-side). `ward_drugs.dart` applies them (`WardDrug`, `careForWard`). Running infusions: `patient_infusions` via `start_infusion` / `change_infusion` / `stop_infusion` (Infusion timeline notes; follow transfer; discharge stops them). App: `EmergencyDrugsTool`, `InfusionTool(drugKey:, care:, weightKg:, patient:)` (drug picker, ½–4× strengths, 10/20/50 mL, rate table, Start on patient), `DrugScopeBuilder` (which ward's settings), `drug_widgets.dart` (check chip, details + sign-off, owner editor), `WardDrugsScreen` (ward page → Drug List), `PatientInfusionsSection`, handover "Infusions:" line (`HandoverExtras.infusions`).

- Medications and allergies (migration `20261102000000_medications`): `patient_medications` (context inpatient / home / past; inpatient started, changed, stopped by doctors or the ward owner; drug history by doctors and nurses), `patient_medication_events` (start/change/stop history), `patient_allergies` (doctors and nurses add; only doctors remove, with a reason), `patients.nka_*` ("no known allergies", cleared when an allergy is added). RPC-only writes (`add_medication`, `change_medication`, `stop_medication`, `add_allergy`, `remove_allergy`, `set_no_known_allergies`), each writing a Medication / Allergy timeline note; rows follow transfer. Logic (pure, tested in `test/medications_test.dart`): `lib/clinical/medications.dart` — `allergyHits` (name, drug group, possible penicillin→cephalosporin/carbapenem cross-reaction) and `doseWarning` (above the largest single dose in the drug list; warns, never blocks). App: `MedicationService`, `AllergyBanner` (top of the patient page), `PatientMedicationsSection` (Active / Previous / History), `medication_sheets.dart`; handover shows "⚠ ALLERGY: …" first and "On: …".

- Quick forms (migration `20261103000000_forms`): definitions are JSON sections → fields (`lib/forms/form_model.dart`: `FieldType` yesNo / choice / number / text / date / vitals; a field's `normal` makes other answers abnormal, which need a `<id>.detail`). Starter forms in `lib/forms/builtin_forms.dart` (ward round with review prompts, nursing admission, nursing vitals, admission evaluation with allergy/drug-history `link`s, pre-anaesthesia, surgical safety checklist adapted from WHO, post-op with Modified Aldrete); score sections (`FieldType.score` items with `points`, `ScoreSpec` bands, `scoreFor`) for FLACC, Modified Aldrete and STRONGkids — wording is ours, each cites its source; scored items are not editable in the form editor and aren't copied forward; a ward's own `form_templates` row with the same key replaces a built-in on that ward (`formsForWard`). Any doctor of the ward (or the owner) edits via `save_form_template` (version bumps when the definition changes). `patient_forms` keeps a copy of the definition; `save_patient_form` writes a Form timeline note (summary from `summariseForm` in `form_summary.dart`, pure and tested), an observation from the vitals (out-of-range values dropped) and a weight (newborn range only). No offline drafts (decided). Admission evaluation and nursing admission are due within 24 h (`lib/forms/form_due.dart`; patient page rows, handover OVERDUE actions). After saving, linked answers offer to open the allergy / drug-history sheets, and an abnormal score offers a reassessment reminder. Migration `20261104000000_form_weights` widens `weights` to 300–250000 g so forms record any child's weight. App: `PatientFormsSection` → `FormFillScreen` (All Normal, Copy from last time, details for abnormal answers) / `FormViewScreen`; ward page → Forms → `WardFormsScreen` / `FormEditorScreen`; handover shows the newest abnormal form in 24 h (`HandoverExtras.abnormalForms`).

- Labs and growth (migration `20261105000000_labs_growth`): `lab_results` (number or text, unit, report reference range, flag; batch insert only via `add_lab_results` which writes one Investigation note; members may delete) and `patient_measurements` (length / head; weights stay in `weights`). Catalogue, critical values and flags: `lib/clinical/labs.dart` (high/low only from the report's range — no assumed normal ranges); photo reading: `lib/clinical/lab_parser.dart` (unit conversion, ranges, implausible values dropped). App: `LabService`, `AddLabsScreen` (Scan Report via `TextScanService`), `PatientLabsSection` / `LabTrendScreen` (`TrendChart`), handover "Labs:" line for flagged results ≤24 h. WHO growth: `assets/clinical/who_growth.json` (LMS imported from WHO's xlsx — 0–5 y standards wfa/lhfa/hcfa, 5–19 y hfa/bmi), `lib/clinical/growth.dart` (z with WHO's restricted method beyond ±3 SD for weight/BMI, centiles, corrected age < 24 mo if < 37 wk), `GrowthChart`, `GrowthScreen` (patient page → Growth Charts), `GrowthTool`.

- Ward Watch features (migration `20261211020000_ward_watch`): `patients.admission_type` (emergency / elective / referred; in `toRow` and the form), `patients.operated_on` and `expected_discharge_on` (dates; never in `toRow` — `PatientService.setSurgeryDate` / `setPlannedDischarge` from the Team section). Stay maths in `lib/clinical/stay.dart` (pure, tested: admission day = Day 1, surgery day = POD 0, `isDischargeDue`). `patient_consults` (ward-scoped, follow transfer, realtime; one open referral per specialty) with RPC-only writes `request_consult` / `record_consult_opinion` / `close_consult` — doctors or the ward owner; each writes a Consult timeline note. Opinion text never shows on the board, only in `showConsultDetails` and the patient page. `patient_follows.until` (trigger `stamp_follow_until`): a follow lasts 7 days after discharge (the watch list), can be added up to then, and is cleared on readmit. App: `Consult` / `consultChips` / `patientsWithNewConsults` (`lib/models/consult.dart`, 48 h window), `ConsultService` (`forBoard` fetched with tracking), `PatientConsultsSection`, `StayBadge` / `ConsultChipView` on `PatientRow`, `PatientFilter.dischargeDue` / `consults` (shown only when used), sorts by consultant / age / admission type / post-op day, `BedBoard` (grid toggle on Patients; occupied beds only), Discharged This Week under My Patients (`Follows.watchlist`), first-run `guided_tour.dart` (`tour_seen_v1`, also Help → Take the Tour). Department / casualty views were left out: they would show wards the user hasn't joined.
- Resuscitation and guides: `lib/tools/resus.dart` (APLS weight/normal ranges, PALS hypotension/shocks, tubes, LMA) + `ResusTool` (first drugs from `kDrugs`); emergency guides as data in `lib/guides/guides.dart` (`Guide` / `GuideStep` / `GuideDose`, our own wording, each with a source; uncertain national-protocol doses are left to the unit protocol) shown by `GuideScreen`. Sign-off rows in `docs/TOOLS_VERIFICATION.md`.

- Tools tab (`lib/screens/tools/`, doctors/nurses): Emergency Drugs, Infusion Rate, Fluids & Glucose, Low Blood Glucose, Electrolytes, Corrected Age, Blood Pressure (Day 1 / Newborn / 1–17 Years: Zubrow 1995 in `bp_zubrow.dart`, Dionne 2012 in `bp_centiles.dart`, AAP 2017 tables in `bp_aap2017_data.dart` + staging in `bp_aap2017.dart`), Vaccines (NIS in `vaccines.dart`), Exchange Transfusion, Lines & Tubes, New Ballard (`ballard.dart`), plus scores (Apgar, Downes, Silverman-Anderson, Thompson, LATCH — data in `lib/tools/newborn_scores.dart`, one `ScoreTool` screen; finished scores copy or open compose prefilled). All maths in `lib/tools/neonatal_formulas.dart` (pure, tested; each constant cites its source). `kToolsVerified = false` shows the "not yet checked" banner — flip only after clinical sign-off (`docs/TOOLS_VERIFICATION.md`). Shared frame: `ToolPage`, `BabyRow` (prefill from a patient), `NumberRow`, `ResultCard`.

Test the schema locally without Docker: `supabase/tests/README.md` (suites 10–99m).

## User Roles & tabs
- **Doctor / Nurse** — Today (`lib/screens/today/`: Up Next list from `upNext()` — overdue/soon reminders, urgent unconfirmed notes, my + urgent/overdue jobs; At a Glance rows; Latest Notes → `WardNotesScreen` with To Confirm/All/Urgent; one + menu), Patients (`lib/screens/patients/patients_screen.dart`: ward board — `PatientRow` with bed column + `PatientSignals` marks, filter chips Admitted/Needs Attention/Newborns/Phototherapy/Discharged, sort menu; logic in `patient_board.dart`), Wards (`wards_tab.dart` → `ward_page.dart`), Profile. Doctors get the compose button in the nav bar; nurses confirm through the confirm sheet (`FeedNote`). UI says "confirm"; the DB column is still `is_acknowledged`.
- **Admin** — dashboard analytics, wards, staff list, profile
- Patient edits reuse `PatientFormScreen(existing:)`; the ward is changed only via Transfer.
- List UI uses `InsetGroup` / `SettingsRow` (`lib/widgets/inset_group.dart`) — iOS inset-grouped rows.

---

## Important File Locations
- `lib/main.dart` → `lib/app/startup.dart` (`prepareApp`, each step isolated) and `lib/app/foliomed_app.dart` (providers, theme, routes)
- `lib/app/routes.dart` — `Routes` (launch, welcome, sign-in, role, alert setup, home); `lib/app/home_shell.dart` — tab bar (`HomeShell`)
- `lib/screens/start/` — launch decision (`decideLaunch`), welcome, sign in, role, alert setup
- `lib/screens/patients/` — `PatientScreen` (contact-card header + Note/Job/Reminder buttons; Overview | Timeline), `PatientFormScreen` (add/edit)
- `lib/screens/notes/` — compose sheet, reply thread, confirm sheet, note actions (`FeedNote`, `NoteLine`)
- `lib/screens/account/` — `AccountScreen` (Profile tab), edit sheet; `lib/screens/help/` — help centre + topics; `lib/screens/admin/` — Overview, People, admin ward page
- Providers: `AccountProvider`, `PatientRoster`, `WardFeed`, `ReminderProvider`, `UnitProvider`, `AlertInbox`, `AppearanceProvider` (theme + extra text size on top of the phone's)
- Services: `AccountService` (Google/Apple via Supabase), `NotesRepository`, `PatientService`, `WardService`, `ReminderService`, `TrackingService`, `NewbornScreenService`, `UnitService`, `LiveNoteAlerts` (in-app realtime alerts), `PushRegistration` (FCM)
- `lib/config/supabase_config.dart` / `firebase_config.dart` — dart-define config
- `lib/utils/formatting.dart`, `friendly_error.dart` (all UI errors go through it), `stream_cache.dart`, `app_theme.dart` (palette-based Apple semantic colours)
- `landing/`, `status/` — static pages; `landing/supabase-public.js` shared reader
- `docs/provenance/` — Wardly provenance audit, per-file CSV, `compare.py` (lines) and `deep_compare.py` (structure + wording) (re-run after big rewrites)

## Design system (Apple HIG)
- Text: `appText(...)` / `appMonoText(...)` (`lib/utils/app_typography.dart`) — system font + size-specific tracking. Don't add Google Fonts.
- Sheets: `showAppSheet(...)` (`lib/widgets/app_sheet.dart`), never `showModalBottomSheet` — finger-tracking, velocity-projected dismiss, spring settle.
- Dialogs: `showAdaptiveDialog` + `AppAlertDialog` (`lib/widgets/app_alert_dialog.dart`) — native Cupertino alerts on iOS/macOS; filled button = default action, danger-coloured = destructive.
- Tab screens: content scrolls under the frosted tab bar (`extendBody`). Vertical scroll views in a tab screen must use `withBottomBarInset(context, padding)` (`lib/utils/layout.dart`); `CustomScrollView`s need a bottom spacer sliver.
- Taps on cards: `Pressable`. Haptics: `Haptics.selection/commit/success/destructive/error` only at meaningful moments.
- Honour `AppMotion.reduced(context)` (Reduce Motion) in any new animation.

## Removed / planned
- **Monitoring** (Edge station, AI vitals, HLS camera streams, video calls) and the Pro paywall were removed. The last version with them is the git tag `monitor-v1`; the `monitor_vitals*` tables and `monitor-snapshots` bucket still exist in the database, unused.
- **Photo text scan** (`lib/services/text_scan_service.dart`): image_picker + on-device ML Kit (Latin), Android/iOS only; photos are never uploaded.

## Known Gotchas
- Realtime `.stream()` accepts **one** filter — extra filters (e.g. `is_active`) are applied client-side.
- Create streams once per key (`StreamCache` or `late final`), never inline in `build`, or every rebuild opens a new channel.
- An UPDATE/DELETE blocked by RLS returns **zero rows, not an error** — use `.select()` and check the result where it matters (see `admin_staff_screen.dart`).
- SharedPreferences keys are versioned (`welcome_seen_v1`, `tips_dismissed_v1`, …) — bumping one re-shows that screen/tip.
- Apple Sign-In button is gated to iOS — never show on Android/Web. There are no desktop targets (macOS/Windows/Linux folders were removed).
- `ios/Runner/Runner.entitlements` → `aps-environment` must stay `production` for TestFlight/App Store builds.

---

## Android Signing
- Upload keystore: `android/app/foliomed-upload-key.jks`, credentials in `android/key.properties` (both gitignored; backup in `~/Public/foliomed/secrets/`).
- Upload key SHA-1 `43:79:9C:B3:F1:5C:C7:80:2C:40:2E:68:84:42:FF:DD:26:FD:1B:26`
- Google sign-in runs through Supabase OAuth, so no Android OAuth client / SHA-1 registration is needed for it.

## iOS Signing
- App Store Connect API key: Key ID `ZCU49PSMCN` (`AuthKey_ZCU49PSMCN.p8`, keep out of git).
- Team ID (App ID Prefix): `A6787TZ6CR`. App Store Apple ID is still a placeholder (`YOUR_APP_STORE_APPLE_ID`).
- Build number must increase on every upload (`+N` in pubspec).
