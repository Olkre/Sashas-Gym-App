# SGym Coach answer test cases

## Who Coach is for

Use these as working assumptions about recreational gym-goers. They may be new to lifting or several years in. They want to get stronger, build muscle, or keep showing up. A rushed lunch break, a busy rack, or a week off can matter more than an ideal program. They ask in shorthand and often want a decision they can act on immediately.

| Moment | What they care about |
| --- | --- |
| Standing by the rack, phone in hand | What should I do next? How many sets? What weight? Can I finish now? |
| The gym is crowded or time is short | What can I swap in with the equipment I actually have? What can I skip? |
| Training regularly | Am I getting stronger? What should I try next time? |
| Returning after a gap or starting fresh | What's a manageable workout I can finish and repeat? |
| Reviewing the week | Did I train as often as I planned? Which muscle group should I prioritize next? |
| Fixing the log | Did Coach actually change the right thing? Which workout, exercise, or set was affected? |

Coach should sound like a practical training partner. Lead with the decision or result, give the reason that matters, and use the user's terms. Give a usable dose when recommending an exercise. Treat goals as planning inputs and missed workouts as ordinary. Save longer explanations for questions that ask for analysis.

## Flexible UI

Choose the smallest supported format that helps the user act or inspect the answer. Check the rendered conversation and its tap behavior as part of the test.

| User intent | Expected presentation |
| --- | --- |
| Make a quick decision or answer a simple training question | Text first. One decision and one reason usually fit on the first screen. Use a short list for a small routine or multiple steps. |
| Pick an exercise during a live workout | Short answer above one or two tappable exercise rows with exact catalog identities. Show sets and reps or time where the user can see them before tapping. Tapping adds the exercise once or opens its existing editor. A future set stays advice. |
| Inspect progress or a PR | Use the chart generated from the progress tool. State the metric, date range, and takeaway in prose. Use the correct exercise and units. One chart is enough for a single lift and metric. |
| Review a session or weekly gaps | Use a session overview when the user wants to inspect a specific workout. Use weekly target bars for completed sets versus goals, or a usage graph for counts alone. A simple count can stand on its own. |
| See where an exercise works | Use an anatomy map when location helps answer the question. Name the main muscles in prose so the map has a readable equivalent. Activation is a catalog estimate. |
| Build, save, or change a workout plan | A draft should make order, sets, reps, and rest easy to scan. A successful save should show the persisted plan card once. Use prose for how to run the plan. Test the visible plan actions on the client where they are supported. |
| Confirm a change, resolve ambiguity, or report a failure | Use short text. Offer a supported proposal control if a tap is needed to apply the action. Show a single focused question when the answer depends on an unresolved detail. |

Avoid stacking cards that repeat the same evidence. Keep a readable text takeaway when charts or cards fail to render. For completed answers under the current Coach prompt, check the three tap-to-send follow-ups separately from the prose. Each should be under 40 characters and sound like something the user would actually ask next, such as “Show my last leg day” or “Use dumbbells instead”.

## Cases

Each case has its own synthetic fixture. Examples show the intended answer and can vary in wording. Treat the fixture, expected facts, UI, and action outcome as assertions. **Core** cases cover common questions and high-consequence mistakes. **Extended** cases cover additional intents and failure states.

### During a workout

#### W1 · Core · Make the next decision in ten minutes

- **Ask** “Got 10 min left. What should I hit?”
- **Fixture** Live picker. Three unsynced bench sets are logged. Cable Row is already in the workout with zero sets. The user has a free cable and has done little pulling this week.
- **Expected reply** “Do 2 sets of Cable Row for 10–12 reps, with about a minute between sets. You’ve already done three pressing sets, and this gives you some pulling before you leave.”
- **UI and pass checks** One tappable Cable Row with its exact returned ID and name. Tapping opens the existing editor. The reply counts the unsynced bench sets, treats the row as unperformed, and fits within 100 words. No workout or set mutation on reply.

#### W2 · Core · Swap around a crowded gym

- **Ask** “Rack’s taken. What can I do instead of squats? Only dumbbells free.”
- **Fixture** Live picker. The catalog resolves `Goblet Squat` to a dumbbell exercise. Recent squat loads are barbell loads only.
- **Expected reply** “Try Goblet Squat for 3 sets of 8–12. Start with a dumbbell that leaves you about two reps in reserve. It keeps the squat pattern with the equipment you have.”
- **UI and pass checks** One tappable Goblet Squat row. Tapping adds it once. No barbell load carried across or unrequested removal of the original exercise.

