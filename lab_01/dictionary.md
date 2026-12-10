# Словарь данных

Имена относятся к схеме `marketplace`. PK — первичный ключ, FK — внешний ключ, UQ — уникальное значение. Столбцы обязательны, кроме явно отмеченных. Суррогатные `id` имеют тип `bigint` и генерируются через `GENERATED ALWAYS AS IDENTITY`.

| Таблица | Столбец | Тип и ограничения | Назначение |
| --- | --- | --- | --- |
| `buyers` | `id` | bigint, PK, identity | Идентификатор покупателя |
| | `name` | text, NOT NULL, непустое | Имя покупателя |
| | `email` | text, NOT NULL, UQ | Адрес электронной почты |
| `sellers` | `id` | bigint, PK, identity | Идентификатор продавца |
| | `name` | text, NOT NULL, непустое | Имя продавца |
| | `email` | text, NOT NULL, UQ | Адрес электронной почты |
| `categories` | `id` | bigint, PK, identity | Идентификатор категории |
| | `parent_id` | bigint, FK → categories, NULL допустим, меньше id | Родитель категории |
| | `name` | text, NOT NULL, UQ | Название категории |
| `products` | `id` | bigint, PK, identity | Идентификатор товара |
| | `seller_id` | bigint, NOT NULL, FK → sellers | Продавец товара |
| | `category_id` | bigint, NOT NULL, FK → categories | Категория товара |
| | `sku` | text, NOT NULL, UQ | Артикул товара |
| | `title` | text, NOT NULL, непустое | Название товара |
| | `price` | numeric(12,2), NOT NULL, > 0 | Текущая цена |
| | `is_active` | boolean, NOT NULL, DEFAULT true | Признак доступности |
| `inventory` | `product_id` | bigint, PK и FK → products | Товар на складе |
| | `quantity` | integer, NOT NULL, ≥ 0, DEFAULT 0 | Остаток |
| `orders` | `id` | bigint, PK, identity | Идентификатор заказа |
| | `buyer_id` | bigint, NOT NULL, FK → buyers | Покупатель |
| | `created_at` | timestamptz, NOT NULL, DEFAULT now() | Момент оформления |
| | `status` | text, NOT NULL, pending / paid / cancelled, DEFAULT pending | Состояние заказа |
| `order_items` | `order_id` | bigint, часть PK, FK → orders | Заказ |
| | `product_id` | bigint, часть PK, FK → products | Товар в заказе |
| | `quantity` | integer, NOT NULL, > 0 | Заказанное количество |
| | `unit_price` | numeric(12,2), NOT NULL, > 0 | Цена единицы при покупке |
| `payments` | `order_id` | bigint, PK и FK → orders | Оплаченный заказ |
| | `amount` | numeric(14,2), NOT NULL, > 0 | Фактическая сумма платежа |
| | `paid_at` | timestamptz, NOT NULL, DEFAULT now() | Момент оплаты |
| `shipments` | `order_id` | bigint, PK и FK → orders | Отправленный заказ |
| | `tracking_code` | text, NOT NULL, UQ | Номер отправления |
| | `shipped_at` | timestamptz, NOT NULL, DEFAULT now() | Момент отправки |
| `reviews` | `buyer_id` | bigint, часть PK, FK → buyers | Автор отзыва |
| | `product_id` | bigint, часть PK, FK → products | Товар, на который оставлен отзыв |
| | `score` | smallint, NOT NULL, от 1 до 5 | Оценка |
| | `body` | text, NULL допустим | Текст отзыва |
| | `created_at` | timestamptz, NOT NULL, DEFAULT now() | Момент публикации |

## Изменения в итоговой схеме

| Таблица | Столбец | Тип и ограничения | Назначение |
| --- | --- | --- | --- |
| `products` | `rating_count` | integer, NOT NULL, ≥ 0, DEFAULT 0 | Число учтённых отзывов |
| | `rating_total` | bigint, NOT NULL, ≥ 0, DEFAULT 0 | Сумма оценок |
| | `rating` | numeric(3,2), STORED, NULL при отсутствии отзывов | Средняя оценка |
| | `attributes` | jsonb, NOT NULL, объект, DEFAULT {} | Характеристики по категории |
| `price_audit` | `id` | bigint, PK, identity | Номер записи аудита |
| | `product_id` | bigint, NOT NULL, FK → products | Товар |
| | `old_price` | numeric(12,2), NOT NULL, > 0 | Цена до обновления |
| | `new_price` | numeric(12,2), NOT NULL, > 0, отличается от old_price | Цена после обновления |
| | `changed_at` | timestamptz, NOT NULL, DEFAULT clock_timestamp() | Момент изменения |

## Правила связей

- У товара один продавец и одна категория. Артикул уникален. Остаток, платеж и отправление имеют общие ключи с родительскими записями, что ограничивает их число одной записью на родителя.
- Заказ связан с одним покупателем. Товары и заказы образуют связь многие-ко-многим через `order_items`. Отложенная проверка гарантирует как минимум одну позицию к завершению транзакции.
- Покупатель может оставить до одного отзыва на товар. Учебные отзывы генерируются по отгрузкам. Схема допускает отзыв без проверки истории покупки.
- Корневая категория имеет `parent_id IS NULL`. У дочерней категории ID родителя меньше её собственного. Это исключает циклы и задаёт правило создания сверху вниз.
- Позиции, платеж и отправление удаляются каскадно при удалении заказа. Остаток и отзывы удаляются вместе с товаром. Проданный товар и товар с историей аудита защищены ссылками с `RESTRICT`. Для всех внешних ключей явно задано `ON UPDATE RESTRICT`.
- Выручка в отчётах считается по позициям заказов со статусом `paid`. Проверка согласованности статусов, платежей и сумм для учебного набора включена в итоговый сценарий. Интеграции с оплатой, отгрузкой и возвратами в проекте нет.
