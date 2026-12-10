SET search_path = marketplace, pg_catalog;

CREATE TABLE IF NOT EXISTS price_audit (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id bigint NOT NULL REFERENCES products(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    old_price numeric(12,2) NOT NULL CHECK (old_price > 0),
    new_price numeric(12,2) NOT NULL CHECK (new_price > 0 AND new_price <> old_price),
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE products
    ADD COLUMN IF NOT EXISTS rating_count integer NOT NULL DEFAULT 0 CHECK (rating_count >= 0),
    ADD COLUMN IF NOT EXISTS rating_total bigint NOT NULL DEFAULT 0 CHECK (rating_total >= 0),
    ADD COLUMN IF NOT EXISTS rating numeric(3,2) GENERATED ALWAYS AS
        (round(rating_total::numeric / NULLIF(rating_count, 0), 2)) STORED;

-- При установке логики синхронизируем кэш с уже существующими отзывами.
WITH stats AS (
    SELECT product_id, count(*) AS review_count, sum(score) AS total_score
    FROM reviews GROUP BY product_id
)
UPDATE products p
SET rating_count = coalesce(s.review_count, 0), rating_total = coalesce(s.total_score, 0)
FROM products a LEFT JOIN stats s ON s.product_id = a.id
WHERE p.id = a.id;

CREATE OR REPLACE FUNCTION audit_product_price() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
BEGIN
    INSERT INTO price_audit(product_id, old_price, new_price)
    VALUES (NEW.id, OLD.price, NEW.price);
    RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER product_price_audit
AFTER UPDATE OF price ON products FOR EACH ROW
WHEN (OLD.price IS DISTINCT FROM NEW.price)
EXECUTE FUNCTION audit_product_price();

CREATE OR REPLACE FUNCTION update_product_rating() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
DECLARE
    previous_product bigint;
    previous_score smallint;
    current_product bigint;
    current_score smallint;
    delta record;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        previous_product := OLD.product_id;
        previous_score := OLD.score;
    END IF;
    IF TG_OP <> 'DELETE' THEN
        current_product := NEW.product_id;
        current_score := NEW.score;
    END IF;

    -- Обновления одной строки складываются. При переносе отзывы блокируют товары по ID.
    FOR delta IN
        SELECT product_id, sum(count_diff) AS count_diff, sum(score_diff) AS score_diff
        FROM (VALUES (previous_product, -1, -previous_score),
                     (current_product, 1, current_score)) AS v(product_id, count_diff, score_diff)
        WHERE product_id IS NOT NULL GROUP BY product_id ORDER BY product_id
    LOOP
        UPDATE products
        SET rating_count = rating_count + delta.count_diff,
            rating_total = rating_total + delta.score_diff
        WHERE id = delta.product_id;
    END LOOP;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER review_rating
AFTER INSERT OR UPDATE OF product_id, score OR DELETE ON reviews
FOR EACH ROW EXECUTE FUNCTION update_product_rating();

CREATE OR REPLACE FUNCTION reset_product_ratings() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
BEGIN
    UPDATE products SET rating_count = 0, rating_total = 0 WHERE rating_count <> 0;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER review_rating_truncate
AFTER TRUNCATE ON reviews FOR EACH STATEMENT EXECUTE FUNCTION reset_product_ratings();

CREATE OR REPLACE FUNCTION place_order(
    p_buyer_id bigint, p_products bigint[], p_quantities integer[]
) RETURNS bigint LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
DECLARE
    new_order bigint;
    item record;
    current_price numeric(12,2);
BEGIN
    IF coalesce(cardinality(p_products), 0) = 0
        OR cardinality(p_products) IS DISTINCT FROM cardinality(p_quantities)
        OR array_ndims(p_products) IS DISTINCT FROM 1
        OR array_ndims(p_quantities) IS DISTINCT FROM 1
        OR EXISTS (
            SELECT 1 FROM unnest(p_products, p_quantities) AS u(product_id, quantity)
            WHERE product_id IS NULL OR quantity IS NULL OR quantity <= 0
        )
        OR (SELECT count(DISTINCT id) FROM unnest(p_products) AS u(id)) <> cardinality(p_products)
    THEN
        RAISE EXCEPTION 'Передайте уникальные ID товаров и положительные количества'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO orders(buyer_id) VALUES (p_buyer_id)
        RETURNING id INTO new_order;
    FOR item IN
        SELECT product_id, quantity
        FROM unnest(p_products, p_quantities) AS u(product_id, quantity)
        ORDER BY product_id
    LOOP
        SELECT price INTO current_price FROM products
        WHERE id = item.product_id AND is_active FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Товар % отсутствует или недоступен', item.product_id
                USING ERRCODE = 'P0002';
        END IF;

        -- Проверка и списание выполняются одной командой под блокировкой строки.
        UPDATE inventory SET quantity = quantity - item.quantity
        WHERE product_id = item.product_id AND quantity >= item.quantity;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Недостаточно товара % для количества %', item.product_id, item.quantity
                USING ERRCODE = 'P0001';
        END IF;

        INSERT INTO order_items(order_id, product_id, quantity, unit_price)
        VALUES (new_order, item.product_id, item.quantity, current_price);
    END LOOP;
    RETURN new_order;
END;
$$;

CREATE OR REPLACE FUNCTION seller_period_revenue(
    p_seller_id bigint, p_from timestamptz, p_to timestamptz
) RETURNS numeric LANGUAGE plpgsql STABLE SET search_path = pg_catalog, marketplace AS $$
DECLARE
    period_revenue numeric;
BEGIN
    IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
        RAISE EXCEPTION 'Укажите непустой период [начало, конец)' USING ERRCODE = '22023';
    END IF;
    SELECT coalesce(sum(revenue), 0) INTO period_revenue
    FROM paid_sales
    WHERE seller_id = p_seller_id AND created_at >= p_from AND created_at < p_to;
    RETURN period_revenue;
END;
$$;
