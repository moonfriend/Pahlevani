# Progression ladder: sessions that adapt to the person (2026-12-23)

A trainer writes a **ladder** (goal → levels → standards). A session's sets can
point at it. The app then works out exercise and reps from the person's own past
workouts.

| Decision | Instead of | Why |
|---|---|---|
| One place turns stored items into real ones (`DynamicSessionRepository`) | Logic in the player | List, preview, downloads and player can't disagree. Generated sessions can plug in here later |
| The phone calculates each step (`NextTargets`, `LadderPosition`) | Pre-written steps in the database | A trainer edits a few numbers, not dozens of rows. Works offline |
| The current step comes from past runs | A stored "current step" | Nothing can get out of sync between devices |
| `progression_id` on the item; the set number is the order in the session | A stored set number | Reordering can't break it. A set with 0 reps is simply not shown |
| `exercise_id` / `reps_to_do` stay filled on ladder items | Leaving them empty | Old app versions stop syncing on an empty exercise. The database refreshes them when a ladder is saved |
| The server recognises a repeated run by user + finish time | An id made on the phone | The database hands out all ids; sending twice is harmless |
| Ladders are saved by `save_progression` in one transaction | Several calls from admin | Never half a ladder, and levels keep the ids that workouts refer to |
| On for everybody, but a session with a ladder is always personal (`session_assignments`) | A switch per user | Reuses the existing private sessions; the database enforces who gets it |

The growth rules exist twice (Dart for the app, Python for admin's preview).
`test/fixtures/ladder_cases.json` tests both, so they can't drift apart.

**Path (`feat/path-7khan`) fits on top.** A Path item points at a session, and a
session with a ladder is an ordinary session, so finishing it already counts
there. Progress belongs to the ladder, not the session, so sessions at several
stops can continue one ladder. Still to decide then: the Path is the same for
everybody while ladder sessions are personal, and a stop can only ask for "done
N times", not "reached level X" (that can be read from `session_run_progression`).

Rules: +12% per session up to the next standard; down one session below 80% of
the total or 70% of any set; otherwise repeat. At the start of a level the app
stays there, and only asks about going back when the total is below 70%. Only the
first run of a day counts.
