# Протокол проверки FoodExpress

Сазонов Александр · 11.12.2026 · MacBook · PostgreSQL 17.11 (Homebrew, arm64) · схема `sazonov_food`.

Проверки под `inspector` выполнены после установки из SQL и после восстановления бэкапа.

## Установка

Из корня репозитория под пользователем с правами на создание базы, расширения и роли.

```bash
FOOD_DB="foodexpress_pr2_$(date +%Y%m%d_%H%M%S)"
FOOD_RESTORE="${FOOD_DB}_restore"
createdb "$FOOD_DB" &&
psql -X -v ON_ERROR_STOP=1 -d "$FOOD_DB" -c 'CREATE SCHEMA exts' \
  -c 'CREATE EXTENSION "uuid-ossp" WITH SCHEMA exts' &&
psql -X -1 -v ON_ERROR_STOP=1 -d "$FOOD_DB" -f db/schema/00_install.sql &&
psql -X -U inspector -d "$FOOD_DB"
```

## Структура и права (FOOD-101, FOOD-109)

```sql
\set ON_ERROR_STOP on
SET search_path TO sazonov_food, exts;
SELECT current_user, session_user;
SELECT has_schema_privilege(current_user, 'sazonov_food', 'USAGE') AS usage,
       has_schema_privilege(current_user, 'sazonov_food', 'CREATE') AS "create";
SELECT table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE table_schema = 'sazonov_food' AND grantee = current_user
GROUP BY table_name;
```

В схеме 12 таблиц, 8 типов ENUM и 16 внешних ключей. Оба имени пользователя — `inspector`. Права `USAGE` и `CREATE` на схему есть. На каждой таблице доступны `SELECT`, `INSERT`, `UPDATE` и `DELETE`. Запросы к `information_schema` и `pg_catalog` выполняются. При повторном запуске `grants.sql` пароль уже существующей роли сохранился.

| Проверка заказа | Результат |
|---|---|
| Оформление заказа с позициями одной командой `WITH` и `RETURNING` | Создан заказ без курьера, комментария и времени доставки. При явных `NULL` результат тот же. |
| Заказ без позиций, удаление последней позиции, неверная стоимость | Все три команды отклонены сразу с ошибкой `23514`. |
| Изменение количества и суммы | При количестве 1,5 и цене 1 000 ₽ стоимость блюд составила 1 500 ₽. При последующем изменении цены в меню стоимость заказа сохранилась. |
| Адрес, блюдо и курьер | Чужой адрес и блюдо другого ресторана отклонены. Для статусов «в_доставке» и «доставлен» требуется курьер. Для доставленного заказа нужно время доставки. |
| Несколько попыток оплаты | При ошибке, новой попытке и её успехе статус стал «ошибка», затем «ожидает» и «оплачен». Вторая успешная попытка отклонена. Неверная сумма платежа и ручная смена статуса отклонены. |

## Генерация и очистка (FOOD-102, FOOD-103)

1. В чистой схеме выполнить `CALL insert_test_data(10);`.
2. Выполнить `BEGIN;`, повторить вызов генератора, проверить число строк и выполнить `ROLLBACK;`.
3. В новой транзакции дважды выполнить `CALL erase_test_data();`, после каждого вызова проверить число строк и выполнить `ROLLBACK;`.

```sql
SELECT 'address' AS table_name, count(*) AS n FROM address
UNION ALL SELECT 'client', count(*) FROM client
UNION ALL SELECT 'client_address', count(*) FROM client_address
UNION ALL SELECT 'courier', count(*) FROM courier
UNION ALL SELECT 'courier_pay', count(*) FROM courier_pay
UNION ALL SELECT 'order', count(*) FROM "order"
UNION ALL SELECT 'order_structure', count(*) FROM order_structure
UNION ALL SELECT 'payment', count(*) FROM payment
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'product_category', count(*) FROM product_category
UNION ALL SELECT 'restaurant', count(*) FROM restaurant
UNION ALL SELECT 'review', count(*) FROM review
ORDER BY table_name;
```

| Таблицы | Первый вызов | Повторный вызов | Каждая очистка | После отката |
|---|---:|---:|---:|---:|
| `client`, `courier`, `product_category`, `restaurant` | 10 | 20 | 0 | 10 |
| `client_address` | 40 | 80 | 0 | 40 |
| `address`, `order`, `payment`, `product`, `review` | 50 | 100 | 0 | 50 |
| `order_structure` | 150 | 300 | 0 | 150 |
| `courier_pay` | 60 | 120 | 0 | 60 |

```sql
SELECT status, count(*) FROM "order" GROUP BY status;
SELECT status, count(*) FROM payment GROUP BY status;
SELECT count(*) FROM order_structure JOIN product USING (product_id)
WHERE product.status <> 'доступно';
SELECT count(*) FROM "order" JOIN restaurant USING (restaurant_id)
WHERE restaurant.status <> 'активен';
```

У каждого заказа адрес своего клиента, блюда своего ресторана и назначенный курьер. Оба последних счётчика равны нулю. Комиссия составляет 10% стоимости блюд, итог заказа от 1 000 ₽. Получены 30 успешных, 5 ошибочных и 15 обрабатываемых платежей. Все 30 доставленных заказов оплачены. Суммы платежей равны итогам заказов, отзывы оставлены после доставки.

