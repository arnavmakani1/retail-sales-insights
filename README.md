# Retail Sales Trends & Consumer Insights

**SQL · Python · PostgreSQL · Power BI**

End-to-end analytics project on the [Olist Brazilian E-Commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle): 100,000+ order-item records pulled through the Kaggle API, cleaned with Pandas, modelled in PostgreSQL, analysed with 31 SQL queries and presented in a Power BI dashboard.

## Business questions answered
- How do revenue and order volume trend month by month, and where are the peaks?
- Which product categories drive revenue, and how concentrated is it (Pareto / 80-20)?
- What does a typical basket look like, and which categories are bought together?
- How many customers come back, and what separates repeat buyers from one-time buyers?
- Does late delivery hurt review scores, and which states have the slowest delivery?

## Pipeline
```
Kaggle API ──► data/raw/*.csv ──► raw.* tables ──► 02_transform.py ──► analytics.fact_sales ──► SQL + Power BI
               (01_ingest.py)      (8 tables)       (clean + join +      (1 row = 1 item sold)
                                                     4 metrics)
```

## What's in the repo
| File | What it does |
|---|---|
| `config.py` | Database URL, Kaggle dataset name, file-to-table mapping |
| `01_ingest.py` | Downloads the dataset with the Kaggle API and loads 8 CSVs into the `raw` schema |
| `02_transform.py` | Cleans with Pandas, joins into `analytics.fact_sales`, adds 4 derived metrics, writes back with SQLAlchemy, adds a primary key and indexes |
| `sql/03_analysis.sql` | 31 queries: sales trends, basket size, category mix, product pairs, customers, delivery |
| `04_run_analysis.py` | Runs every query, saves results to `outputs/`, writes `key_numbers.txt`, exports `fact_sales.csv` for Power BI |
| `powerbi/POWERBI_GUIDE.md` | Data model, DAX measures and page layout for the dashboard |

## Derived metrics
| Metric | Definition |
|---|---|
| Item revenue | price + freight for each item sold |
| Freight % | shipping cost as a % of product price |
| Delivery days | days from purchase to delivery |
| Late flag | delivered after the estimated delivery date |

## SQL techniques used
- **CTEs** to break multi-step logic (Pareto share, repeat-customer funnels) into readable steps
- **Window functions**: `RANK`, `DENSE_RANK`, `ROW_NUMBER`, `LAG`, running totals with `SUM() OVER`, `NTILE`
- **Self-joins** to find product categories bought together in the same order
- **Aggregations and CASE logic** for delivery buckets, basket sizes and customer segments

## How to run
```bash
python3 -m venv venv && source venv/bin/activate
pip install -r requirements.txt

# PostgreSQL database named "retail"; set credentials if needed
export DATABASE_URL=postgresql+psycopg2://USER:PASSWORD@localhost:5432/retail

# Kaggle API key in ~/.kaggle/kaggle.json (kaggle.com > Settings > API > Create New Token)

python 01_ingest.py        # download + load raw tables
python 02_transform.py     # clean + build analytics.fact_sales
python 04_run_analysis.py  # run 31 queries, save CSVs + key_numbers.txt + fact_sales.csv
```
If the Kaggle download fails, download the zip manually from the dataset page, unzip it into `data/raw/`, and run `python 01_ingest.py --skip-download`.

Then build the dashboard with `powerbi/POWERBI_GUIDE.md`.

## Tech stack
Python (Pandas, SQLAlchemy) · PostgreSQL · SQL · Kaggle API · Power BI (DAX)

---
**Author:** Arnav Makani, B.Tech Production & Industrial Engineering, IIT Delhi
