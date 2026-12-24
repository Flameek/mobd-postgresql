-- Демонстрация на итоговой схеме. Объекты и данные откатываются.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = marketplace, pg_catalog;

CREATE TABLE product_operations_log (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    product_id bigint NOT NULL,
    old_row jsonb,
    new_row jsonb,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    performed_by text NOT NULL DEFAULT current_user,
    CHECK (
        (operation = 'INSERT' AND old_row IS NULL AND new_row IS NOT NULL)
        OR (operation = 'UPDATE' AND old_row IS NOT NULL AND new_row IS NOT NULL)
        OR (operation = 'DELETE' AND old_row IS NOT NULL AND new_row IS NULL)
    )
);

CREATE FUNCTION log_product_operation() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO product_operations_log(operation, product_id, new_row)
        VALUES (TG_OP, NEW.id, to_jsonb(NEW));
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO product_operations_log(operation, product_id, old_row)
        VALUES (TG_OP, OLD.id, to_jsonb(OLD));
    ELSE
        INSERT INTO product_operations_log(operation, product_id, old_row, new_row)
        VALUES (TG_OP, NEW.id, to_jsonb(OLD), to_jsonb(NEW));
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER product_operation_log
AFTER INSERT OR UPDATE OR DELETE ON products
FOR EACH ROW EXECUTE FUNCTION log_product_operation();

DO $$
DECLARE
    demo_product bigint;
    demo_order bigint;
BEGIN
    INSERT INTO products(seller_id, category_id, sku, title, price)
    VALUES (1, 4, 'AUDIT-DEMO', 'Аудит: тестовый товар', 100)
    RETURNING id INTO demo_product;

    UPDATE products SET title = 'Аудит: новое название' WHERE id = demo_product;
    DELETE FROM products WHERE id = demo_product;

    IF (SELECT array_agg(operation ORDER BY id) FROM product_operations_log
        WHERE product_id = demo_product) IS DISTINCT FROM ARRAY['INSERT', 'UPDATE', 'DELETE']
       OR NOT EXISTS (
           SELECT 1 FROM product_operations_log WHERE product_id = demo_product
             AND operation = 'UPDATE' AND old_row ->> 'title' = 'Аудит: тестовый товар'
             AND new_row ->> 'title' = 'Аудит: новое название'
       )
    THEN RAISE EXCEPTION 'Проверка операций с товаром не пройдена'; END IF;

    BEGIN
        INSERT INTO products(seller_id, category_id, sku, title, price)
        VALUES (1, 4, 'STOCK-DEMO', 'Остаток: тестовый товар', 150)
        RETURNING id INTO demo_product;
        INSERT INTO inventory(product_id, quantity) VALUES (demo_product, 3);
        demo_order := place_order(1, ARRAY[demo_product], ARRAY[3]);
        IF (SELECT quantity FROM inventory WHERE product_id = demo_product) <> 0
           OR NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = demo_order
                          AND oi.product_id = demo_product AND oi.quantity = 3)
        THEN RAISE EXCEPTION 'Некорректное списание'; END IF;

        BEGIN
            PERFORM place_order(1, ARRAY[demo_product], ARRAY[1]);
            RAISE SQLSTATE 'XX000' USING MESSAGE = 'Оформлен заказ сверх остатка';
        EXCEPTION WHEN raise_exception THEN
            IF SQLERRM NOT LIKE 'Недостаточно товара %' THEN RAISE; END IF;
        END;

        RAISE SQLSTATE 'P1234' USING MESSAGE = 'Откат сценария проверки остатков';
    EXCEPTION WHEN SQLSTATE 'P1234' THEN NULL;
    END;
END;
$$;

SELECT operation, product_id, old_row ->> 'title' AS old_title,
       new_row ->> 'title' AS new_title
FROM product_operations_log ORDER BY id;
SELECT 'Списание до нуля и отказ при покупке сверх остатка проверены' AS result;
ROLLBACK;
