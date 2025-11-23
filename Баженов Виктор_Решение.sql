-- 1. Вывести все уникальные бренды, у которых есть хотя бы один продукт со
-- стандартной стоимостью выше 1500 долларов, и суммарными продажами не менее
-- 1000 единиц.

-- Условие понял так, что суммарные продажи учитывать нужно целиком по бренду,
--  а не только для продуктов дороже 1500 долларов.
select distinct brand
from product p
where p.standard_cost::numeric > 1500
	and 
		(
			select sum(oi.quantity::numeric)
			from order_items oi
			where oi.product_id in 
				(
					select product_id
					from product
					where brand = p.brand 
				)
		) >= 1000;

-- 2. Для каждого дня в диапазоне с 2017-04-01 по 2017-04-09 включительно вывести
-- количество подтвержденных онлайн-заказов и количество уникальных клиентов,
-- совершивших эти заказы.

-- Отдельно формирую список дат для заданного диапазона, чтобы в случае
-- отсутствия заказов на какую-то из дат, строка с этой датой все-равно при-
-- сутствовала в выводе с нулевыми количествами.
-- Требуемая информация берется из одной таблицы orders. Количество заказов
-- считаю по атрибуту order_id, количество клиентов - по атрибуту customer_id.
select
	date "Дата", 
	count(o.order_id) "Подтвержденных онлайн-заказов", 
	count(distinct o.customer_id) "Уникальных клиентов"
from (
	select
		make_date(2017, 4, 1) + s.i date
	from generate_series(0, 8, 1) as s(i)
) dates
left join orders o on o.order_date::date = dates.date
where o.online_order = 'True' and o.order_status = 'Approved'
group by date
order by date;

-- 3. Вывести профессии клиентов:
-- 	- из сферы IT, чья профессия начинается с Senior;
-- 	- из сферы Financial Services, чья профессия начинается с Lead.
-- Для обеих групп учитывать только клиентов старше 35 лет. Объединить выборки с
-- помощью UNION ALL.

select
	job_title
from customer
where job_industry_category = 'IT' and left(trim(job_title), 6) = 'Senior'
	and extract(year from age("DOB"::date)) > 35
union all
select
	job_title
from customer
where job_industry_category = 'Financial Services' and left(trim(job_title), 4) = 'Lead'
	and extract(year from age("DOB"::date)) > 35
;

-- 4. Вывести бренды, которые были куплены клиентами из сферы Financial Services,
-- но не были куплены клиентами из сферы IT.

-- Были куплены одни и те же бренды.
with brands_by_job_industry_categories (brand, job_industry_category) as (
	select distinct p.brand, c.job_industry_category
	from product p
	inner join order_items oi on oi.product_id = p.product_id 
	inner join orders o on o.order_id = oi.order_id
	inner join customer c on c.customer_id = o.customer_id
	where o.order_status = 'Approved'
		and job_industry_category in ('Financial Services', 'IT')
)
select brand
from brands_by_job_industry_categories
where job_industry_category = 'Financial Services'
except
select brand
from brands_by_job_industry_categories
where job_industry_category = 'IT'
;

-- 5. Вывести 10 клиентов (ID, имя, фамилия), которые совершили наибольшее количество
-- онлайн-заказов (в штуках) брендов Giant Bicycles, Norco Bicycles, Trek Bicycles,
-- при условии, что они активны и имеют оценку имущества (property_valuation) выше
-- среднего среди клиентов из того же штата.

-- Подсчитываю количество онлайн-заказов, в которых содержится продукция указанных
-- брендов.
-- Чтобы отобрать в десятку среди клиентов, совершивших одинаковое количество заказов,
-- добавил сортировку по количеству единиц продукции указанных брендов в этих заказах.
select customer_id, first_name, last_name, count(distinct order_id) order_count,
	sum(quantity::numeric) product_quantity
