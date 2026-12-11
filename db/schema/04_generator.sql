CREATE PROCEDURE sazonov_food.insert_test_data(value integer) AS $$
DECLARE
    v_clients uuid[] := ARRAY[]::uuid[];
    v_couriers uuid[] := ARRAY[]::uuid[];
    v_categories uuid[] := ARRAY[]::uuid[];
    v_restaurants uuid[] := ARRAY[]::uuid[];
    v_addresses uuid[] := ARRAY[]::uuid[];
    v_products uuid[] := ARRAY[]::uuid[];
    v_prices numeric[] := ARRAY[]::numeric[];
    v_id uuid;
    v_order_id uuid;
    v_courier_id uuid;
    v_entity_id uuid;
    v_token text;
    v_phone varchar(20);
    v_restaurant_statuses sazonov_food.restaurant_status[] := enum_range(NULL::sazonov_food.restaurant_status);
    v_courier_statuses sazonov_food.courier_status[] := enum_range(NULL::sazonov_food.courier_status);
    v_product_statuses sazonov_food.product_status[] := enum_range(NULL::sazonov_food.product_status);
    v_order_statuses sazonov_food.order_status[] := enum_range(NULL::sazonov_food.order_status);
    v_pay_statuses sazonov_food.payment_status[] := enum_range(NULL::sazonov_food.payment_status);
    v_payment_types sazonov_food.payment_type[] := enum_range(NULL::sazonov_food.payment_type);
    v_review_types sazonov_food.review_entity_type[] := enum_range(NULL::sazonov_food.review_entity_type);
    v_status sazonov_food.order_status;
    v_review_type sazonov_food.review_entity_type;
    v_first_month timestamp := date_trunc('month', localtimestamp) - interval '5 months';
    v_order_time timestamp;
    v_delivery_time timestamp;
    v_review_time timestamp;
    v_month timestamp;
    v_month_end timestamp;
    v_duration interval;
    v_client_no integer;
    v_product_no integer;
    v_position_count integer;
    v_quantities numeric[];
    v_amount numeric;
    v_commission numeric;
    v_price numeric;
    v_coefficient numeric := 0.10;
    v_last_courier uuid;
    v_pay record;
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'Количество наборов должно быть положительным';
    END IF;

    FOR i IN 1..value LOOP
        v_id := exts.uuid_generate_v4();
        v_token := translate(replace(v_id::text, '-', ''), '0123456789abcdef', 'абвгдежзийклмноп');
        LOOP
            v_phone := '+7' || (floor(random() * 9000000000) + 1000000000)::bigint::text;
            EXIT WHEN NOT EXISTS (SELECT 1 FROM sazonov_food.client WHERE phone_number = v_phone);
        END LOOP;
        INSERT INTO sazonov_food.client (client_id, login, password, phone_number)
        VALUES (v_id, 'клиент_' || v_token, md5(random()::text), v_phone);
        v_clients := array_append(v_clients, v_id);

        INSERT INTO sazonov_food.courier (
            last_name, first_name, patronymic, phone_number, status, hire_date, dismissal_date
        ) VALUES (
            (ARRAY['Иванов', 'Петров', 'Смирнов'])[1 + (i - 1) % 3],
            (ARRAY['Иван', 'Пётр', 'Александр'])[1 + (i - 1) % 3],
            (ARRAY['Иванович', 'Петрович', 'Александрович'])[1 + (i - 1) % 3],
            '+7' || (floor(random() * 9000000000) + 1000000000)::bigint::text,
            CASE WHEN i % 5 = 0 THEN v_courier_statuses[4]
                 ELSE v_courier_statuses[1 + (i - 1) % 3] END,
            v_first_month::date,
            CASE WHEN i % 5 = 0 THEN (v_first_month + interval '1 month' - interval '1 day')::date END
        ) RETURNING courier_id INTO v_id;
        v_couriers := array_append(v_couriers, v_id);

        INSERT INTO sazonov_food.product_category (product_category_name)
        VALUES ('Категория ' || v_token)
        RETURNING product_category_id INTO v_id;
        v_categories := array_append(v_categories, v_id);

        INSERT INTO sazonov_food.address (street, house_number)
        VALUES ('Улица ' || v_token, (1 + floor(random() * 99))::integer::text)
        RETURNING address_id INTO v_id;
        INSERT INTO sazonov_food.restaurant (
            restaurant_name, address_id, description, work_start, work_end,
            inn, ogrn, settlement_account, status
        ) VALUES (
            'Ресторан ' || v_token, v_id, 'Ресторан доставки', '09:00', '23:00',
            (1000000000 + floor(random() * 9000000000))::bigint::text,
            (1000000000000 + floor(random() * 9000000000000))::bigint::text,
            '40702' || lpad((floor(random() * 1000000000000000))::bigint::text, 15, '0'),
            v_restaurant_statuses[1]
        ) RETURNING restaurant_id INTO v_id;
        v_restaurants := array_append(v_restaurants, v_id);

        FOR j IN 1..4 LOOP
            INSERT INTO sazonov_food.address (street, house_number, apartment_office)
            VALUES ('Улица ' || v_token, j::text, j::text)
            RETURNING address_id INTO v_id;
            INSERT INTO sazonov_food.client_address (client_id, address_id)
            VALUES (v_clients[i], v_id);
            v_addresses := array_append(v_addresses, v_id);
        END LOOP;
    END LOOP;

    FOR i IN 1..value LOOP
        FOR j IN 1..5 LOOP
            v_price := 1000 + floor(random() * 1501)::integer;
            INSERT INTO sazonov_food.product (
                product_name, product_category_id, price, restaurant_id,
                photo_url, status, description
            ) VALUES (
                'Блюдо ' || (ARRAY['первое', 'второе', 'третье', 'четвёртое', 'пятое'])[j],
                v_categories[1 + (i + j - 2) % value], v_price, v_restaurants[i],
                CASE WHEN j % 2 = 1 THEN 'https://cdn.foodexpress.ru/img/' || md5(random()::text) || '.jpg' END,
                v_product_statuses[1], 'Описание блюда'
            ) RETURNING product_id INTO v_id;
            v_products := array_append(v_products, v_id);
            v_prices := array_append(v_prices, v_price);
        END LOOP;
    END LOOP;

    FOR i IN 1..value LOOP
        FOR j IN 1..5 LOOP
            v_client_no := 1 + (i + j - 2) % value;
            v_position_count := j;
            v_amount := 0;
            v_quantities := ARRAY[]::numeric[];
            FOR k IN 1..v_position_count LOOP
                v_product_no := (i - 1) * 5 + 1 + (j + k - 2) % 5;
                v_quantities := array_append(v_quantities, CASE WHEN k = 2 THEN 0.5 ELSE 1 + (j - 1) % 3 END);
                v_amount := v_amount + v_prices[v_product_no] * v_quantities[k];
            END LOOP;
            v_commission := round(v_amount * 0.10, 2);

            v_month := v_first_month + ((i + j - 2) % 6) * interval '1 month';
            v_month_end := least(v_month + interval '1 month', localtimestamp);
            IF v_month_end - v_month < interval '91 minutes' THEN
                v_month := v_month - interval '1 month';
                v_month_end := v_month + interval '1 month';
            END IF;
            v_duration := (15 + floor(random() * 76)) * interval '1 minute';
            v_order_time := v_month + random() * (v_month_end - v_month - interval '91 minutes');
            v_delivery_time := NULL;
            v_courier_id := v_couriers[i];
            IF i % 5 = 0 AND v_month <> v_first_month THEN
                v_courier_id := v_couriers[1];
            END IF;
            IF j <= 3 THEN
                v_status := v_order_statuses[4];
                v_delivery_time := v_order_time + v_duration;
            ELSIF j = 4 THEN
                v_status := v_order_statuses[1 + (i - 1) % 2];
            ELSE
                v_status := v_order_statuses[CASE WHEN i % 2 = 0 THEN 5 ELSE 3 END];
            END IF;

            v_order_id := exts.uuid_generate_v4();
            WITH new_order AS (
                INSERT INTO sazonov_food."order" (
                    order_id, courier_id, client_id, address_id, restaurant_id,
                    order_timestamp, delivery_timestamp, order_amount, commission,
                    total_amount, status, description
                ) VALUES (
                    v_order_id, v_courier_id, v_clients[v_client_no],
                    v_addresses[(v_client_no - 1) * 4 + 1 + (j - 1) % 4], v_restaurants[i],
                    v_order_time, v_delivery_time, v_amount, v_commission,
                    v_amount + v_commission, v_status, 'Заказ'
                ) RETURNING order_id
            )
            INSERT INTO sazonov_food.order_structure (order_id, product_id, quantity)
            SELECT o.order_id, v_products[(i - 1) * 5 + 1 + (j + k - 2) % 5], v_quantities[k]
            FROM new_order o CROSS JOIN generate_series(1, v_position_count) AS k;

            INSERT INTO sazonov_food.payment (
                order_id, payment_type, amount, transaction_id, transaction_timestamp, status
            ) VALUES (
                v_order_id, v_payment_types[1 + (j - 1) % 3], v_amount + v_commission,
                exts.uuid_generate_v4()::text, v_order_time,
                CASE WHEN j <= 3 THEN v_pay_statuses[1]
                     WHEN v_status = 'отменён' THEN v_pay_statuses[2] ELSE v_pay_statuses[3] END
            );

            IF j <= 3 THEN
                v_review_time := v_delivery_time + interval '1 minute';
                FOR k IN 1..(CASE WHEN j <= 2 THEN 2 ELSE 1 END) LOOP
                    IF k = 1 THEN
                        v_review_type := v_review_types[CASE WHEN j = 2 THEN 2 ELSE 3 END];
                        v_entity_id := CASE WHEN j = 2 THEN v_restaurants[i] ELSE v_order_id END;
                    ELSE
                        v_review_type := v_review_types[1];
                        v_entity_id := v_products[(i - 1) * 5 + j];
                    END IF;
                    INSERT INTO sazonov_food.review (
                        client_id, review_timestamp, entity_id, entity_type, order_id, description, rating
                    ) VALUES (
                        v_clients[v_client_no], v_review_time, v_entity_id, v_review_type,
                        v_order_id, 'Отзыв', 1 + floor(random() * 5)::integer
                    );
                END LOOP;
            END IF;
        END LOOP;
    END LOOP;

    FOR v_pay IN
        WITH delivered AS (
            SELECT courier_id, date_trunc('month', delivery_timestamp) AS month_start,
                   count(*) AS deliveries, sum(commission) AS commission
            FROM sazonov_food."order"
            WHERE status = 'доставлен' AND courier_id = ANY(v_couriers)
            GROUP BY courier_id, date_trunc('month', delivery_timestamp)
        )
        SELECT c.courier_id, c.status, c.dismissal_date, m.month_start,
               coalesce(d.deliveries, 0) AS deliveries, coalesce(d.commission, 0) AS commission
        FROM sazonov_food.courier c
        CROSS JOIN generate_series(v_first_month, date_trunc('month', localtimestamp), interval '1 month') AS m(month_start)
        LEFT JOIN delivered d ON d.courier_id = c.courier_id AND d.month_start = m.month_start
        WHERE c.courier_id = ANY(v_couriers)
        ORDER BY c.courier_id, m.month_start
    LOOP
        IF v_last_courier IS DISTINCT FROM v_pay.courier_id THEN
            v_coefficient := 0.10;
            v_last_courier := v_pay.courier_id;
        END IF;
        INSERT INTO sazonov_food.courier_pay (year, month, courier_id, amount, coefficient_used)
        VALUES (extract(year FROM v_pay.month_start)::integer,
                extract(month FROM v_pay.month_start)::integer,
                v_pay.courier_id, round(v_pay.commission * v_coefficient, 2), v_coefficient);
        IF v_pay.dismissal_date IS NULL OR v_pay.month_start < date_trunc('month', v_pay.dismissal_date::timestamp) THEN
            v_coefficient := CASE WHEN v_pay.deliveries <= 150 THEN 0.10
                                  WHEN v_pay.deliveries <= 250 THEN 0.20
                                  WHEN v_pay.deliveries <= 500 THEN 0.30
                                  ELSE 0.50 END;
        END IF;
        IF v_pay.status <> 'уволен' AND v_pay.month_start = date_trunc('month', localtimestamp) THEN
            UPDATE sazonov_food.courier SET coefficient = v_coefficient WHERE courier_id = v_pay.courier_id;
        END IF;
    END LOOP;
END;
$$ LANGUAGE plpgsql;

CREATE PROCEDURE sazonov_food.erase_test_data() AS $$
BEGIN
    DELETE FROM sazonov_food.review;
    DELETE FROM sazonov_food.payment;
    DELETE FROM sazonov_food.courier_pay;
    WITH removed_orders AS (
        DELETE FROM sazonov_food."order" RETURNING order_id
    )
    DELETE FROM sazonov_food.order_structure
    WHERE order_id IN (SELECT order_id FROM removed_orders);
    DELETE FROM sazonov_food.product;
    DELETE FROM sazonov_food.product_category;
    DELETE FROM sazonov_food.client_address;
    DELETE FROM sazonov_food.restaurant;
    DELETE FROM sazonov_food.courier;
    DELETE FROM sazonov_food.client;
    DELETE FROM sazonov_food.address;
END;
$$ LANGUAGE plpgsql;
