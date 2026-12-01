"""STEP 4 - RUN ALL SQL QUERIES + EXPORT FOR POWER BI
Runs every query in sql/03_analysis.sql, saves each result to outputs/Qnn_<name>.csv,
writes outputs/key_numbers.txt (the numbers to memorise for interviews) and exports
outputs/fact_sales.csv for Power BI.

Run:  python 04_run_analysis.py
"""
import os
import re

import pandas as pd
from sqlalchemy import text

from config import OUTPUT_DIR, get_engine

SQL_FILE = os.path.join(os.path.dirname(__file__), "sql", "03_analysis.sql")
pd.set_option("display.width", 160)
pd.set_option("display.max_columns", 12)


def split_queries(sql_text):
    """Split the .sql file on lines like '-- Q05: Month-on-month revenue growth'."""
    parts = re.split(r"^-- (Q\d+): (.*)$", sql_text, flags=re.M)
    # parts = [header, 'Q01', 'title', 'sql', 'Q02', 'title', 'sql', ...]
    return [(parts[i], parts[i + 1].strip(), parts[i + 2].split("-- =====")[0].strip())
            for i in range(1, len(parts), 3)]


def slug(title):
    return re.sub(r"[^a-z0-9]+", "_", title.lower()).strip("_")[:45]


def main():
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    engine = get_engine()
    with open(SQL_FILE) as f:
        queries = split_queries(f.read())

    results = {}
    with engine.connect() as conn:
        for qid, title, sql in queries:
            df = pd.read_sql(text(sql), conn)
            results[qid] = df
            df.to_csv(os.path.join(OUTPUT_DIR, f"{qid}_{slug(title)}.csv"), index=False)
            print(f"\n{'=' * 80}\n{qid}: {title}  ({len(df)} rows)\n{'-' * 80}")
            print(df.head(12).to_string(index=False))

        # Full clean table for Power BI
        fact = pd.read_sql(text("SELECT * FROM analytics.fact_sales"), conn)
        fact.to_csv(os.path.join(OUTPUT_DIR, "fact_sales.csv"), index=False)

    print(f"\nRan {len(queries)} queries. CSVs saved in {OUTPUT_DIR}/")
    write_key_numbers(results)


def write_key_numbers(r):
    """Pull the headline numbers you should know by heart for the interview."""
    ov, basket, spread = r["Q01"].iloc[0], r["Q12"].iloc[0], r["Q14"].iloc[0]
    dist = r["Q13"].set_index("basket_size")
    cats = r["Q18"]
    pareto = r["Q20"]
    n_80 = int((pareto["cumulative_pct"] < 80).sum()) + 1
    rep = r["Q29"].iloc[0]
    late = r["Q30"].set_index("delivery")
    peak = r["Q11"].iloc[0]
    top3 = ", ".join(f"{c} ({p}%)" for c, p in cats[["category", "pct_revenue"]].head(3).values)
    pair = r["Q25"].iloc[0] if len(r["Q25"]) else None

    lines = [
        "KEY NUMBERS FROM YOUR OWN RUN - memorise these",
        f"Transaction records (items sold, after cleaning): {int(ov.items_sold):,}",
        f"Orders: {int(ov.orders):,} | Unique customers: {int(ov.customers):,} | Categories: {int(ov.categories)}",
        f"Date range: {ov.first_day} to {ov.last_day}",
        f"Total revenue (price + freight): R$ {float(ov.total_revenue):,.0f}",
        f"Avg items per order: {basket.avg_items_per_order} | Avg order value: R$ {basket.avg_order_value}",
        f"Median order value: R$ {spread['median']} (mean R$ {spread.mean_value} -> right-skewed)",
        f"Single-item orders: {dist.loc['1', 'pct_orders']}% of orders",
        f"Top 3 categories by revenue: {top3}",
        f"Categories needed for 80% of revenue: {n_80} of {len(pareto)}",
        f"Most common category pair: {pair.category_a} + {pair.category_b} ({pair.orders_together} orders)" if pair is not None else "No multi-category orders",
        f"Repeat purchase rate: {rep.repeat_rate_pct}% of customers ordered more than once",
        f"Peak sales day: {peak.purchase_date} (R$ {float(peak.revenue):,.0f}, {int(peak.orders)} orders)",
    ]
    if {"late", "on time"} <= set(late.index):
        lines.append(f"Avg review: on-time {late.loc['on time', 'avg_review']} vs late {late.loc['late', 'avg_review']}"
                     f" | late orders: {late.loc['late', 'orders'] / late['orders'].sum() * 100:.1f}%")
    text_out = "\n".join(lines)
    with open(os.path.join(OUTPUT_DIR, "key_numbers.txt"), "w") as f:
        f.write(text_out + "\n")
    print("\n" + text_out)


if __name__ == "__main__":
    main()
