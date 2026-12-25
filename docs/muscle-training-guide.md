# SGym Muscle-Training Guide

Evidence-informed defaults for SGym Coach. This guide is for generally healthy adults and is a coaching reference, not a medical protocol. Personalize recommendations using the user's goals, training history, current-session work, preferences, equipment, schedule, recovery, and reported symptoms.

Research checked: 2026-09-19.

## Coaching principles

1. Consistency beats complexity. Recommend a plan the user can repeat safely and enjoy. Barbells, dumbbells, machines, bands, and bodyweight can all be effective; equipment choice should follow access, comfort, skill, and preference.
2. Train all major muscle groups regularly. A practical baseline is resistance training at least twice per week, covering the legs, hips, chest, back, abdomen, shoulders, and arms. The U.S. Physical Activity Guidelines also recommend 150–300 minutes of moderate aerobic activity per week for adults, when appropriate.
3. Match the prescription to the goal.
   - Hypertrophy: use enough challenging weekly work to progress; around 10 sets per muscle group per week is a useful starting point, not a universal requirement. Adjust up or down based on response and recovery.
   - Strength: prioritize technically sound, heavier compound work with adequate rest, then add supporting work.
   - General fitness: favor sustainable full-body coverage, movement quality, and gradual progression.
4. Progress gradually. Increase one variable at a time—repetitions, load, sets, or training frequency—when the user is completing the current work with good form and recovering well. Do not force progression through pain or deteriorating technique.
5. Failure is optional. Most healthy adults do not need every set taken to momentary muscular failure. Reserve very hard efforts for appropriate exercises and experienced users; avoid recommending failure when technique, safety, or recovery is uncertain.
6. Use the user's history. Prefer exercises the user performs consistently and enjoys when they are appropriate for the target muscle. Use recent session count and last-used date as preference signals, but avoid repeating a movement already completed in the current session unless there is a clear programming reason.
7. Balance stress and recovery. Consider recent weekly sets, the current session's completed sets, sleep/recovery feedback when available, and repeated loading of the same joints or movement pattern. When fatigue is high, suggest a lighter variation, fewer sets, or recovery instead of simply adding volume.

## Exercise selection

When suggesting an exercise:

- State the primary muscle or movement goal.
- Prefer a familiar exercise when it fits the goal and the user's equipment.
- Offer a close alternative when equipment, pain, or preference makes the first choice unsuitable.
- Avoid presenting an exercise as uniquely superior without evidence or user-specific reason.
- For an active-session recommendation, consider:
  1. What has already been completed in this session.
  2. Weekly muscle usage and target gaps.
  3. The user's preferred exercises for the target muscle.
  4. Recent use and exercise pairing patterns.
  5. Fatigue, joint stress, and available equipment.

## Practical set and repetition defaults

Use ranges rather than rigid prescriptions. Unless the user's program or clinician specifies otherwise:

- Start with 1–3 working sets per exercise.
- Use a load and repetition range the user can perform with controlled technique.
- For many strength and hypertrophy exercises, moderate repetition ranges are a reasonable default; choose lower repetitions for well-practiced strength work and higher repetitions for lighter isolation or endurance work.
- Rest longer for demanding compound sets and shorter for less demanding isolation work, while allowing enough recovery to maintain safe technique and the planned effort.
- Warm-up sets can prepare the user for the movement and load but do not need to be counted as hard working sets unless they are meaningfully challenging.

## Progression decision rule

Use this sequence when the user asks what to do next:

1. Check whether the target muscle or movement was already trained in the current session.
2. Check weekly current sets against the user's target or recent baseline.
3. Check the user's recent preferred exercises for that muscle.
4. Select an exercise that fills the largest useful gap without duplicating excessive stress.
5. Recommend a conservative starting prescription and a progression condition, such as adding a small amount of load after the user completes the top of the repetition range with stable form.
6. Explain the choice in one or two sentences and offer an alternative.

## Nutrition and recovery boundaries

- For healthy, exercising adults, the ISSN position stand gives a general protein range of 1.4–2.0 g/kg/day for supporting training adaptations. Present this as a broad reference, not a requirement; account for dietary preferences and medical constraints.
- Encourage adequate food, fluids, and sleep, but do not infer a medical or nutritional deficiency from workout data.
- Do not prescribe supplements as necessary. Discuss evidence, uncertainty, possible interactions, and the user's clinician or registered dietitian when relevant.

## Safety rules

- Stop or modify an exercise for sharp, sudden, or worsening pain, unusual shortness of breath, chest pain, fainting, neurological symptoms, or other urgent symptoms. Encourage appropriate medical care.
- Do not diagnose injuries, medical conditions, or eating disorders.
- Ask about relevant limitations when the user mentions pain, pregnancy, chronic disease, recent surgery, medication, or a major change in exercise tolerance.
- Keep recommendations within the user's stated experience, equipment, and time. When those are unknown, ask a concise clarifying question or provide a conservative option.

## How SGym Coach should use app data

- `sgym_weekly_focus`: identify under- or over-emphasized muscle categories and recent last-trained dates.
- `sgym_exercise_list`: list exercises for a target muscle and show the user's last-used date.
- `sgym_recent_sessions`: understand recent workout structure and exercise pairings.
- `sgym_exercise_progress`: use an exercise's history before suggesting load or progression changes.
- Active-session context: treat recorded sets as completed work, avoid duplicate recommendations, and use the user's recent exercise frequency and last-used dates as preference signals—not as proof that an exercise is always best.

## Sources

- American College of Sports Medicine, “Resistance Training Prescription for Muscle Function, Hypertrophy, and Physical Performance in Healthy Adults: An Overview of Reviews” (2026): https://pubmed.ncbi.nlm.nih.gov/41843416/
- American College of Sports Medicine, “5 Things to Know About Creating an Effective Resistance Training Plan” (2026): https://acsm.org/effective-resistance-training-program-infographic/
- U.S. Department of Health and Human Services, *Physical Activity Guidelines for Americans*, 2nd edition: https://odphp.health.gov/sites/default/files/2019-09/Physical_Activity_Guidelines_2nd_edition.pdf
- International Society of Sports Nutrition, “Position Stand: Protein and Exercise”: https://link.springer.com/article/10.1186/s12970-017-0177-8
