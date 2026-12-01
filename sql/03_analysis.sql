-- =====================================================================
-- STEP 3 - ANALYSIS: 31 queries on analytics.fact_sales (PostgreSQL)
-- One row of fact_sales = one item sold.
-- "Revenue" everywhere = SUM(item_revenue) = product price + freight.
-- Trend queries use Jan-2017 to Aug-2018 only: the months before and after
-- have very few orders on Olist and would distort growth rates.
-- Each query starts with a "-- Qnn:" line; 04_run_analysis.py relies on that.
-- =====================================================================


-- ======================= A. DATA CHECKS ==============================

-- Q01: Dataset overview
SELECT COUNT(*)                            AS items_sold,
       COUNT(DISTINCT order_id)            AS orders,
       COUNT(DISTINCT customer_unique_id)  AS customers,
       COUNT(DISTINCT category)            AS categories,
       MIN(purchase_date)                  AS first_day,
       MAX(purchase_date)                  AS last_day,
       ROUND(SUM(item_revenue), 0)         AS total_revenue
FROM analytics.fact_sales;

-- Q02: Null check on key columns
SELECT COUNT(*) FILTER (WHERE delivered_ts IS NULL)  AS no_delivery_date,
       COUNT(*) FILTER (WHERE review_score IS NULL)  AS no_review,
       COUNT(*) FILTER (WHERE payment_type IS NULL)  AS no_payment_type,
       COUNT(*) FILTER (WHERE category = 'unknown')  AS unknown_category
FROM analytics.fact_sales;

-- Q03: Orders by status
SELECT order_status,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(100.0 * COUNT(DISTINCT order_id) / SUM(COUNT(DISTINCT order_id)) OVER (), 2) AS pct_orders
FROM analytics.fact_sales
GROUP BY order_status
ORDER BY orders DESC;


-- ======================= B. SALES TRENDS ==============================

-- Q04: Monthly revenue, orders and items
SELECT purchase_month,
       COUNT(DISTINCT order_id)  AS orders,
       COUNT(*)                  AS items,
       ROUND(SUM(item_revenue), 0) AS revenue
FROM analytics.fact_sales
GROUP BY purchase_month
ORDER BY purchase_month;

-- Q05: Month-on-month revenue growth (CTE + LAG window function)
WITH monthly AS (
    SELECT purchase_month, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY purchase_month
)
SELECT purchase_month,
       ROUND(revenue, 0) AS revenue,
       ROUND(LAG(revenue) OVER (ORDER BY purchase_month), 0) AS prev_month_revenue,
       ROUND(100.0 * (revenue - LAG(revenue) OVER (ORDER BY purchase_month))
             / NULLIF(LAG(revenue) OVER (ORDER BY purchase_month), 0), 1) AS mom_growth_pct
FROM monthly
ORDER BY purchase_month;

-- Q06: Cumulative (running total) revenue
WITH monthly AS (
    SELECT purchase_month, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY purchase_month
)
SELECT purchase_month,
       ROUND(revenue, 0) AS revenue,
       ROUND(SUM(revenue) OVER (ORDER BY purchase_month
                                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW), 0) AS running_total
FROM monthly
ORDER BY purchase_month;

-- Q07: 3-month moving average of revenue
WITH monthly AS (
    SELECT purchase_month, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY purchase_month
)
SELECT purchase_month,
       ROUND(revenue, 0) AS revenue,
       ROUND(AVG(revenue) OVER (ORDER BY purchase_month
                                ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS moving_avg_3m
FROM monthly
ORDER BY purchase_month;

-- Q08: Year-on-year growth for the same month (2018 vs 2017)
WITH monthly AS (
    SELECT EXTRACT(YEAR FROM purchase_month)::int  AS yr,
           EXTRACT(MONTH FROM purchase_month)::int AS mon,
           SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY 1, 2
)
SELECT mon,
       ROUND(SUM(revenue) FILTER (WHERE yr = 2017), 0) AS rev_2017,
       ROUND(SUM(revenue) FILTER (WHERE yr = 2018), 0) AS rev_2018,
       ROUND(100.0 * (SUM(revenue) FILTER (WHERE yr = 2018) - SUM(revenue) FILTER (WHERE yr = 2017))
             / NULLIF(SUM(revenue) FILTER (WHERE yr = 2017), 0), 1) AS yoy_growth_pct
FROM monthly
GROUP BY mon
HAVING SUM(revenue) FILTER (WHERE yr = 2018) IS NOT NULL
ORDER BY mon;

-- Q09: Revenue by day of week
SELECT purchase_dow,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(item_revenue), 0) AS revenue,
       ROUND(100.0 * SUM(item_revenue) / SUM(SUM(item_revenue)) OVER (), 1) AS pct_revenue
FROM analytics.fact_sales
GROUP BY purchase_dow, EXTRACT(ISODOW FROM purchase_date)
ORDER BY EXTRACT(ISODOW FROM purchase_date);

-- Q10: Orders by hour of day (when do people shop?)
SELECT purchase_hour,
       COUNT(DISTINCT order_id) AS orders
FROM analytics.fact_sales
GROUP BY purchase_hour
ORDER BY purchase_hour;

-- Q11: Top 10 sales days (spots Black Friday-type peaks)
SELECT purchase_date,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(item_revenue), 0) AS revenue
FROM analytics.fact_sales
GROUP BY purchase_date
ORDER BY revenue DESC
LIMIT 10;


