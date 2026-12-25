# Class, performed session, skill, and how a stop on the Path is passed (2026-12-24)

| Word | Means | Table |
|---|---|---|
| **Class** | The recipe a trainer writes | `training_session` (name kept for old app versions) |
| **Performed session** | What one person did, complete by itself | `performed_session`, `performed_session_item` |
| **Skill** (was "ladder") | Goal → levels → hurdles (`standards` in the code and database) | `skill`, `skill_level` |

## Rules

- **When it is calculated:** the app works out today's sessions from the classes
  and what was done, when it loads them and again after each saved session. They
  are never stored.
- **When it is saved:** at the end. Left in the middle, the app asks "Save what
  you did?"; yes keeps it with an empty `completed_at`, and it counts for nothing.
- **Next reps:** from the latest *completed* session with the skill. Every set in
  full: +12% up to the next hurdle. Below 80% of the total or 70% of a set: one
  session back. Otherwise, and at the start of a later level: the same again.
- **Skill finished:** its last hurdle was done in full once. It stays finished
  and the reps stay at that hurdle.
- **Class finished at a stop:** completed `repeat_count` times, started *from that
  stop*, and every skill in it is finished.
- **Stop passed:** all its classes finished, all its videos and quotes ticked. So
  a skill should end where the stop should end.
- A session from Home or the Library is saved and moves the skill, but counts for
  no stop. Zoorkhaneh mode is not saved: its moves loop, nothing is asked.

## Decisions

| Decision | Instead of | Why |
|---|---|---|
| One place turns stored items into today's (`DynamicSessionRepository`) | Logic in the player | List, preview, downloads and player can't disagree |
| Position on a skill and on the Path is worked out from the sessions | Storing it | Nothing can get out of sync between devices |
| Every item is saved, with `asked` and `done` | Only the counted ones | The session is complete without looking back at the class, which may change |
| `skill_level_id` on the item | Skill id, or a kind | The level tells the skill and the exact standards |
| `path_node_id` on the session | Guessing the stop from the class | The same class can be on several stops |
| The server recognises a repeated session by person + start time | An id made on the phone | The database hands out all ids; sending twice is harmless |
| `path_item_progress` holds only ticks on videos and quotes | Counting sessions there too | One source for what was done |
| A new phone fetches the whole history once, later only the newest part | The latest 200 | A skill finished long ago must stay finished |
| `movement_id` / `reps_to_do` stay filled on skill items | Leaving them empty | Old app versions stop syncing on an empty movement |

`asked` and `done` are in the class item's own unit: reps where the item is
"Counted" (`is_tracked`), otherwise repeats of the recording (about minutes). A
learning video is 1.

The growth rules exist twice (Dart for the app, Python for admin's preview).
`test/fixtures/skill_cases.json` tests both, so they can't drift apart.

**Not built yet:** tests for milestones, a detailed progress view in a stop,
going back a level, moves without audio, and joining the phone's older history
(calendar, Complete screen) with these sessions.
