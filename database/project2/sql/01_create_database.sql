-- Run once in an existing maintenance connection, with auto-commit enabled.
-- This creates a separate empty database; it does not modify existing databases.
CREATE DATABASE project2 TEMPLATE template0 ENCODING 'UTF8';