Доставка занимает 15–90 минут. На сгенерированных данных месяц создания совпадает с месяцем доставки, проверка выплат C.8 дала 0 расхождений. Отдельно проверены вызов с `n = 1`, десять повторных вызовов и запуск после очистки. [Шаблон проверок C и D](https://github.com/NKhashchanov/total_designing_db_2026/blob/main/templates/tests.md).

## Добавление блюда (FOOD-104)

```sql
SELECT product_category_id AS cat, restaurant_id AS rest,
       'Проверочное блюдо ' || exts.uuid_generate_v4()::text AS name
FROM product LIMIT 1 \gset
BEGIN;
CALL add_product(:'name', :'cat', 1200, :'rest', p_rating => 4.5);
SELECT rating FROM product WHERE product_name = :'name' AND restaurant_id = :'rest';
ROLLBACK;
```

Сохранён рейтинг 4,50. При вызове без `p_rating` и с явным `NULL` рейтинг равен `NULL`. Вставки с фотографией и без неё выполнены. При рейтинге 5,5 PostgreSQL вернул ошибку `23514`, при несуществующей категории или ресторане — `23503`.

Цена 0 и 100 000 ₽ допустима. Цены −1 ₽, −0,001 ₽, 100 000,01 ₽ и 8 000 000 ₽ отклонены. Для выплаты допустимы 0 и 500 000 ₽, суммы 500 000,01 ₽ и 1 000 000 ₽ отклонены.

## Рейтинги, статистика и выплаты (FOOD-105–108)

```sql
SELECT * FROM get_statistic();
BEGIN;
CALL courier_salary();
CALL courier_salary();
SELECT year, month, courier_id, amount, coefficient_used FROM courier_pay;
ROLLBACK;
SELECT * FROM how_much_money ORDER BY year_month;
```

| Проверка | Результат |
|---|---|
| `rating_change` | Для оценок 3, 4 и 5 рейтинг равен 4. После удаления оценки 3 — 4,5, после удаления последнего отзыва — `NULL`. При изменении оценки одной цели выполнен один пересчёт, при переносе — по одному для каждой цели. Изменение текста сохраняет рейтинг. |
| `get_statistic` | По одной строке на каждый из 10 ресторанов. Блюда сверены по числу проданных порций, клиенты — по числу доставленных заказов. При равенстве выбирается один из лидеров. У ресторана без доставок сумма и средний чек равны 0, блюдо и логин — `NULL`. |
| `courier_salary` | Для 0 и 150 доставок коэффициент следующего месяца — 0,10, для 151 и 250 — 0,20, для 251 и 500 — 0,30, для 501 — 0,50. Три доставки на границе месяцев учтены в месяце доставки. При комиссии 600 ₽ и ставке 0,20 выплата 120 ₽. Повторный вызов сохранил эту выплату. У уволенного курьера коэффициент сохранился. |
| `how_much_money` | В том же примере чистая прибыль составила 480 ₽. Месяц без заказов вошёл в отчёт с нулевой прибылью. В первом месяце предыдущая комиссия и разница равны `NULL`. |

Запросы H.1–H.3 выполнены после восстановления и генерации 50 заказов. [Запросы из шаблона](https://github.com/NKhashchanov/total_designing_db_2026/blob/main/templates/tests.md#h-оптимизация-get_statistic-br-118).

| План | Что получилось | Время |
|---|---|---:|
| H.1. Два подзапроса | Два `SubPlan`, в каждом чтение `order` с `loops=10` | 0,674 мс |
| H.2. Один `JOIN` | `Hash Left Join`, чтение `order` с `loops=1` | 0,084 мс |
| H.3. `get_statistic()` | `Function Scan`, 10 строк | 3,468 мс |
| H.3. Запрос из тела функции | Одно чтение `order` с `loops=1`. Случайный выбор используется только при равенстве лидеров | 0,378 мс |

## Восстановление (FOOD-110)

Из корня репозитория восстановить бэкап в чистую базу под её владельцем.

```bash
createdb "$FOOD_RESTORE" &&
psql -X -v ON_ERROR_STOP=1 -d "$FOOD_RESTORE" -c 'CREATE SCHEMA exts' \
  -c 'CREATE EXTENSION "uuid-ossp" WITH SCHEMA exts' &&
pg_restore --exit-on-error -d "$FOOD_RESTORE" db/foodexpress_sazonov.backup &&
psql -X -v ON_ERROR_STOP=1 -d "$FOOD_RESTORE" -f db/schema/grants.sql &&
psql -X -U inspector -d "$FOOD_RESTORE"
```

В бэкапе только определения схемы `sazonov_food`. Объекты восстановлены без ошибок, их владелец — `pg_database_owner`. После входа под `inspector` в 12 таблицах было по 0 строк. Вызов `CALL insert_test_data(10);` добавил те же количества, что и при установке из SQL. Запрос `SELECT * FROM get_statistic();` вернул 10 строк.

SHA-256 файла `foodexpress_sazonov.backup` — `a0bb35a4116e62f228ad9c721092d39e0b7f2bce58cdf92e259d98cec3e8c5bd`.
