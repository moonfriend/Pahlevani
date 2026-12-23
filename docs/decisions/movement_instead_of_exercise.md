# Sessions point at movements, not exercises (2026-12-24)

`exercise` began as "a recording of a movement". Its audio moved to
`movement_audio_track`, and all that was left was a link to a movement. Admin
could no longer create one, so a new movement couldn't be used in a session.

| Decision | Instead of | Why |
|---|---|---|
| Session items, ladder levels and workout sets have `movement_id` (0057) | An exercise in between | One thing to create, one id to follow |
| `exercise` and `training_session_item.exercise_id` stay, filled by triggers | Dropping them now | App versions already out read them |
| New movements get numbers above every used one | Continuing the movement numbers | Exercise 75 belongs to movement 41; a movement 75 would mix them up |
| The app translates old ids with a fixed list of six doubles (`movement_id.dart`) | Reading `exercise` once more | Phones hold cached items and moves marked learnt; the list can't grow |
| Items have a database id (0057) | `session * 10000 + position` made by the app | The id stays when an item moves |
| Admin saves items with `save_session_items` in one transaction | Delete all, insert again | Keeps the ids, and a failure can't leave an empty session |
| `movement.gloss` is dropped (0058) | Keeping it | Nobody saw it; `movement_info.description` does the job |

Admin's Sessions, Ladders and Inspector tabs need 0057 and say so without it.

**Later, once those app versions are gone (release gate):** drop
`training_session_item.exercise_id`, the two triggers and `exercise`.

Checked by `scripts/db/test_movement_instead_of_exercise.sh`.
