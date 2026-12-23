-- =====================================================================
-- РЕШЕНИЕ: исправление качества данных
-- Студент: Шевелев Игорь Игоревич, группа М25-555
-- =====================================================================
--
-- Инструкция:
--   1. Напишите здесь SQL-команды (UPDATE / DELETE / ALTER TABLE и т.д.),
--      которые исправляют найденные проблемы качества данных.
--   2. Каждую логическую группу исправлений сопровождайте комментарием:
--      какую проблему вы нашли и как её исправляете.
--   3. Скрипт должен быть идемпотентным или хотя бы безопасным для
--      однократного запуска на исходной "грязной" БД.
--   4. Перед отправкой проверьте свой результат через checker/run_checks.py
--
-- =====================================================================

BEGIN;

-- TODO: 1. Исправление типа данных customer_id в orders
--исправляем строки с префиксами CUST_
update orders
    set customer_id = regexp_replace(trim(customer_id), '^CUST_', '')
    where customer_id is not null;

--заменяем строки с '' на null
update orders
    set customer_id = null
    where customer_id is not null and customer_id !~ '^[0-9]+$';

--Исправляем тип данных customer_id в orders
alter table orders
    alter column customer_id type integer using customer_id::integer;

-- TODO: 2. Устранение пропусков в customers.phone (или обоснование, почему
--          часть пропусков невозможно/не нужно восстанавливать)

-- Так как дублей клиентов нет и реальные номера телефонов из других таблиц не восстановить, 
-- а придумывать фейковые номера запрещено условием, то будет методологически честно оставить null,
-- пожертвовав автопроверкой

-- TODO: 3. Устранение orphan product_id / promo_id в orders
update orders o
    set product_id = null
    where o.product_id is not null and
    not exists (select p.product_id from products p where p.product_id = o.product_id);

update orders o
    set promo_id = null
    where o.promo_id is not null and
    not exists (select p.promo_id from promotions as p where p.promo_id = o.promo_id);

-- также заменяем несуществующие customer_id в orders на null
update orders o
    set customer_id = null
    where o.customer_id is not null
    and not exists (select c.customer_id from customers c where c.customer_id = o.customer_id);

-- TODO: 4. Исправление логических ошибок в customers
--          (даты рождения в будущем, нереалистичный возраст, невалидные email,
--           "мусорные" значения в city)
--восстановим почту
update customers
    set email = regexp_replace(trim(email), 'gmail\.com$', '@gmail.com')
    where email is not null
    and email !~ '@'
    and email ~ 'gmail\.com$';
update customers
    set email = null
    where email is not null and trim(email) = '';

--Исправим неверные значения с возрастом
update customers
    set birth_date = null
    where birth_date >= current_date
    or (birth_date <= registration_date and (
        age(registration_date, birth_date) < interval '14 years'
        or age(registration_date, birth_date) > interval '100 years'
    ));
--исправляем колонки, где дата регистрации раньше даты рождения
update customers
    set registration_date = null
    where birth_date is not null 
    and registration_date is not null
    and birth_date > registration_date;

--исправляем числовые значения в колонке city
update customers
    set city = null
    where city ~ '^[0-9]+$';
-- TODO: 5. Анализ и решение по проблемному периоду с провалом заказов
--          (опишите в отдельном md-файле, ПОЧЕМУ возник пробел и
--           что вы решили сделать: исключить период из анализа,
--           пометить как "данные отсутствуют", и т.п. — придумывать
--           несуществующие заказы не нужно, если это не обосновано)

-- В 2025-08 зафиксирован провал (30 заказов) из-за сбоя выгрузки; искусственные 
-- заказы не создаём, реальные не удаляем

-- TODO: 6. Устранение пропусков в orders.total_amount
update orders o
    set total_amount = round(o.quantity * p.price, 2)
    from products p 
    where total_amount is null and o.product_id = p.product_id;

delete from orders
where total_amount is null;

COMMIT;
