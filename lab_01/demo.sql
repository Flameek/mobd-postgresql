SET search_path = marketplace, pg_catalog;
\echo 1. Созданные таблицы и количество ограничений
SELECT table_name AS таблица,
       (SELECT count(*) FROM information_schema.table_constraints c
        WHERE c.table_schema = t.table_schema AND c.table_name = t.table_name
          AND c.constraint_type <> 'CHECK') AS "PK, FK и UNIQUE"
FROM information_schema.tables t
WHERE table_schema = 'marketplace' AND table_type = 'BASE TABLE'
ORDER BY table_name;

\echo 2. Проверка первичных ключей и связей
SELECT contype AS тип, count(*) AS количество
FROM pg_constraint
WHERE connamespace = 'marketplace'::regnamespace
  AND contype IN ('p', 'f', 'u')
GROUP BY contype ORDER BY contype;
