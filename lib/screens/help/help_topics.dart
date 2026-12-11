/// Help content, written for how FolioMed works today. Plain language,
/// one task per answer.
class HelpTopic {
  const HelpTopic(this.question, this.answer);
  final String question;
  final String answer;
}

class HelpSection {
  const HelpSection(this.title, this.topics);
  final String title;
  final List<HelpTopic> topics;
}

const List<HelpSection> kHelpSections = [
  HelpSection('Getting started', [
    HelpTopic('How do I get my team on FolioMed?',
        'On the Wards tab, tap Set Up a Ward, name it and choose its type (PNC, NICU, PICU, paediatric, adult or other — it sets the checks behind the status dots). You get a 5-digit code — tap Invite to share it. Colleagues tap Join a Ward and type it in.'),
    HelpTopic('What do the four tabs do?',
        'Today shows Up Next — overdue reminders, urgent notes and your jobs, most pressing first — then counts that open the full lists, and the latest notes. Patients lists everyone on your wards. Wards is where you create, join and manage wards and units. Profile holds your details and settings.'),
    HelpTopic('Doctor or nurse — what changes?',
        'Both see the same patients and notes. Doctors post notes from the compose button; nurses confirm notes through the confirm sheet, which records what was done. You can switch role in Profile.'),
  ]),
  HelpSection('Patients', [
    HelpTopic('How do I admit a patient?',
        'Tap the person+ button on Today or Patients. Name is the only required field; choose the ward (and unit, if your ward uses them). FolioMed gives every patient a permanent ID such as FM000123.'),
    HelpTopic('How do I edit, transfer or discharge?',
        'Open the patient and tap ••• in the top corner. Edit details changes the record; Transfer moves the patient — with their notes and reminders — to another ward you belong to; Discharge moves them to the Discharged list, and Readmit brings them back under the same ID.'),
    HelpTopic('What do the coloured dots mean?',
        'Each admitted patient has a dot beside the bed number. Red (filled) needs action now, amber (filled with a ring) means watch, green (ring) is settled, and grey (thin ring) means no status has been set on a PICU, paediatric or adult ward. The most serious reason wins: a status staff set by hand (Stable, Watch or Sick), urgent notes waiting to be confirmed, overdue reminders and urgent or overdue jobs, and checks that depend on the ward type. On PNC and NICU those are the latest bilirubin against the guideline line (red when it is above the line and phototherapy isn’t running), weight loss from birth (amber beyond 7%, red at 10%), a missing gestational age or risk factors, and on NICU a birth weight not regained by day 14. On PICU, ticking Ventilated or Inotropes while the status says Stable turns it amber. Wards of type Other use the newborn checks for babies under 28 days. Open the patient to see every reason. The dots are a prompt to look, never a diagnosis.'),
    HelpTopic('How do observations and NEWS2 / PEWS work?',
        'For patients 28 days and older, the patient page has an Observations section. Tap Add Observations and enter what you measured — the score updates as you type. Patients 16 and over get NEWS2 (not for use in pregnancy); children get Brighton PEWS, where you score behaviour, cardiovascular and respiratory 0–3 from the descriptions using your chart’s normal ranges for age. On paediatric, adult and Other wards the latest observations colour the status dot for 12 hours: NEWS2 5 or more, or PEWS 4 or more or any part scoring 3, is red; a single NEWS2 parameter scoring 3, or PEWS 3, is amber. A set with missing values can still raise the colour. The scoring has not yet been checked by a clinician for your unit — confirm against your chart.'),
    HelpTopic('How does the shift handover work?',
        'FolioMed uses I-PASS. On each patient’s page, keep a short Handover summary (what’s going on and the plan) and add If / Then lines for what the next shift should do if something changes. At shift change, open Patients → Census & handover → Handover and tap Start Handover. Each card shows the status dot and its reasons (Illness severity), the summary (Patient summary), open jobs and reminders (Action list) and the If / Then lines (Situation awareness). The person taking over sees “Handover from …” on Today, opens it on their own phone and taps Received on each patient — or Question to receive with a question. Finish Handover records anyone not received as missed. Share sends the same list as text.'),
    HelpTopic('How do I set a patient’s status?',
        'Open the patient and tap Status at the top of Overview. Choose Stable, Watch or Sick, add a short reason if it helps, and (on PICU) tick the support in place. Saving the same status again counts as a review; a status not reviewed in 12 hours on PICU, or 24 hours elsewhere, shows faded with Review. A status can raise the colour but can’t hide an automatic red — that clears when its cause does. Every change is written on the timeline. The ward owner sets the ward type on the ward’s page (Wards → the ward → About).'),
    HelpTopic('What is My Patients?',
        'Tap the star on a patient’s page to follow them. The My Patients filter on the Patients tab shows everyone you follow, plus patients you’ve written a note about in the last 48 hours or have an open job for. Follows are private to you. When a patient you follow goes home, they stay under Discharged This Week at the bottom of My Patients for 7 days, so you can look back at results or the discharge summary; you can also follow a patient up to a week after discharge. A follow ends early if the patient moves to a ward you’re not in.'),
    HelpTopic('What do Day 5 and POD 2 on a patient’s row mean?',
        'Day is the hospital day: the day of admission is Day 1, and it counts calendar days after that. POD is the post-operative day, shown once a surgery date is set under Team on the patient’s page: the day of surgery is POD 0. Team also holds the planned discharge day; patients whose planned day is today or earlier count under Discharges Due on the Patients tab. Admission type (emergency, elective or referred) is set when you admit or edit the patient, and the sort menu can order the list by it, by consultant, by age or by post-op day.'),
    HelpTopic('How do consults work?',
        'Doctors and the ward owner refer from the Consults section of a patient’s page: choose the specialty, add the question and mark it urgent if needed. The specialty shows as a chip on the Patients list while the review is awaited (outlined; red if urgent), and for 48 hours after they’ve seen the patient (filled). Tap a chip to read the latest opinion. On the patient’s page, tap the referral to record their opinion, or close it when they sign off. Every step is written on the timeline, and New Consults on the Patients tab lists patients referred or seen in the last 48 hours. Opinions never show on the list itself.'),
    HelpTopic('What is the bed view?',
        'On the Patients tab, the grid button at the top switches the list to a grid of beds, one tile per occupied bed, grouped by ward and unit like the list. Each tile shows the status colour, the hospital day, anything overdue or urgent, open jobs and awaited consults. Tap a tile to open the patient. Empty beds aren’t shown, because FolioMed doesn’t keep a bed list.'),
    HelpTopic('How do consultants and tags work?',
        'On a patient’s page, under Team, set the consultant (names already used in the ward are offered) and tick clinical tags such as NPO or Isolation. Tags show as small chips on the Patients list, and Filter (next to the sort button) narrows the list to one consultant or one tag. The ward owner edits the ward’s tag list on the ward’s page. Search also finds consultant names and tags.'),
    HelpTopic('How do clinical photos work?',
        'On a patient’s page, under Photos, tap Add Photo, then take or choose one. FolioMed shrinks it before upload (usually from a few MB to about 200–300 KB, or larger with High detail for X-rays) and removes hidden data such as location. Add a caption, tick Consent obtained, and Upload. Photos are stored online in FolioMed — never in your phone’s gallery — and only members of the patient’s current ward can see them; they move with the patient on transfer. Each photo adds a line to the timeline. On Android, screenshots are blocked while photos are on screen; iPhone and web can’t block them, so treat photos as part of the patient’s record.'),
    HelpTopic('What is the Workload report?',
        'For the ward owner and admins: Wards → the ward → Workload (admins: the ward’s page in Admin). For the last 24 hours, 7 or 30 days it shows jobs added and done (and the typical time to done), how quickly urgent notes were confirmed, reminders done late, handovers and missed patients — overall and per shift — plus counts per person, listed A–Z for planning rather than ranking. The owner sets the shift start times on the ward’s page (default 08:00, 14:00 and 20:00).'),
    HelpTopic('Can I find a baby by the mother’s name?',
        'Yes. Search on the Patients tab matches the patient’s name, the mother’s name, bed, diagnosis, FolioMed ID and hospital ID.'),
  ]),
  HelpSection('Newborns', [
    HelpTopic('How are hours of life worked out?',
        'From the birth date and time entered on the patient. Age shows in hours for the first week, then days, months and years.'),
    HelpTopic('How do the 48- and 72-hour investigations work?',
        'When you add a birth time, FolioMed asks whether you’ll send the investigations at 48 or 72 hours and how early to remind you (8 or 12 hours). At the hour it asks the ward whether they were sent, then asks for the results.'),
    HelpTopic('What do the bilirubin lines mean?',
        'The chart plots each reading against the phototherapy and exchange lines for the baby’s gestation (and, for AAP, neurotoxicity risk factors). The guideline follows the gestational age: NICE below 35 weeks, AAP 2022 from 35 weeks (record the neurotoxicity risk factors — on the baby’s page or while entering results — for AAP lines). This is decision support only — always confirm against the guideline and your clinical judgement.'),
    HelpTopic('What is the discharge checklist?',
        'On a newborn’s page, Discharge Checklist shows what’s done and what isn’t. FolioMed fills in the investigations, TSH, blood grouping, OAE, a bilirubin and a weight from the last 24 hours, and whether phototherapy has stopped. Staff tick Vitamin K, BCG, OPV-0, Hepatitis B, feeding, urine and meconium, counselling and follow-up. If anything is open when you discharge, FolioMed lists it first; you can still discharge.'),
    HelpTopic('Why does AAP ask about risk factors?',
        'AAP 2022 uses lower thresholds when a baby has a neurotoxicity risk factor such as haemolysis, G6PD deficiency or sepsis. Record them (or "none") under Bilirubin on the patient page; until then FolioMed won’t apply AAP lines.'),
  ]),
  HelpSection('Tools', [
    HelpTopic('What’s in the Tools tab?',
        'Bedside calculators — emergency drugs for NICU and PICU, infusion rates with standard syringes, fluids and GIR (with dextrose mixing), corrected age, exchange transfusion volumes, UVC/UAC and ETT — low blood glucose, electrolytes and anion gap, blood pressure centiles, the national vaccine schedule — and newborn scores: Apgar, Downes, Silverman-Anderson, Thompson, LATCH, New Ballard and Modified Sarnat. A finished score can be copied or added to the baby’s notes. Tap Fill from a Baby to fill in weight, day of life and gestation from an admitted patient, then check each value.'),
    HelpTopic('What else is in Tools for emergencies?',
        'Resuscitation Card: enter the age (and weight if known) for the estimated weight, normal vital signs, tube and laryngeal mask sizes, shock energies and the first drugs. Emergency guides — anaphylaxis, status epilepticus, DKA, acute severe asthma, snakebite and scorpion sting — show red flags and numbered steps with doses worked out for the weight. Growth (WHO) gives z-scores and centiles; each patient under 19 has Growth Charts on their page.'),
    HelpTopic('How do lab results work?',
        'Patient page → Labs → Add Results: type values in, or tap Scan Report to read a photo of the report (Android and iPhone). Check every scanned value before saving. High and low follow the reference range printed on the report; critically abnormal values (e.g. potassium above 6.5, sodium below 125, Hb below 7) are always flagged. Tap a test for its trend; long-press a result entered in error to delete it. Flagged results from the last 24 hours appear in handover.'),
    HelpTopic('How do Emergency Drugs and infusions work?',
        'Enter the weight and choose NICU or PICU. One-off doses show the dose, the volume to draw up and how to dilute it; infusions show the standard syringe (1 mL/h gives a set dose) with strengths from ½× to 4×, syringe sizes and a rate table. From a baby’s page or the Infusion Rate tool you can start an infusion on the record; changes and stops go on the timeline and into handover.'),
    HelpTopic('How do quick forms work?',
        'On the patient page, Forms → Fill a Form: ward round, nursing admission, nursing vitals, admission evaluation, pre-anaesthesia, surgical safety checklist, post-op and discharge, and any your ward has made. Tap Yes / No / N/A or a choice; All Normal fills the expected answers for a section, then change only the exceptions — any abnormal answer asks for a short description. Copy from last time starts from the previous form of the same kind. The dictation microphone on your phone’s keyboard works in every text box. Saving puts a short summary on the timeline (abnormal answers marked ⚠), records the vital signs, and shows abnormal answers from the last 24 hours in handover.'),
    HelpTopic('What are the scores in the forms?',
        'Some sections are published scoring tools: FLACC for pain in children who can’t say how much it hurts (0–10; 4 or more is moderate pain), the Modified Aldrete score for leaving recovery (9 or more is ready), and STRONGkids for nutrition risk on admission (4 or more is high risk). Tap one answer per item and the total and its meaning appear under the section. A worrying score is marked ⚠ on the timeline and in handover, and FolioMed offers a reminder to reassess. The admission evaluation and nursing admission are expected within 24 hours of admission; the patient page and handover show them as due, then overdue.'),
    HelpTopic('Can our ward change the forms?',
        'Yes — any doctor of the ward: ward page → Forms. Copy a built-in form to change it (your copy replaces it on this ward), or make a new one from Yes/No, choice, number, text, date and vital-sign fields. Give a field an expected answer and any other answer is marked abnormal. Each save is a new version; filled forms keep the version they used.'),
    HelpTopic('How do Medications work?',
        'On the patient page, Medications has three parts. Active: what the patient is on now — doctors start, change (the old dose is kept) and stop medicines, with a reason. Previous: medicines stopped on this admission, with their history. History: home medicines and important earlier drugs, plus allergies — doctors and nurses can add these. Every change goes on the timeline, and handover shows “On: …” for each patient.'),
    HelpTopic('How are allergies shown?',
        'Recorded allergies show as a red banner at the top of the patient page and first in handover. If none are recorded, tap None to record “no known allergies”. When a new medicine matches an allergy — by name, drug group (e.g. amoxicillin and penicillin) or a possible cross-reaction (penicillin and cephalosporins) — FolioMed warns before saving. It also warns when a dose is above the largest single dose in its drug list. Warnings never block; read them and decide.'),
    HelpTopic('Who signs off a drug?',
        'Each ward keeps its own drug list (ward page → Drug List). The owner can set the ward’s vial strengths, standard syringes and notes, or hide a drug; any doctor of the ward can sign a drug off after comparing it with the unit’s reference. A sign-off covers exactly what was shown — if the doses, vial or syringe change, the drug shows “Changed — recheck”.'),
    HelpTopic('Can I rely on the numbers?',
        'Each tool shows its formula and source. Until your unit has checked them, every tool says so at the top — confirm against your own protocol, and have a second person check drug rates.'),
  ]),
  HelpSection('Jobs', [
    HelpTopic('What is the job list?',
        'The day’s tasks for each patient, such as “Repeat TSB” or “Paeds review”, shared by the whole ward. Add one from Today (+ → New Job) or from the patient’s page. Tap the circle to tick it off; FolioMed records who did it and when.'),
    HelpTopic('How do I give a job to someone?',
        'When adding a job, set For to a colleague on the ward and they get a notification. Leave it as Anyone for whoever is free. On any job, tap it and choose I’ll Do It or Assign To….'),
    HelpTopic('Where do finished and old jobs go?',
        'Ticked jobs stay under Jobs → Done until midnight and on the patient’s page for 24 hours. Jobs move with the patient on transfer and drop off the list once the patient is discharged.'),
  ]),
  HelpSection('Notes and reminders', [
    HelpTopic('Who sees a note?',
        'Everyone in that patient’s ward, in real time. Urgent notes are highlighted and alert the team.'),
    HelpTopic('Where are all the notes?',
        'On Today, tap Show All next to Latest Notes (or Notes to Confirm). The ⇕ button there switches between one line per note and full notes.'),
    HelpTopic('How do reminders follow up?',
        'When a reminder is due, FolioMed asks "has this been done?". Yes closes it for the whole ward; Not yet asks again in an hour.'),
  ]),
  HelpSection('Wards and units', [
    HelpTopic('What is a unit?',
        'A team inside a ward, such as Unit A and Unit B. The ward owner creates units on the ward page; patients can then be assigned to one. Everyone in the ward still sees every unit.'),
    HelpTopic('How do I see only my unit?',
        'Open the ward and set My unit. Today and Patients then open on your unit; use the filter button to change it.'),
    HelpTopic('Census and handover',
        'On Patients, tap the clipboard button. Census gives the day’s head count; Handover lists each baby with what needs attention, ready to share.'),
  ]),
  HelpSection('Alerts', [
    HelpTopic('I’m not getting alerts',
        'On Android, open Profile → Alert Setup and make sure every item shows a tick. Some brands also need auto-start allowed — the screen tells you where.'),
  ]),
  HelpSection('Account and privacy', [
    HelpTopic('Where is patient data kept?',
        'In FolioMed’s secure database, visible only to members of the patient’s ward. Photos you scan are read on your phone and never uploaded. See the privacy policy for details.'),
    HelpTopic('How do I delete my account?',
        'Profile → Delete account. This also deletes any wards you own, with their patients and notes, so hand ownership on first if your team still needs them.'),
  ]),
];

/// Topics whose question or answer contain every word of [query].
List<(HelpSection, HelpTopic)> searchHelp(String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final s in kHelpSections)
      for (final t in s.topics)
        if (words.every((w) => '${t.question} ${t.answer}'.toLowerCase().contains(w))) (s, t),
  ];
}
