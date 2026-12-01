"""Shared settings for the whole project.

Change DATABASE_URL here (or set it as an environment variable) to point at your PostgreSQL.
Default works for Postgres.app / Homebrew Postgres on a Mac (logs in as your Mac user, no password).
"""
import os
from sqlalchemy import create_engine

DATABASE_URL = os.getenv("DATABASE_URL", "postgresql+psycopg2://localhost:5432/retail")

KAGGLE_DATASET = "olistbr/brazilian-ecommerce"   # Olist Brazilian E-Commerce Public Dataset
RAW_DIR = os.path.join(os.path.dirname(__file__), "data", "raw")
OUTPUT_DIR = os.path.join(os.path.dirname(__file__), "outputs")

# CSV file on Kaggle  ->  table name we create in the "raw" schema
RAW_FILES = {
    "olist_orders_dataset.csv": "orders",
    "olist_order_items_dataset.csv": "order_items",
    "olist_products_dataset.csv": "products",
    "olist_customers_dataset.csv": "customers",
    "olist_sellers_dataset.csv": "sellers",
    "olist_order_payments_dataset.csv": "order_payments",
    "olist_order_reviews_dataset.csv": "order_reviews",
    "product_category_name_translation.csv": "category_translation",
}


def get_engine():
    return create_engine(DATABASE_URL)
