-- Сравнение двух вариантов одной аналитической выборки.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = marketplace, pg_catalog;
SET LOCAL TIME ZONE 'UTC';

-- В исходном наборе в марте есть продажи у всех покупателей.
-- Добавляем один граничный случай в рамках откатываемой транзакции.
INSERT INTO buyers(name, email)
VALUES ('Покупатель без заказов', 'optimization-demo@example.test');

CREATE TEMP VIEW buyers_before AS
SELECT b.id, (
    SELECT count(*) FROM orders o
    WHERE o.buyer_id = b.id AND o.status = 'paid'
      AND o.created_at >= timestamptz '2026-03-01 00:00+00'
      AND o.created_at < timestamptz '2026-04-01 00:00+00'
) AS paid_orders
FROM buyers b;

CREATE TEMP VIEW buyers_after AS
SELECT b.id, coalesce(m.paid_orders, 0) AS paid_orders
FROM buyers b
LEFT JOIN (
    SELECT o.buyer_id, count(*) AS paid_orders
    FROM orders o
    WHERE o.status = 'paid'
      AND o.created_at >= timestamptz '2026-03-01 00:00+00'
      AND o.created_at < timestamptz '2026-04-01 00:00+00'
    GROUP BY o.buyer_id
) m ON m.buyer_id = b.id;

DO $$
BEGIN
    IF EXISTS (
        (SELECT * FROM buyers_before EXCEPT ALL SELECT * FROM buyers_after)
        UNION ALL
        (SELECT * FROM buyers_after EXCEPT ALL SELECT * FROM buyers_before)
    ) THEN RAISE EXCEPTION 'Выборки различаются'; END IF;
END;
$$;

SELECT count(*) AS buyer_count,
       count(*) FILTER (WHERE paid_orders = 0) AS without_paid_orders,
       sum(paid_orders) AS paid_orders
FROM buyers_after;

\echo Исходный вариант после проверки эквивалентности
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, paid_orders FROM buyers_before ORDER BY paid_orders DESC, id LIMIT 8;

\echo Группировка за один проход после проверки эквивалентности
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, paid_orders FROM buyers_after ORDER BY paid_orders DESC, id LIMIT 8;

SELECT id, paid_orders FROM buyers_after ORDER BY paid_orders DESC, id LIMIT 8;
ROLLBACK;
