# Power BI dashboard - build guide (about 45 minutes)

Power BI Desktop runs on Windows. The dashboard reads `outputs/fact_sales.csv`
(exported by `04_run_analysis.py`) or connects straight to PostgreSQL.

## 1. Load the data
- **Option A (Windows with PostgreSQL):** Home > Get data > PostgreSQL database > Server `localhost`,
  Database `retail` > select `analytics.fact_sales` > Load (Import mode).
- **Option B (any Windows PC):** Home > Get data > Text/CSV > `fact_sales.csv` > Load.
- In Power Query, check the column types: `purchase_date` = Date, `price` / `item_revenue` = Decimal,
  `is_late` = True/False. Then Close & Apply.

## 2. Add a Date table (needed for time intelligence such as MoM %)
Modeling > New table:
```DAX
Date =
ADDCOLUMNS (
    CALENDAR ( DATE ( 2016, 9, 1 ), DATE ( 2018, 10, 31 ) ),
    "Year", YEAR ( [Date] ),
    "Month No", MONTH ( [Date] ),
    "Month", FORMAT ( [Date], "MMM YYYY" ),
    "YearMonth", YEAR ( [Date] ) * 100 + MONTH ( [Date] ),
    "Weekday", FORMAT ( [Date], "dddd" )
)
```
- Mark it as a date table (Table tools > Mark as date table > `Date`).
- Model view: drag `Date[Date]` onto `fact_sales[purchase_date]` (one-to-many, single direction).
- Select `Date[Month]` > Column tools > Sort by column > `YearMonth` (otherwise months sort alphabetically).

## 3. DAX measures (Modeling > New measure)
```DAX
Total Revenue   = SUM ( fact_sales[item_revenue] )
Orders          = DISTINCTCOUNT ( fact_sales[order_id] )
Items Sold      = COUNTROWS ( fact_sales )
Customers       = DISTINCTCOUNT ( fact_sales[customer_unique_id] )
AOV             = DIVIDE ( [Total Revenue], [Orders] )
Items per Order = DIVIDE ( [Items Sold], [Orders] )

Revenue Prev Month = CALCULATE ( [Total Revenue], DATEADD ( 'Date'[Date], -1, MONTH ) )
Revenue MoM %      = DIVIDE ( [Total Revenue] - [Revenue Prev Month], [Revenue Prev Month] )

Category Share % =
DIVIDE ( [Total Revenue], CALCULATE ( [Total Revenue], ALL ( fact_sales[category] ) ) )

Late Delivery % =
DIVIDE (
    CALCULATE ( DISTINCTCOUNT ( fact_sales[order_id] ), fact_sales[is_late] = TRUE () ),
    CALCULATE ( DISTINCTCOUNT ( fact_sales[order_id] ), NOT ISBLANK ( fact_sales[is_late] ) )
)

Avg Review = AVERAGE ( fact_sales[review_score] )
```
Format `Revenue MoM %`, `Category Share %` and `Late Delivery %` as percentages.

## 4. Pages to build
**Page 1 - Executive overview**
- 5 cards: Total Revenue, Orders, AOV, Items per Order, Customers
- Line chart: X = `Date[Month]`, Y = Total Revenue (add Revenue MoM % to tooltips)
- Slicers: `Date[Year]`, `customer_state`, `category`

**Page 2 - Category mix**
- Bar chart: category by Total Revenue (Top N filter = 15)
- Treemap: category by Category Share %
- Matrix: rows = category, columns = `Date[Month]`, values = Total Revenue (turn on conditional-format background colours = heat map)

**Page 3 - Basket & customers**
- Import `outputs/Q13_basket_size_distribution.csv` as a second table > column chart of orders by basket_size
- Bar chart: payment_type by AOV
- Card: repeat rate (from `Q29` CSV) or a measure

**Page 4 - Delivery & reviews**
- Bar chart: customer_state by Late Delivery % (sorted)
- Clustered column: is_late by Avg Review
- Card: average delivery_days

## 5. Polish
- One colour theme (View > Themes), titles on every visual, same number formats (R$ with 0 decimals for revenue).
- Turn on Edit interactions so clicking a category filters the other visuals.
- Save as `Retail_Sales_Insights.pbix`.
