# Security note: performed sessions (2026-12-24)

**New personal data:** every workout a person finishes, or leaves and chooses to
save, is stored on the server: class, stop on the Path, start and end time, and
for each item what was asked and done. Before, only the phone knew this.
**The privacy text must be reviewed before this reaches production.**

- **Own rows only.** Row-level security limits reading and adding to the owner.
  Nobody can change or delete a stored session through the app. Signed out there
  is nothing to read. Deleting the account deletes its sessions.
- **Saving** goes through `save_performed_session`, which runs with the caller's
  own rights, always files the session under the signed-in account, and stores it
  completely or not at all.
- **Skills** are readable by activated accounts, like other content. Only the
  admin's service role can write them; `save_skill` is closed to app users.
- **On the phone** sessions are kept per user id, unencrypted, like the other
  local data. They stay after sign-out (so unsent ones aren't lost) and after
  account deletion, until the app's data is removed. Another account never sees
  them.
- **Trust:** the numbers come from the phone, so a person can make up their own.
  That only moves their own progress.

Checked by `scripts/db/test_performed_session.sh`.