-- ======================= C. BASKET SIZE ==============================

-- Q12: Average basket - items per order, categories per order, order value (AOV)
WITH orders AS (
    SELECT order_id,
           COUNT(*)                 AS items,
           COUNT(DISTINCT category) AS categories,
           SUM(item_revenue)        AS order_value
    FROM analytics.fact_sales
    GROUP BY order_id
)
SELECT COUNT(*)                         AS orders,
       ROUND(AVG(items), 2)             AS avg_items_per_order,
       ROUND(AVG(categories), 2)        AS avg_categories_per_order,
       ROUND(AVG(order_value), 2)       AS avg_order_value
FROM orders;

-- Q13: Basket size distribution
WITH orders AS (
    SELECT order_id, COUNT(*) AS items, SUM(item_revenue) AS order_value
    FROM analytics.fact_sales
    GROUP BY order_id
)
SELECT CASE WHEN items >= 4 THEN '4+' ELSE items::text END AS basket_size,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_orders,
       ROUND(AVG(order_value), 2) AS avg_order_value
FROM orders
GROUP BY 1
ORDER BY 1;

-- Q14: Order value spread - median and percentiles (mean is pulled up by big orders)
WITH orders AS (
    SELECT order_id, SUM(item_revenue) AS order_value
    FROM analytics.fact_sales
    GROUP BY order_id
)
SELECT ROUND(AVG(order_value), 2) AS mean_value,
       ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY order_value)::numeric, 2) AS p25,
       ROUND(PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY order_value)::numeric, 2) AS median,
       ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY order_value)::numeric, 2) AS p75,
       ROUND(PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY order_value)::numeric, 2) AS p95
FROM orders;

-- Q15: Order-value quartiles (NTILE) - how much revenue does the top 25% of orders bring?
WITH orders AS (
    SELECT order_id, SUM(item_revenue) AS order_value
    FROM analytics.fact_sales
    GROUP BY order_id
), q AS (
    SELECT order_value, NTILE(4) OVER (ORDER BY order_value) AS quartile
    FROM orders
)
SELECT quartile,
       COUNT(*) AS orders,
       ROUND(MIN(order_value), 2) AS min_value,
       ROUND(MAX(order_value), 2) AS max_value,
       ROUND(100.0 * SUM(order_value) / SUM(SUM(order_value)) OVER (), 1) AS pct_revenue
FROM q
GROUP BY quartile
ORDER BY quartile;

-- Q16: Share of multi-item orders by month
WITH orders AS (
    SELECT order_id, MIN(purchase_month) AS purchase_month, COUNT(*) AS items
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY order_id
)
SELECT purchase_month,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE items > 1) / COUNT(*), 2) AS pct_multi_item_orders,
       ROUND(AVG(items), 2) AS avg_items
FROM orders
GROUP BY purchase_month
ORDER BY purchase_month;

-- Q17: Basket size and AOV by payment type
WITH orders AS (
    SELECT order_id, MIN(payment_type) AS payment_type,
           COUNT(*) AS items, SUM(item_revenue) AS order_value
    FROM analytics.fact_sales
    GROUP BY order_id
)
SELECT COALESCE(payment_type, 'not recorded') AS payment_type,
       COUNT(*) AS orders,
       ROUND(AVG(items), 2) AS avg_items,
       ROUND(AVG(order_value), 2) AS avg_order_value
FROM orders
GROUP BY 1
ORDER BY orders DESC;


-- ======================= D. CATEGORY MIX ==============================

-- Q18: Revenue share of every category
SELECT category,
       COUNT(*) AS items,
       ROUND(SUM(item_revenue), 0) AS revenue,
       ROUND(100.0 * SUM(item_revenue) / SUM(SUM(item_revenue)) OVER (), 2) AS pct_revenue
