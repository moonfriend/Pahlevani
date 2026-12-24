# Security note: progression ladder (2026-12-23)

**New personal data:** the reps a person confirms, per set, with the time
(`session_run`, `session_run_set`, `session_run_progression`).
**The privacy text must be reviewed before this reaches production.**

- **Own rows only.** Row-level security limits reading and adding to the owner.
  Nobody can change or delete a stored run through the app. Deleting the account
  deletes its runs.
- **Saving** goes through `save_session_run`, which runs with the caller's own
  rights and stores a run completely or not at all.
- **Ladders** are readable by activated accounts, like other content. Only the
  admin's service role can write them; `save_progression` is closed to app users.
- **On the phone** runs are kept per user id, unencrypted, like the other local
  data. They stay after sign-out (so unsent runs aren't lost) and after account
  deletion, until the app's data is removed. Another account never sees them.

Checked by `scripts/db/test_progression.sh`.