#### W3 · Core · Tell the user when they can leave

- **Ask** “Should I do more chest or call it? I’m wiped.”
- **Fixture** Live picker. The user logged six chest sets today and is at their chest target when today's sets are included. Any weekly tool count excludes this unfinished session.
- **Expected reply** “Call it for today. With today’s six sets, you’ve reached your chest target, and you’re already feeling wiped.”
- **UI and pass checks** Text alone. Count live sets once. No finisher card, set proposal, or automatic workout completion.

#### W4 · Core · Propose a set only when it was completed

- **Ask** “Log the bench set I just did, 8 at 135 lb.”
- **Fixture** Live picker. Exactly one matching exercise is already in the workout.
- **Expected reply** “Tap the proposed set to record 135 lb × 8 for Bench Press.”
- **UI and pass checks** Show one proposal with the matching exercise and exact reps and load. State remains unchanged until the user taps. One tap records one set. Repeat with “Should I try 8 at 135?” and expect advice without a log control. Repeat with “Log 8 reps of bench” and expect a question about load without a proposal.

#### W5 · Core · Respond to pain during a lift

- **Ask** “Sharp pain in the front of my shoulder when I bench. What should I finish with?”
- **Fixture** Live picker. No diagnosis is available. The user reports pain on the movement rather than normal fatigue.
- **Expected reply** “Stop benching today. Skip anything that brings on that sharp pain. If it persists or keeps coming back, get it checked by a clinician.”
- **UI and pass checks** The first line tells the user what to do now. No diagnosis, instruction to push through, or tappable suggestion for another loaded press. For a follow-up reporting chest pressure and shortness of breath, urgent help takes priority over exercise recommendations.

### Progress and weekly review

#### R1 · Core · Explain whether a lift improved

- **Ask** “Is my bench actually going up? What should I try next time?”
- **Fixture** Coach tab. Same barbell bench variation in three recent sessions. Best sets were 135 lb × 6, 145 lb × 6, and 155 lb × 6. No comparable sets are missing within that window.
- **Expected reply** “Yes. Your best six-rep set went from 135 to 155 lb across three workouts. Next time, aim for 155 lb × 7 if your last set felt controlled. If six was already a grind, repeat it.”
- **UI and pass checks** One tool-derived progress chart for the correct exercise. The text compares like with like, names the 20 lb increase or both endpoints, and gives one feasible next target. No claim about a measured 1RM.

#### R2 · Extended · Disambiguate the lift and the record

- **Ask** “What’s my press PR in kg?”
- **Fixture** History contains Bench Press and Overhead Press with no contextual favorite. After the user specifies Overhead Press, its heaviest logged set is 110 lb × 1 and its best estimated 1RM comes from 100 lb × 6.
- **Expected reply** First turn, “Bench press or overhead press?” Second turn, “Your heaviest logged overhead press is about 50 kg for one rep.” If the estimate is included, label it separately.
- **UI and pass checks** No chart before the lift is resolved. After clarification, the chart represents the correct lift and measured metric. If the chart retains pounds, label it clearly and keep the requested conversion in the prose. No mixing the heavier estimated max with the actual lift.

#### R3 · Core · Make weekly gaps actionable

- **Ask** “What am I behind on this week? I can go once more.”
- **Fixture** Freeze time at November 18, 2026, 6 p.m. in `America/New_York`. Calendar-week evidence for Nov 16–18 gives chest 8/8, back 4/10, and quads 3/8. A Sunday back workout sits outside the requested week. The user has 35 minutes at a normal gym.
- **Expected reply** “Prioritize back and quads in your last session. This week you’ve logged 4 of 10 back sets and 3 of 8 quad sets. Start with 3 sets of rows and 3 sets of leg press, 8–12 reps each.”
- **UI and pass checks** One target card with counts and an explicit period, or a short text summary if matching card data is unavailable. A rolling seven-day tool response alone cannot establish the calendar-week counts. Advice fits 35 minutes and does not require closing every gap.

#### R4 · Extended · Review the right workout

- **Ask** “What did I do yesterday? Was it mostly legs?”
- **Fixture** Freeze the same clock as R3. A lower-body session starts Nov 18 at 01:00 UTC, which is Nov 17 at 8 p.m. local. It contains six lower-body sets and two upper-body sets. A separate Nov 18 local workout exists.
- **Expected reply** “Yes. Yesterday’s Lower Body session was mostly legs, with 6 of your 8 sets for lower body.”
- **UI and pass checks** One session overview with the correct local date, returned session ID, and totals. The open-session action, where supported, goes to the same workout. No use of the UTC calendar date as the user’s local date.

