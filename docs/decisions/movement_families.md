# Families: easier and harder versions of a move (2026-12-24)

Each version is a normal movement, with its own recording and learning video. A
**family** groups them, easiest first, with one main move.

| Decision | Instead of | Why |
|---|---|---|
| Versions are movements | The text list in `movement_info.variations` | They can be trained, put on a ladder and have a video |
| A family table (0059) | Each version pointing at a main move | Any version can go; the main one only after another is chosen |
| One family per movement, one order | Many families, several orders | Enough for push-ups, and simple to edit |
| `save_movement_family` saves all or nothing, and creates new versions | Several calls from admin | Never half a family |
| Learning videos are uploaded in admin → Movements, under a new address each time | Linking them by hand | Phones and Cloudflare cache by address |

Admin's search lists a family together ("Wall push-up - Push-up 1/4"), so typing
the family's name finds all its moves.

**The app doesn't read families yet.** Planned: one Library card per family, with
its lighter and harder versions. The old `variations` texts stay hidden
(`moveVariations = false`) until they have been gone through.

**Security:** families are readable by activated accounts, like other content;
only the admin's service role writes them.

Checked by `scripts/db/test_movement_family.sh`.
