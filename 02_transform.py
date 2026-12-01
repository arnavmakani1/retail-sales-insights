"""STEP 2 - CLEAN & TRANSFORM (Pandas + SQLAlchemy)
Read the raw tables from PostgreSQL, clean them, join them into ONE analysis-ready table
(one row = one item sold), add 4 derived business metrics, and write it back as
analytics.fact_sales.

Run:  python 02_transform.py
"""
import pandas as pd
from sqlalchemy import text
from sqlalchemy.types import Boolean, Date, DateTime, Integer, Numeric, String

from config import get_engine

engine = get_engine()


def read(table):
    return pd.read_sql(f"SELECT * FROM raw.{table}", engine)


def main():
    orders = read("orders")
    items = read("order_items")
    products = read("products")
    customers = read("customers")
    sellers = read("sellers")
    payments = read("order_payments")
    reviews = read("order_reviews")
    translation = read("category_translation")
    log = {"raw order items": len(items), "raw orders": len(orders)}

    # ---------- 1. ORDERS: types, bad statuses, impossible dates ----------
    orders = orders.drop_duplicates("order_id")
    ts_cols = ["order_purchase_timestamp", "order_approved_at", "order_delivered_carrier_date",
               "order_delivered_customer_date", "order_estimated_delivery_date"]
    for c in ts_cols:
        orders[c] = pd.to_datetime(orders[c], errors="coerce")       # text -> timestamp

    # Cancelled / unavailable orders never became real sales -> exclude from sales analysis
    before = len(orders)
    orders = orders[~orders["order_status"].isin(["canceled", "unavailable"])]
    log["orders removed (canceled/unavailable)"] = before - len(orders)

    # A delivery date earlier than the purchase date is a data error -> blank it out
    bad = orders["order_delivered_customer_date"] < orders["order_purchase_timestamp"]
    orders.loc[bad, "order_delivered_customer_date"] = pd.NaT
    log["impossible delivery dates nulled"] = int(bad.sum())

    # ---------- 2. PRODUCTS: translate Portuguese category names, fill blanks ----------
    products = products.merge(translation, on="product_category_name", how="left")
    products["category"] = (products["product_category_name_english"]
                            .fillna(products["product_category_name"])   # 2 categories have no translation
                            .fillna("unknown")                            # products with no category at all
                            .str.strip().str.lower())
    log["products with missing category"] = int(products["product_category_name"].isna().sum())

    # ---------- 3. CUSTOMERS / SELLERS: standardise text ----------
    customers["customer_city"] = customers["customer_city"].str.strip().str.title()
    customers["customer_state"] = customers["customer_state"].str.strip().str.upper()
    sellers["seller_state"] = sellers["seller_state"].str.strip().str.upper()

    # ---------- 4. PAYMENTS: an order can be paid in parts -> keep the main method ----------
    main_payment = (payments.sort_values("payment_value", ascending=False)
                    .drop_duplicates("order_id")[["order_id", "payment_type"]])

    # ---------- 5. REVIEWS: some orders have >1 review -> keep the latest ----------
    reviews["review_answer_timestamp"] = pd.to_datetime(reviews["review_answer_timestamp"], errors="coerce")
    latest_review = (reviews.sort_values("review_answer_timestamp")
                     .drop_duplicates("order_id", keep="last")[["order_id", "review_score"]])

    # ---------- 6. ITEMS: duplicates & invalid prices ----------
    items = items.drop_duplicates(["order_id", "order_item_id"])
    items = items[items["price"].notna() & (items["price"] > 0)]

    # ---------- 7. JOIN everything into one fact table ----------
    df = (items
          .merge(orders, on="order_id", how="inner")            # inner: drops items of cancelled orders
          .merge(customers, on="customer_id", how="left")
          .merge(products[["product_id", "category"]], on="product_id", how="left")
          .merge(sellers[["seller_id", "seller_state"]], on="seller_id", how="left")
          .merge(main_payment, on="order_id", how="left")
          .merge(latest_review, on="order_id", how="left"))
    df["category"] = df["category"].fillna("unknown")

    df = df.rename(columns={
        "order_purchase_timestamp": "purchase_ts",
        "order_approved_at": "approved_ts",
        "order_delivered_customer_date": "delivered_ts",
        "order_estimated_delivery_date": "estimated_delivery_date",
    })

    # ---------- 8. FOUR DERIVED BUSINESS METRICS ----------
    # (1) item_revenue: what the customer paid for this line = product price + shipping
    df["item_revenue"] = (df["price"] + df["freight_value"]).round(2)
    # (2) freight_pct: shipping cost as % of product price (logistics burden)
    df["freight_pct"] = (df["freight_value"] / df["price"] * 100).round(2)
    # (3) delivery_days: purchase -> delivered to customer
    df["delivery_days"] = ((df["delivered_ts"] - df["purchase_ts"]).dt.total_seconds() / 86400).round(1)
    # (4) is_late: delivered after the date promised to the customer (blank if not delivered yet)
    df["is_late"] = (df["delivered_ts"].dt.normalize() > df["estimated_delivery_date"].dt.normalize())
    df["is_late"] = df["is_late"].astype("boolean").where(df["delivered_ts"].notna())

    # Date helper columns used for trend analysis / Power BI slicers
    df["purchase_date"] = df["purchase_ts"].dt.date
    df["purchase_month"] = df["purchase_ts"].dt.to_period("M").dt.to_timestamp().dt.date
    df["purchase_dow"] = df["purchase_ts"].dt.day_name()
    df["purchase_hour"] = df["purchase_ts"].dt.hour

    cols = {
        # 18 cleaned source columns
        "order_id": String(32), "order_item_id": Integer(), "product_id": String(32),
        "seller_id": String(32), "customer_unique_id": String(32), "customer_city": String(64),
        "customer_state": String(2), "seller_state": String(2), "category": String(64),
        "order_status": String(16), "purchase_ts": DateTime(), "approved_ts": DateTime(),
        "delivered_ts": DateTime(), "estimated_delivery_date": DateTime(),
        "price": Numeric(10, 2), "freight_value": Numeric(10, 2),
        "payment_type": String(16), "review_score": Integer(),
        # 4 derived metrics
        "item_revenue": Numeric(10, 2), "freight_pct": Numeric(10, 2),
        "delivery_days": Numeric(6, 1), "is_late": Boolean(),
        # date helpers
        "purchase_date": Date(), "purchase_month": Date(), "purchase_dow": String(10),
        "purchase_hour": Integer(),
    }
    df = df[list(cols)]
    df["review_score"] = df["review_score"].astype("Int64")

    # ---------- 9. WRITE BACK with SQLAlchemy ----------
    with engine.begin() as conn:
        conn.execute(text("CREATE SCHEMA IF NOT EXISTS analytics"))
    df.to_sql("fact_sales", engine, schema="analytics", if_exists="replace", index=False,
              dtype=cols, chunksize=10_000, method="multi")
    with engine.begin() as conn:
        conn.execute(text("ALTER TABLE analytics.fact_sales ADD PRIMARY KEY (order_id, order_item_id)"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_fs_month ON analytics.fact_sales (purchase_month)"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_fs_category ON analytics.fact_sales (category)"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_fs_customer ON analytics.fact_sales (customer_unique_id)"))

    log["clean rows written (analytics.fact_sales)"] = len(df)
    log["columns"] = df.shape[1]
    print("\nDATA-QUALITY LOG")
    for k, v in log.items():
        print(f"  {k:<42} {v:>8,}")


if __name__ == "__main__":
    main()
