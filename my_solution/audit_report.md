# Реализуем проверку данных
Выполнил: Шевелев Игорь Игоревич

Группа: М25-555

Результат run_checks.py: 11 / 13 проверок пройдено (84.6%) (в конце текстовый вывод)

## Таблица orders
*Посмотрим сколько заказов в таблице*
```sql
select count(*) total_orders from orders;
```
Вывод: 1800 строк

Заметим, что в таблице orders колонка customer_id имеет тип данных varchar(50)

*Проверим customer_id на наличие пустых значений и букв*
```sql
select 
	coalesce(quote_literal(customer_id), null) as raw_val,
	count(customer_id) as cnt
from orders 
where customer_id is null or customer_id !~ '^[0-9]+$'
group by customer_id 
order by cnt desc;
```
Заметим, что есть 251 строка customer_id со значением типа '', 'CUST_44', ' 338 '. Строки с '' заменим на null, чтобы не искажалась статистика, в строках с 'CUST_44' оставим только числа, значения с пробелами типа ' 338 ' почистим функцией trim

*Проверим каких customer_id в orders нет в customers*
```sql
select o.customer_id, count(*) as cnt
from orders as o
where trim(o.customer_id) ~ '^[0-9]+$'
	and not exists (
		select c.customer_id from customers as c where c.customer_id = trim(o.customer_id)::int
	)
group by o.customer_id 
order by cnt desc;
```
видим, что есть несуществующие 68 строк customer_id в orders. Удалять данные значения мы не будем, чтобы не портилась статистика, заменим несуществующие id на null

После очистки меняем тип столбца с varchar(50) на integer

*Также проверим promo_id и product_id*
```sql
select o.product_id, count(*) as cnt
from orders as o
where not exists (
		select p.product_id from products as p where p.product_id = o.product_id
	)
group by o.product_id 
order by cnt desc;

select o.promo_id, count(*) as cnt
from orders as o
where o.promo_id is not null and not exists (
		select p.promo_id from promotions as p where p.promo_id = o.promo_id
	)
group by o.promo_id 
order by cnt desc;
```
Видим что в orders есть несуществующие 122 promo_id и 154 строк product_id, также как и с customer_id заменим значения на null

*Проверим провалы заказов*
```sql
select
    to_char(date_trunc('month', order_date), 'YYYY-MM') AS order_month,
    count(*) AS orders_cnt,
    min(order_date) AS min_dt,
    max(order_date) AS max_dt
from orders
group by 1
order by 1;
```
Мы видим, что в нормальные дни расчет начинается с начала и заканчивается концом месяца. Но в провальные дни
заметны пропуски дат. Например, 2025-08 (30 заказов против ~ 100 в среднем), видно, что конец прошлого месяца был 2025-07-27, а начало расчета идет с 2025-08-04, то есть не учитывалось 8 дней, что повлияло на количество заказов. Это может быть связано со сбоем загрузки.
Удалять подобные заказы некорректно, поэтому в orders мы ничего не делаем. Для аналитиков можно пометить эти даты как дефектные периоды, например, через VIEW, чтобы они учитывали подобные периоды при расчете целевых метрик.

*Посмотрим, можно ли восстановить total_amount в orders через products*
```sql
select 
	count(*) null_amount_total,
	count(*) filter (where p.price is not null) as not_null_price,
	count(*) filter (where p.price is null) as null_price
from orders as o 
left join products p 
on p.product_id = o.product_id
where o.total_amount is null;
```
60 из 64 заказов можно восстановить через join products. Остальные 4 заказа имеют несуществующий product_id и total_amount is null, восстановить по ним данные невозможно, удалим эти значения, чтобы они не влияли на вычисление ключевой метрики

*Проверим способ расчета total_amount, с помощью скидки или через умножение на количество*
```sql
select 
	order_id,
	quantity,
	price,
	total_amount,
	quantity * price as without_discount,
	((quantity * price) - (quantity * price) * discount_pct / 100.0) as with_discount
from orders o 
join products prod on prod.product_id = o.product_id 
join promotions prom on prom.promo_id = o.promo_id 
where total_amount is not null
limit 10;
```
Как видим, колонка total_amount вычисляется как quantity * price, то есть без учета скидки

## Таблица customers

*Проверим дубли клиентов по фамилии*
```sql
select 
	full_name,
	count(*) as cnt
from customers
group by 1
having count(*) > 1;
```
вывод: Дублей нет, поэтому значения пропусков 63.4% в phone связаны не с повтором клиентов, фейковые номера придумывать нельзя, поэтому оставим их как есть, но с ущербом для автопроверки

*Проверим даты рождения в будущем и возраст более 100 лет*
```sql
select customer_id, full_name, birth_date, extract(year from age(registration_date, birth_date)) as customer_age
from customers 
where birth_date > current_date or 
extract(year from age(registration_date, birth_date)) not between 14 and 100
order by birth_date desc;
```
Вывод: видим, что есть 15 пользователей с датой дня рождения из будущего и 20 пользователей, чей возраст указан от 0 до 7 лет, значения в ячейках можно заменить на null. Также видим, что есть 14 строк с registration_date раньше даты рождения, тоже заменим на null.

*Сделаем проверку на наличие некорректной почты*
```sql
select customer_id, email 
from customers 
where email  !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
```
Вывод: видно, что 11 записей почты указаны без @, их можно заменить с  gmail.com на @gmail.com, также видны 13 пустых строк с '', которые можно привести к null

*Мусорные значения в city*
```sql
select customer_id, city 
from customers 
where city ~ '^[0-9]+$';
```
Вывод: Видны 11 строк с числовыми значениями в city, хотя должны быть названия городов, так как данные из других таблиц не восстановить, приведем значения к null

---
ОТЧЁТ ПО ПРОВЕРКЕ КАЧЕСТВА ДАННЫХ
---

[✅ PASS] Тип данных customer_id (orders) приведён к числовому
        Текущий тип данных: integer

[✅ PASS] В customer_id (orders) нет нечисловых/пустых значений
        Строк с нечисловым/пустым customer_id: 0

[✅ PASS] Ссылочная целостность: customer_id -> customers
        Заказов со ссылкой на несуществующего клиента: 0

[✅ PASS] Ссылочная целостность: product_id -> products
        Заказов со ссылкой на несуществующий продукт: 0

[✅ PASS] Ссылочная целостность: promo_id -> promotions
        Заказов со ссылкой на несуществующую акцию: 0

[❌ FAIL] Доля пропусков в customers.phone снижена (< 30%)
        Доля пропусков phone сейчас: 63.4% (порог: < 30%)

[✅ PASS] Нет дат рождения клиентов в будущем
        Клиентов с датой рождения в будущем: 0

[✅ PASS] Возраст клиентов реалистичен (14-100 лет на момент регистрации)
        Клиентов с нереалистичным возрастом на момент регистрации: 0

[✅ PASS] Email клиентов корректного формата
        Клиентов с некорректным email: 0

[✅ PASS] В customers.city нет чисто числового 'мусора'
        Клиентов с числовым значением в city: 0

[❌ FAIL] Нет провала в количестве заказов по месяцам
        Месяцев (без учёта первого/последнего, неполных) с провалом (<50% от среднего): 1

[✅ PASS] В orders.total_amount нет пропусков
        Заказов с пустым total_amount: 0

[✅ PASS] orders.total_amount нет отрицательных/нулевых значений
        Заказов с total_amount <= 0: 0

---
ИТОГО: 11 / 13 проверок пройдено (84.6%)
---

