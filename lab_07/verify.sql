SET search_path = marketplace, pg_catalog;
BEGIN;
DO $$
DECLARE
    before_stock integer;
    before_orders bigint;
    before_items bigint;
BEGIN
    IF (SELECT count(*) FROM products) <> 24000 OR (SELECT count(*) FROM orders) <> 16000
       OR (SELECT count(*) FROM order_items) <> 32000
    THEN RAISE EXCEPTION 'Неожиданный объём данных'; END IF;
    RAISE NOTICE 'Объём: 24000 товаров, 16000 заказов, 32000 позиций';

    IF EXISTS (SELECT 1 FROM products p LEFT JOIN inventory i ON i.product_id = p.id
               WHERE i.product_id IS NULL OR i.quantity < 0)
       OR EXISTS (SELECT 1 FROM orders o WHERE NOT EXISTS (
           SELECT 1 FROM order_items oi WHERE oi.order_id = o.id))
       OR EXISTS (
           SELECT 1
           FROM orders o LEFT JOIN payments p ON p.order_id = o.id
           LEFT JOIN (SELECT order_id, sum(revenue) AS total FROM paid_sales GROUP BY order_id) s
               ON s.order_id = o.id
           WHERE (o.status = 'paid') <> (p.order_id IS NOT NULL)
              OR p.amount IS DISTINCT FROM s.total
       )
    THEN RAISE EXCEPTION 'Нарушена согласованность заказов, платежей или остатков'; END IF;
    RAISE NOTICE 'У каждого товара есть неотрицательный остаток, у каждого заказа — позиции';
    RAISE NOTICE 'Статус и сумма платежа проверены для каждого заказа';

    BEGIN
        INSERT INTO orders (buyer_id) VALUES (1);
        SET CONSTRAINTS ALL IMMEDIATE;
        RAISE EXCEPTION 'Заказ без позиций принят';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE '23514: вставка заказа без позиций отклонена';
    END;

    BEGIN
        DELETE FROM order_items WHERE order_id = 1;
        SET CONSTRAINTS ALL IMMEDIATE;
        RAISE EXCEPTION 'Последние позиции заказа удалены';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE '23514: удаление всех позиций заказа отклонено';
    END;

    SELECT quantity INTO before_stock FROM inventory WHERE product_id = 1;
    SELECT count(*) INTO before_orders FROM orders;
    SELECT count(*) INTO before_items FROM order_items;
    BEGIN
        PERFORM place_order(1, ARRAY[1, 2]::bigint[], ARRAY[1, 999999]);
        RAISE SQLSTATE 'XX000' USING MESSAGE = 'Ожидалась ошибка нехватки остатка';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM NOT LIKE 'Недостаточно товара 2%' THEN RAISE; END IF;
    END;

    IF before_stock <> (SELECT quantity FROM inventory WHERE product_id = 1)
       OR before_orders <> (SELECT count(*) FROM orders)
       OR before_items <> (SELECT count(*) FROM order_items)
    THEN RAISE EXCEPTION 'При ошибке остались частичные изменения'; END IF;
    RAISE NOTICE 'P0001: после ошибки второй позиции восстановлены остаток %, заказы %, позиции %',
        before_stock, before_orders, before_items;

    UPDATE products SET price = price + 1 WHERE id = 1;
    UPDATE products SET price = price WHERE id = 1;
    IF (SELECT count(*) FROM price_audit WHERE product_id = 1 AND new_price = old_price + 1) <> 1
       OR (SELECT count(*) FROM price_audit WHERE product_id = 1) <> 1
    THEN RAISE EXCEPTION 'Аудит цены не совпал с изменением'; END IF;
    RAISE NOTICE 'Аудит: одна запись для изменения цены и повторного присваивания';

    DELETE FROM reviews WHERE buyer_id = 1 AND product_id IN (1, 2);
    INSERT INTO reviews(buyer_id, product_id, score) VALUES (1, 1, 5);
    UPDATE reviews SET product_id = 2, score = 2 WHERE buyer_id = 1 AND product_id = 1;
    IF EXISTS (
        SELECT 1 FROM products p LEFT JOIN
            (SELECT product_id, count(*) AS qty, sum(score) AS total FROM reviews GROUP BY product_id) r
            ON r.product_id = p.id
        WHERE p.rating_count <> coalesce(r.qty, 0) OR p.rating_total <> coalesce(r.total, 0)
    ) THEN RAISE EXCEPTION 'Рейтинг расходится с отзывами'; END IF;
    RAISE NOTICE 'Кэш: счётчик и сумма оценок совпали после переноса отзыва';
END;
$$;
ROLLBACK;

SELECT 'Все проверки целостности пройдены' AS результат;
