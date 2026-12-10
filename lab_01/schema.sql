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

COMMIT;
