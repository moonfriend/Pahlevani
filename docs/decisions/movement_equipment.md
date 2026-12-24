# Equipment and versions of a movement (2026-12-24)

**Equipment** is what a movement needs. It is chosen on the movement's own form
in admin, where a new one can be typed.

| Decision | Instead of | Why |
|---|---|---|
| A session's equipment is worked out from the moves it plays today | The `needs_meel` tick box | Can't be forgotten, and follows a ladder from level to level |
| `save_movement` saves all or nothing (0059) | Several calls from admin | Never half a movement |

**Easier and harder versions** of a move are simply movements, each with its own
recording and learning video, named so that search finds them together
("Push-up, wall", "Push-up, incline"). Nothing links them: a separate family
entity was built and dropped the same day as more than about 33 movements need.
A ladder has its own order of movements. If the Library should ever show
Lighter / Harder, link each version to its main move; don't chain them.

**Learning videos** are uploaded in admin → Movements, under a new address each
time, because phones and Cloudflare cache by address.

**Old app versions** still read `training_session.needs_meel`. Admin no longer
sets it, so a new session never shows as "needs meel" there. Drop the column
once those versions are locked out.

The old `movement_info.variations` texts stay hidden (`moveVariations = false`)
until they have been gone through; then they and their code can go.

**Security:** equipment is readable by activated accounts, like other content;
only the admin's service role writes it.

Checked by `scripts/db/test_movement_equipment.sh`.
