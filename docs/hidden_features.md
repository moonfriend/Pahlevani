# Hidden features (release 1)

Release 1 is a curated first product (decided 2026-10-14; plan in the user's
`~/.claude/plans/binary-noodling-finch.md`, summary in `KASHI_REDESIGN_STATUS.md`).
Everything below is **built and tested, but hidden**. Nothing was deleted: the
code, the database tables and the widget tests are all still here. Read this
before removing "unused" code, and update it whenever you hide or bring back
a feature.

## Switches

`lib/core/release_features.dart` (`ReleaseFeatures`) holds the on/off
switches. Flip one to `true` to bring its feature back.

| Switch | Feature | Where it lives |
|---|---|---|
| `progressTab` | The Progress tab: shamseh, calendar, counted moves | `pages/progress/`, wired in `pages/shell/main_tabs.dart` |
| `shamseh` | The shamseh on the Complete screen (one tile per session). Release 1 shows today as a starred calendar day instead | `pages/session_flow/complete_page.dart` (`showShamseh`), `widgets/kashi/shamseh.dart` |
| `moveVariations` | The old text variations on the learning card, replaced by movements of their own (docs/decisions/movement_equipment.md); the card shows the session's reps instead | `pages/library/learning_card_page.dart` (`LearningCardPage.showVariations`) |
| `path` | **ON for testing (2026-11-14).** The Path (7khan) tab: the admin's stops as a trail climbing up, with a landmark per khan (design "Battlefield Sketches" 3b/3c), no lock yet. Ticks on videos and quotes are saved in `path_item_progress` (0054); classes count from the performed sessions started at the stop (0060). Decide before releasing | `pages/path/`, `widgets/path/`, wired in `pages/shell/main_tabs.dart`; rules in `docs/decisions/class_and_session.md` |
| `repLogging` | The Rep log after each counted move, then the reps on Complete and in history. Counted (tracked) moves still show the rep counter without it | `SessionPlayerCubit` (`repLogging` param), `AudioPlayerPage.repLogging`, `pages/session_flow/rep_log_page.dart`. The first update replaces it with Shena/Meel totals on Complete. |
| `trainerAssignment` | "Assign to a trainee" in a session's ⋮ menu. **Broken, fix before switching on:** it saves with a clock-based id (milliseconds) that the `int` column `training_session.id` can't hold. The database should hand out the id | `pages/training_session/training_sessions_page.dart`, `TrainingSessionRepositoryImpl.saveOwnedSession` |

## Removed from the player

The ⋮ menu with "Edit session" (it saved a private copy on the device).
Sessions are written in the admin panel.

## Removed from Home (restore from git)

Commit `f1fe3c8` ("curated Home") took these tiles off Home. Restore them from
`git show f1fe3c8^:lib/presentation/pages/home/home_page.dart` (and its test file):

- **Shamseh tile** (opens Progress). The widget itself is `widgets/kashi/shamseh.dart`.
- **Rep summary card** (`widgets/kashi/kashi_rep_summary_tile.dart`), which opens
  `pages/home/counted_moves_page.dart`.
- **Today carousel** of five sessions (Home now shows one main card; `_TodayCard`
  still supports several).
- **Other sessions** tile (tablet / web).
- **"All sessions"** row: see the next section.

## Reachable nowhere: the old session list

`pages/training_session/training_sessions_page.dart` (`TrainingSessionPage`) is
no longer reachable from the app. Its widget tests still run. It is the only
entry point for these features, so they are hidden with it:

- **Fitness test** (`lib/features/fitness_test/`), from the list's header menu.
  (The **Path** is also still in that menu, but has its own tab now: see the
  `path` switch above.)
- **Training history** (`pages/tracking/training_history_page.dart`), from the header menu.
- **The old sign-in screens**, from the header menu: `pages/auth/auth_page.dart`
  (username + Google), `invite_code_signup_page.dart` (username accounts) and
  `privacy_consent_page.dart`. Release 1 replaces them with the gate in
  `pages/access/` (email + password, consent with a terms version, activation
  code). **Google sign-in** is therefore unreachable in release 1.
- **Create and edit your own session** (`pages/training_session/edit_training_session_page.dart`),
  plus edit-a-copy, download and delete in a session's ⋮ menu.
- **Trainer: "Assign to a trainee"** (`pages/trainer/assign_session_page.dart`), in a
  session's ⋮ menu for trainers; also off by its own switch (see above). **Trainers (`profiles.is_trainer`) still reach the
  whole list from Profile → Trainer tools**; nobody else can.

The Linux integration journeys for this list (list renders, overflow menus,
delete, sign-in from the header menu) were removed from `integration_test/app_test.dart`
in the same change. Get them back from git history when the list returns.

## On, for whoever sees the session

- **Skills** (`ReleaseFeatures.skill = true`; migrations 0055-0057, 0060): sets whose
  reps grow per person, Learn items, progress to a goal. Like any session, one with a
  skill is for everybody or only for chosen people; the trainer sets it in the session
  builder ("Who sees it": `is_public`, and `session_assignments` from migration 0014).
  The broken in-app `trainerAssignment` switch isn't needed for this.
- **Performed sessions** (no switch, migration 0060): every finished session is saved on
  the server, and counted moves are confirmed at the end. **Review the privacy text
  before production.** See `docs/decisions/class_and_session.md`.

## Changed behaviour (not a switch)

- **The activation gate** (`pages/access/access_gate.dart`): account → consent →
  activation code → app. The database enforces it too (migration 0045): content
  is readable only by activated accounts and trainers.

- **Learning cards and the Library only cover moves with something to learn
  from:** a video (follow-along or educational) or explanation text
  (`Exercise.hasLearningContent`). Moves with a learning video lead the
  Library. In Learning mode only moves with a learning video
  (`Exercise.hasLearningVideo`) get a break before them; the rest play straight
  on, and "How to" still opens their card.
- **Athlete mode** (no learning breaks) is a small link under "Start the
  Training" in the session preview.
- **Zoorkhaneh mode** is a long-press on a Home session card, which asks
  "Start in Zoorkhaneh mode?" (`showSessionPlayMenu` in `session_start.dart`).
- **Every session is in the Library** (a Sessions list below the moves), so a
  session that isn't on Home (e.g. Advanced Sang and Kabbade) is still reachable.
- **Home's sessions come from admin slots** (`training_session.home_position`,
  migration 0043). A trainer-assigned session takes the main card (`home_lineup.dart`).