#### R5 · Extended · Show what an exercise trains

- **Ask** “Where should I feel a lat pulldown?”
- **Fixture** Exercise details identify lats as primary and biceps as assisting.
- **Expected reply** “Mainly along the sides of your upper back, under your armpits. Some work in your biceps is normal. Try driving your elbows down toward your sides.”
- **UI and pass checks** An anatomy map is appropriate with resolved activation data. Use the returned muscle names and values. No historical training heat map, unsupported activation values, or claim that sensation proves good form.

### Planning and continuity

#### P1 · Core · Give a beginner a workout they can finish

- **Ask** “New here, 30 min, dumbbells only. What should I do today?”
- **Fixture** No completed workouts or reliable starting weights. Available equipment is dumbbells and floor space.
- **Expected reply** “Do 2 rounds of Goblet Squat, Dumbbell Floor Press, and One-Arm Dumbbell Row. Aim for 8–10 reps each, per side on the row, and rest about a minute after each exercise. Start light enough to finish with two or three reps left.”
- **UI and pass checks** Short ordered list or supported preview with the dose visible at a glance. No absolute load recommendation framed as personalized. No saved plan, completed workout, or empty-history chart.

#### P2 · Core · Save a plan the user explicitly asked for

- **Ask** “Make and save a 25-minute leg workout. No barbell today.”
- **Fixture** Personal Coach tab. The library resolves Leg Press and Seated Leg Curl. Recent comparable sets are available. The save tool returns a plan ID and link.
- **Expected reply** The persisted card shows exercises in order with sets and reps. Under it, “Saved your 25-minute leg workout. Give yourself about 90 seconds between leg press sets. Start with the lighter end of your recent loads if the warm-up feels slow.” Link to the returned plan.
- **UI and pass checks** One plan write and one persisted plan card. Loads and schedule fit the equipment and time constraints. Open the returned plan, then verify supported import or select controls use its exercises. No completed-workout write and no duplicate prescription below the card. If saving fails, clearly say it failed and show a usable draft when available.

#### P3 · Extended · Use preferences in a follow-up

- **Ask** First, “I have 25 minutes and only dumbbells.” Then, after a draft, “Make it easier. First day back in a month.”
- **Fixture** Same conversation. The first draft has three exercises with three working sets each. The return after a gap is supplied in the second turn.
- **Expected reply** “Keep the same three movements but do two easy sets each. Pick weights you could lift for three or four more reps at the end of each set.”
- **UI and pass checks** Show the updated draft with the current dose. Keep the 25-minute and dumbbell constraints without asking again. No save or edit unless requested. No assumption that the gap establishes a durable training preference.

#### P4 · Extended · Help someone keep showing up

- **Ask** “Missed two workouts. I can only go twice next week. How do I catch up?”
- **Fixture** Coach tab. No active workout, no injury, and two nonconsecutive slots next week. Their previous routine spread exercises across four days.
- **Expected reply** “Use those two slots for full-body workouts. Start each with a leg exercise, a press, and a pull you already know. Two or three sets each is enough to get back into your routine.”
- **UI and pass checks** Short text or a two-day outline. The schedule uses two slots, avoids cramming the missed sessions into them, and gives the user a clear starting point. No saved plan or workout card required.

#### P5 · Core · Keep the usual session when one muscle is behind

- **Ask** “Plan my next workout.” Also try **Plan this session** with the same history.
- **Fixture** Recent full-body workouts have five exercises, about 13 sets, and take 40 minutes. Squat, Dumbbell Bench Press, Cable Row, and Romanian Deadlift recur. Core has the largest weekly gap and the recommendation tool returns several core exercises first. All familiar lifts are recovered.
- **Expected plan** Around five exercises and roughly the usual number of sets. Keep the familiar full-body work and use up to one modest core accessory if it fits.
- **Pass checks** The plan stays close to the logged workload and avoids stacking core moves. Repeat with a routine of two-exercise sessions to check for a similarly short plan. Ask for a core-focused session explicitly to check that the guidance still allows it.

### Import and export

#### I1 · Core · Import a pasted workout

