# Families and equipment of a movement (2026-12-24)

Each easier or harder version of a move is a normal movement, with its own
recording and learning video. A **family** groups them, easiest first, with one
main move. **Equipment** is what a movement needs.

| Decision | Instead of | Why |
|---|---|---|
| Versions are movements | The text list in `movement_info.variations` | They can be trained, put on a ladder and have a video |
| Family and equipment are chosen on the movement's own form; a new one is typed there | A Families tab | Everything about a movement in one place |
| One family per movement, one order | Many families, several orders | Enough for push-ups, and simple to edit |
| `save_movement` saves all or nothing (0059) | Several calls from admin | Never half a movement |
| A family goes with its last movement | A delete button | Nothing to clean up |
| The main move can't leave while others remain | Picking a new main move silently | The Library card never changes by accident |
| A session's equipment is worked out from the moves it plays today | The `needs_meel` tick box | Can't be forgotten, and follows a ladder from level to level |
| Learning videos are uploaded in admin → Movements, under a new address each time | Linking them by hand | Phones and Cloudflare cache by address |

**In the app:** the Library shows a family as one card, its main move. The
learning card steps through the versions, each with its own video, text and
Learnt switch. Only versions with something to learn from are listed. The
preview and the player open just the move being trained.

**Old app versions** still read `training_session.needs_meel`. Admin no longer
sets it, so a new session never shows as "needs meel" there. Drop the column
once those versions are locked out.

The old `variations` texts stay hidden (`moveVariations = false`) until they
have been gone through; then they and their code can go.

**Security:** families and equipment are readable by activated accounts, like
other content; only the admin's service role writes them.

Checked by `scripts/db/test_movement_family_and_equipment.sh`.
