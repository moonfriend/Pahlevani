-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Drops movement.gloss for good. Nobody saw it: only a hidden edit screen
-- showed it, and movement_info.description does the same job. App versions
-- already out read it as "empty" once it is gone.
--
-- First look whether any text is worth keeping:
--   select id, name, gloss from public.movement where trim(gloss) <> '';
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.movement drop column if exists gloss;