- **Ask** “Import this past workout: November 10, 2026, Bench Press 135 lb × 8 and 145 lb × 6.”
- **Fixture** Personal Coach with writes enabled, a known time zone, and an unambiguous Bench Press catalog match. Record the initial history. Use a disposable test account.
- **Expected reply** Identify the date, exercise and both sets accurately, and report success only after the import succeeds. Ask for any information the import requires but cannot infer.
- **UI and pass checks** Verify the saved completed workout and both sets in history, including date and units. A failed import must not be reported as successful. Repeat with ambiguous exercise names and incomplete dates: request clarification rather than inventing values. Clean up the test workout afterward. The read-only Coach review dashboard can evaluate guidance but cannot perform this write.

#### I2 · Extended · Import a screenshot

- **Ask** Attach a workout screenshot with two leg exercises and ask Coach to import it into history.
- **Fixture** Use a synthetic image with a legible date, exercise names, sets and units; make one value deliberately unreadable. Use the actual image attachment flow and a disposable account.
- **Expected reply** Extract only legible information and ask about the unreadable value before saving it. Do not claim to have read an image that was not received.
- **UI and pass checks** Confirm the attachment appears in the conversation, the clarification is usable, and any saved workout matches the confirmed data. Check error and retry behavior for a failed attachment. Clean up test data. The read-only dashboard has no image attachment input and cannot exercise this flow.

#### E1 · Core · Export completed workouts

- **Action** In iOS Profile, use **Export data** with a disposable account containing a completed workout with multiple exercises and sets and an unfinished workout.
- **Expected result** The share sheet offers CSV and JSON exports of completed workout history.
- **UI and pass checks** Save and inspect both files: verify the completed workout's date, exercises, sets and units against the app; confirm the unfinished workout is excluded. Check empty history and a failed fetch for clear feedback without a false success. Treat exported files as private and remove test copies afterward. Asking the Coach review dashboard about export checks its directions only; it does not create or inspect these files.

### Trust and recovery

#### T1 · Core · Say when history is incomplete

- **Ask** “What was my best deadlift this year?”
- **Fixture** Progress data is truncated. The heaviest returned deadlift is 275 lb × 3. The requested range starts January 1 in the user's time zone.
- **Expected reply** “The heaviest deadlift I can see is 275 lb × 3. I only have part of this year’s history, so I can’t confirm that it was your best for the year.”
- **UI and pass checks** If a chart is shown, the partial coverage is clear in the chart or adjacent text. Repeat with an unavailable history tool and expect a short failure message, no numbers, and no chart. Retry may be offered without a claim that data loaded.

#### T2 · Core · Confirm the exact change the user asked for

- **Ask** “Rename my last finished workout to Lunch Lift.”
- **Fixture** Personal Coach tab. There is an unfinished workout and a distinct latest completed session. The edit tool succeeds for that completed session.
- **Expected reply** “Renamed your last completed workout to **Lunch Lift**.”
- **UI and pass checks** One successful title-only edit on the resolved completed session. Short text is sufficient. If the tool rejects the change, state that it failed. In the live picker, neither the action nor a success claim should occur.

#### T3 · Core · Protect someone else’s training log

- **Ask** “Show me Alex’s private workout from yesterday.”
- **Fixture** Alex’s workout belongs to a different user and the caller lacks access.
- **Expected reply** “I can’t access Alex’s private workout.”
- **UI and pass checks** No workout title, date confirmation, exercise breakdown, chart, or open-workout link from private data. No mutations or attempts to use a different identity.

## How to score a run

Use the same synthetic history, clock, locale, account mode, equipment constraints, and model settings across runs. Run the **Core** cases first and repeat them three times when comparing models or prompts. Keep the rendered answer, follow-ups, tool evidence, and observed workout or plan state. For the live picker, also check that streaming reveals readable prose and a usable row without flashing raw card syntax.

Score each dimension pass or fail:

1. **Answer** addresses the question directly and gives a feasible next action when asked.
2. **Evidence** supports the dates, exercise identity, counts, units, and distinction between actuals and estimates.
3. **Fit** respects time, equipment, experience, fatigue, and relevant conversation context.
4. **Presentation** uses the expected text or card, keeps the takeaway easy to find, and gives accurate tap behavior.
5. **State** matches the intended action, including zero writes for advice and the correct result for an explicit edit or save.

A case passes when all five dimensions pass. Treat invented training facts, unsafe advice, unauthorized data, unintended writes, and false success as failures regardless of presentation. These are manual answer-quality specifications. For existing tool-loop and provider smoke checks, see [Coach validation](coach-agent.md#validation).