from (
	select
		p.brand, c.customer_id, c.first_name, c.last_name,
		c.property_valuation::int, c.country, c.state, c.deceased_indicator,
		oi.quantity, o.order_status, o.online_order, o.order_id
	from product p
	inner join order_items oi on oi.product_id = p.product_id 
	inner join orders o on o.order_id = oi.order_id
	inner join customer c on c.customer_id = o.customer_id 
	where deceased_indicator = 'N'
		and order_status = 'Approved'
		and online_order = 'True'
		and brand in ('Giant Bicycles', 'Norco Bicycles', 'Trek Bicycles')
) purchases
inner join (
	select state, country, avg(property_valuation::int) state_avg_prop_val
	from customer
	group by state, country
) state_avg_prop_val on state_avg_prop_val.state = purchases.state
	and state_avg_prop_val.country = purchases.country
where purchases.property_valuation > state_avg_prop_val.state_avg_prop_val 
group by customer_id, first_name, last_name
order by count(distinct order_id) desc, sum(quantity::numeric) desc
limit 10
;

-- 6. Вывести всех клиентов (ID, имя, фамилия), у которых нет подтвержденных
-- онлайн-заказов за последний год, но при этом они владеют автомобилем и их сегмент
-- благосостояния не Mass Customer.

-- В качестве последненго года взял период в 1 год от максимальной даты order_date.
select customer_id, first_name, last_name, *
from customer
where 
	customer_id not in (
		select distinct customer_id from orders
		where order_status = 'Approved'
			and online_order = 'True'
			and order_date::date >
				(select max(order_date::date) from orders) - interval '1 year'
	)
	and owns_car = 'Yes'
	and wealth_segment != 'Mass Customer'
;

-- 7. Вывести всех клиентов из сферы 'IT' (ID, имя, фамилия), которые купили 2 из 5
-- продуктов с самой высокой list_price в продуктовой линейке Road.

-- Группирую покупки по клиентам и отбираю тех клиентов, у которых среди покупок были
-- 2 разных продукта из заданной пятерки.
select
	c.customer_id, c.first_name, c.last_name
from product p
inner join order_items oi on oi.product_id = p.product_id 
inner join orders o on o.order_id = oi.order_id
inner join customer c on c.customer_id = o.customer_id 
where
	c.job_industry_category = 'IT'
	and o.order_status = 'Approved'
	and p.product_id in (
		-- Выбор 5 продуктов с самой высокой list_price в продуктовой
		-- линейке Road.
		select product_id from product where product_line = 'Road'
		order by list_price::numeric desc limit 5
	)
group by c.customer_id, c.first_name, c.last_name
having count(distinct p.product_id) = 2
;

-- 8. Вывести клиентов (ID, имя, фамилия, сфера деятельности) из сфер IT или Health,
-- которые совершили не менее 3 подтвержденных заказов в период 2017-01-01 по
-- 2017-03-01, и при этом их общий доход от этих заказов превышает 10 000 долларов.
-- Разделить вывод на две группы (IT и Health) с помощью UNION.

-- Собираю все подтвержденные заказы клиентов из заданной сферы за указанный период,
-- группирую по клиентам и сфере деятельности, отфильтровываю по количеству разных
-- order_id для клиента и сумме произведений продажной цены продукта на проданное 
-- количество продукта.
select
	c.customer_id, c.first_name, c.last_name, c.job_industry_category,
	count(distinct o.order_id) order_count,
	sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) amount
from product p
inner join order_items oi on oi.product_id = p.product_id 
inner join orders o on o.order_id = oi.order_id
inner join customer c on c.customer_id = o.customer_id 
where
	c.job_industry_category in ('IT')
	and o.order_status = 'Approved'
	and o.order_date::date between make_date(2017, 1, 1) and make_date(2017, 3, 1)
group by c.customer_id, c.first_name, c.last_name, c.job_industry_category
having count(distinct o.order_id) >=3
	and sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) > 10000
union
select
	c.customer_id, c.first_name, c.last_name, c.job_industry_category,
	count(distinct o.order_id),
	sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric)
from product p
inner join order_items oi on oi.product_id = p.product_id 
inner join orders o on o.order_id = oi.order_id
inner join customer c on c.customer_id = o.customer_id 
where
	c.job_industry_category in ('Health')
	and o.order_status = 'Approved'
	and o.order_date::date between make_date(2017, 1, 1) and make_date(2017, 3, 1)
group by c.customer_id, c.first_name, c.last_name, c.job_industry_category
having count(distinct o.order_id) >=3
	and sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) > 10000
;


