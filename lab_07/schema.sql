-- Воссоздание изолированной учебной схемы. Все данные в ней будут удалены.
BEGIN;
DROP SCHEMA IF EXISTS marketplace CASCADE;
CREATE SCHEMA marketplace;
SET search_path = marketplace, pg_catalog;

CREATE TABLE buyers (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL CHECK (btrim(name) <> ''),
    email text NOT NULL UNIQUE
);

CREATE TABLE sellers (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL CHECK (btrim(name) <> ''),
    email text NOT NULL UNIQUE
);

CREATE TABLE categories (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parent_id bigint REFERENCES categories(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    name text NOT NULL UNIQUE,
    -- Родитель создаётся раньше потомка. Убывание идентификаторов исключает циклы.
    CHECK (parent_id < id)
);

CREATE TABLE products (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    seller_id bigint NOT NULL REFERENCES sellers(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    category_id bigint NOT NULL REFERENCES categories(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    sku text NOT NULL UNIQUE,
    title text NOT NULL CHECK (btrim(title) <> ''),
    price numeric(12,2) NOT NULL CHECK (price > 0),
    is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE inventory (
    product_id bigint PRIMARY KEY REFERENCES products(id) ON DELETE CASCADE ON UPDATE RESTRICT,
    quantity integer NOT NULL DEFAULT 0 CHECK (quantity >= 0)
);

CREATE TABLE orders (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    buyer_id bigint NOT NULL REFERENCES buyers(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'cancelled'))
);

CREATE TABLE order_items (
    order_id bigint REFERENCES orders(id) ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id bigint REFERENCES products(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(12,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, product_id)
);

CREATE TABLE payments (
    order_id bigint PRIMARY KEY REFERENCES orders(id) ON DELETE CASCADE ON UPDATE RESTRICT,
    amount numeric(14,2) NOT NULL CHECK (amount > 0),
    paid_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE shipments (
    order_id bigint PRIMARY KEY REFERENCES orders(id) ON DELETE CASCADE ON UPDATE RESTRICT,
    tracking_code text NOT NULL UNIQUE,
    shipped_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE reviews (
    buyer_id bigint REFERENCES buyers(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    product_id bigint REFERENCES products(id) ON DELETE CASCADE ON UPDATE RESTRICT,
    score smallint NOT NULL CHECK (score BETWEEN 1 AND 5),
    body text,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (buyer_id, product_id)
);

-- Заказ и его позиции можно вставлять раздельно в одной транзакции.
CREATE FUNCTION check_order_has_items() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, marketplace AS $$
DECLARE
    checked_order bigint;
BEGIN
    IF TG_TABLE_NAME = 'orders' THEN
        checked_order := NEW.id;
    ELSE
        checked_order := OLD.order_id;
    END IF;

    -- Обновление строки заказа сериализует конкурирующие удаления его позиций.
    UPDATE orders SET status = status WHERE id = checked_order;
    IF FOUND AND NOT EXISTS (SELECT 1 FROM order_items WHERE order_id = checked_order) THEN
        RAISE EXCEPTION 'Заказ % должен содержать хотя бы одну позицию', checked_order
            USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER order_requires_items
AFTER INSERT ON orders DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION check_order_has_items();

CREATE CONSTRAINT TRIGGER order_keeps_items
AFTER DELETE OR UPDATE OF order_id ON order_items DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION check_order_has_items();


-- Источник: lab_03/views.sql
SET search_path = marketplace, pg_catalog;

CREATE OR REPLACE VIEW category_catalog AS
SELECT c.id AS category_id, c.name AS category,
       count(p.id) AS product_count, round(avg(p.price), 2) AS average_price
FROM categories c LEFT JOIN products p ON p.category_id = c.id
GROUP BY c.id, c.name;

-- Выручка определяется по оплаченным заказам и исторической цене позиции.
CREATE OR REPLACE VIEW paid_sales AS
SELECT o.id AS order_id, o.created_at, p.seller_id, p.category_id,
       oi.product_id, oi.quantity, oi.quantity * oi.unit_price AS revenue
FROM orders o JOIN order_items oi ON oi.order_id = o.id
JOIN products p ON p.id = oi.product_id
WHERE o.status = 'paid';

CREATE OR REPLACE VIEW seller_revenue AS
SELECT s.id AS seller_id, s.name AS seller, count(DISTINCT ps.order_id) AS order_count,
       coalesce(sum(ps.revenue), 0) AS revenue
FROM sellers s LEFT JOIN paid_sales ps ON ps.seller_id = s.id
GROUP BY s.id, s.name;

-- Источник: lab_05/logic.sql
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

-- Источник: lab_06/attributes.sql
SET search_path = marketplace, pg_catalog;
ALTER TABLE products ADD COLUMN IF NOT EXISTS attributes jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(attributes) = 'object');

-- Источник: lab_06/indexes.sql
SET search_path = marketplace, pg_catalog;
CREATE INDEX IF NOT EXISTS products_category_price_idx ON products (category_id, price DESC, id);
CREATE INDEX IF NOT EXISTS orders_buyer_date_idx ON orders (buyer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS products_attributes_idx ON products USING gin (attributes jsonb_path_ops);

COMMIT;