FROM analytics.fact_sales
GROUP BY category
ORDER BY revenue DESC;

-- Q19: Top 10 categories - revenue rank vs volume rank
WITH c AS (
    SELECT category, SUM(item_revenue) AS revenue, COUNT(*) AS items,
           AVG(price) AS avg_price
    FROM analytics.fact_sales
    GROUP BY category
)
SELECT category,
       ROUND(revenue, 0) AS revenue,
       items,
       ROUND(avg_price, 2) AS avg_price,
       RANK() OVER (ORDER BY revenue DESC) AS revenue_rank,
       RANK() OVER (ORDER BY items DESC)   AS volume_rank
FROM c
ORDER BY revenue_rank
LIMIT 10;

-- Q20: Pareto - cumulative revenue share by category (how many categories make 80%?)
WITH c AS (
    SELECT category, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    GROUP BY category
)
SELECT category,
       ROUND(revenue, 0) AS revenue,
       ROW_NUMBER() OVER (ORDER BY revenue DESC) AS category_rank,
       ROUND(100.0 * SUM(revenue) OVER (ORDER BY revenue DESC
                                        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
             / SUM(revenue) OVER (), 1) AS cumulative_pct
FROM c
ORDER BY revenue DESC;

-- Q21: Top 3 categories in every month (DENSE_RANK with PARTITION BY)
WITH m AS (
    SELECT purchase_month, category, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY purchase_month, category
), r AS (
    SELECT *, DENSE_RANK() OVER (PARTITION BY purchase_month ORDER BY revenue DESC) AS rnk
    FROM m
)
SELECT purchase_month, rnk, category, ROUND(revenue, 0) AS revenue
FROM r
WHERE rnk <= 3
ORDER BY purchase_month, rnk;

-- Q22: Category mix shift - share of revenue Jan-Aug 2017 vs Jan-Aug 2018 (same months, fair comparison)
WITH c AS (
    SELECT category,
           SUM(item_revenue) FILTER (WHERE purchase_month BETWEEN '2017-01-01' AND '2017-08-01') AS rev_17,
           SUM(item_revenue) FILTER (WHERE purchase_month BETWEEN '2018-01-01' AND '2018-08-01') AS rev_18
    FROM analytics.fact_sales
    GROUP BY category
), s AS (
    SELECT category,
           100.0 * rev_17 / SUM(rev_17) OVER () AS share_17,
           100.0 * rev_18 / SUM(rev_18) OVER () AS share_18
    FROM c
)
SELECT category,
       ROUND(share_17, 2) AS share_2017_pct,
       ROUND(share_18, 2) AS share_2018_pct,
       ROUND(share_18 - share_17, 2) AS change_pct_points
FROM s
WHERE share_17 IS NOT NULL AND share_18 IS NOT NULL
ORDER BY ABS(share_18 - share_17) DESC
LIMIT 10;

-- Q23: Best-selling category in each state (ROW_NUMBER, keep rank 1)
WITH sc AS (
    SELECT customer_state, category, SUM(item_revenue) AS revenue,
           ROW_NUMBER() OVER (PARTITION BY customer_state ORDER BY SUM(item_revenue) DESC) AS rn
    FROM analytics.fact_sales
    GROUP BY customer_state, category
)
SELECT customer_state, category AS top_category, ROUND(revenue, 0) AS revenue
FROM sc
WHERE rn = 1
ORDER BY revenue DESC;

-- Q24: Category economics - price, freight burden, delivery, late rate, rating (top 15 by revenue)
SELECT category,
       ROUND(SUM(item_revenue), 0)  AS revenue,
       ROUND(AVG(price), 2)         AS avg_price,
       ROUND(AVG(freight_pct), 1)   AS avg_freight_pct,
       ROUND(AVG(delivery_days), 1) AS avg_delivery_days,
       ROUND(100.0 * AVG(CASE WHEN is_late THEN 1 ELSE 0 END)
                     FILTER (WHERE is_late IS NOT NULL), 1) AS late_pct,
       ROUND(AVG(review_score), 2)  AS avg_review
FROM analytics.fact_sales
GROUP BY category
ORDER BY revenue DESC
LIMIT 15;


-- ======================= E. SELF-JOINS ==============================

-- Q25: Category pairs bought together in the same order (market-basket self-join)
WITH oc AS (                                   -- one row per (order, category)
    SELECT DISTINCT order_id, category FROM analytics.fact_sales
)
SELECT a.category AS category_a,
       b.category AS category_b,
       COUNT(*)   AS orders_together
FROM oc a
JOIN oc b
  ON  a.order_id = b.order_id
  AND a.category < b.category                  -- '<' avoids (X,X) and duplicate (X,Y)/(Y,X)
GROUP BY a.category, b.category
ORDER BY orders_together DESC
LIMIT 10;

-- Q26: Product pairs bought together (self-join at product level)
WITH op AS (
    SELECT DISTINCT order_id, product_id, category FROM analytics.fact_sales
)
SELECT a.product_id AS product_a, a.category AS category_a,
       b.product_id AS product_b, b.category AS category_b,
       COUNT(*) AS orders_together
FROM op a
JOIN op b
  ON  a.order_id = b.order_id
  AND a.product_id < b.product_id
GROUP BY a.product_id, a.category, b.product_id, b.category
ORDER BY orders_together DESC
LIMIT 10;

-- Q27: What do repeat customers buy NEXT? (self-join a customer's orders to their later orders)
WITH co AS (
    SELECT DISTINCT customer_unique_id, order_id, purchase_ts, category
    FROM analytics.fact_sales
)
SELECT a.category AS first_category,
       b.category AS later_category,
       COUNT(DISTINCT a.customer_unique_id) AS customers
FROM co a
JOIN co b
  ON  a.customer_unique_id = b.customer_unique_id
  AND b.purchase_ts > a.purchase_ts            -- a later order by the same customer
  AND a.order_id <> b.order_id
GROUP BY a.category, b.category
ORDER BY customers DESC
LIMIT 10;

-- Q28: Month-on-month growth WITHOUT window functions (monthly table self-joined to previous month)
WITH monthly AS (
    SELECT purchase_month, SUM(item_revenue) AS revenue
    FROM analytics.fact_sales
    WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
    GROUP BY purchase_month
)
SELECT cur.purchase_month,
       ROUND(cur.revenue, 0)  AS revenue,
       ROUND(prev.revenue, 0) AS prev_month_revenue,
       ROUND(100.0 * (cur.revenue - prev.revenue) / NULLIF(prev.revenue, 0), 1) AS mom_growth_pct
FROM monthly cur
LEFT JOIN monthly prev
       ON prev.purchase_month = (cur.purchase_month - INTERVAL '1 month')::date
ORDER BY cur.purchase_month;


-- ======================= F. CUSTOMERS & DELIVERY ==============================

-- Q29: Repeat purchase rate (customers with 2+ orders)
WITH c AS (
    SELECT customer_unique_id, COUNT(DISTINCT order_id) AS orders, SUM(item_revenue) AS spend
    FROM analytics.fact_sales
    GROUP BY customer_unique_id
)
SELECT COUNT(*) AS customers,
       COUNT(*) FILTER (WHERE orders >= 2) AS repeat_customers,
       ROUND(100.0 * COUNT(*) FILTER (WHERE orders >= 2) / COUNT(*), 2) AS repeat_rate_pct,
       ROUND(AVG(spend), 2) AS avg_lifetime_spend
FROM c;

-- Q30: Does late delivery hurt reviews? (order level)
WITH o AS (
    SELECT order_id, BOOL_OR(is_late) AS is_late, MAX(review_score) AS review_score
    FROM analytics.fact_sales
    WHERE is_late IS NOT NULL AND review_score IS NOT NULL
    GROUP BY order_id
)
SELECT CASE WHEN is_late THEN 'late' ELSE 'on time' END AS delivery,
       COUNT(*) AS orders,
       ROUND(AVG(review_score), 2) AS avg_review,
       ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2) / COUNT(*), 1) AS pct_1_or_2_star
FROM o
GROUP BY 1;

-- Q31: State scorecard - revenue, AOV, delivery speed, late rate
WITH o AS (
    SELECT order_id, MIN(customer_state) AS customer_state,
           SUM(item_revenue) AS order_value,
           MAX(delivery_days) AS delivery_days,
           BOOL_OR(is_late) AS is_late
    FROM analytics.fact_sales
    GROUP BY order_id
)
SELECT customer_state,
       COUNT(*) AS orders,
       ROUND(SUM(order_value), 0) AS revenue,
       ROUND(100.0 * SUM(order_value) / SUM(SUM(order_value)) OVER (), 1) AS pct_revenue,
       ROUND(AVG(order_value), 2) AS avg_order_value,
       ROUND(AVG(delivery_days), 1) AS avg_delivery_days,
       ROUND(100.0 * COUNT(*) FILTER (WHERE is_late) / NULLIF(COUNT(is_late), 0), 1) AS late_pct
FROM o
GROUP BY customer_state
ORDER BY revenue DESC;
