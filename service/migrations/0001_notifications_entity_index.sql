-- Unfriending and answering a request delete notifications by the friend edge they are about
-- (DELETE ... WHERE entity_id = ?); without this index each one reads the whole table.
-- Safe to run more than once. Already in schema.sql for new databases.
CREATE INDEX IF NOT EXISTS notifications_entity ON notifications (entity_id);
