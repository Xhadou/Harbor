-- Gives every document a revision no device has ever seen, and lets every device ask for everything
-- once. Run it right after `wrangler d1 time-travel` put the database back, and before newer code
-- goes online again after code from before `changes` (migrations/0003) was online for a while:
--   npx wrangler d1 execute harbor-service --remote --file scripts/new-revisions.sql
-- Without it a document that was put back counts up to a number that a device remembers with something
-- else in it, and that device would write over it. restore.mjs does the same by itself.
-- Changes no document, and is safe to run more than once. (The largest number is JavaScript's.)
UPDATE docs SET rev = max(min(rev + 1, 9007199254740991), CAST(strftime('%s', 'now') AS INTEGER) * 1000);
DELETE FROM changes;
