"""STEP 1 - INGESTION
Download the Olist dataset with the Kaggle API and load every CSV, untouched, into the
PostgreSQL schema "raw".  (Extract + Load.  Cleaning happens in step 2.)

Run:  python 01_ingest.py              -> downloads from Kaggle, then loads
      python 01_ingest.py --skip-download  -> loads CSVs already sitting in data/raw/
"""
import os
import sys
import time

import pandas as pd
from sqlalchemy import text

from config import KAGGLE_DATASET, RAW_DIR, RAW_FILES, get_engine


def download_from_kaggle():
    # Imported here because the kaggle package tries to log in the moment it is imported.
    from kaggle.api.kaggle_api_extended import KaggleApi

    api = KaggleApi()
    api.authenticate()                      # reads ~/.kaggle/kaggle.json
    print(f"Downloading {KAGGLE_DATASET} ...")
    api.dataset_download_files(KAGGLE_DATASET, path=RAW_DIR, unzip=True, quiet=False)


def load_to_postgres():
    engine = get_engine()
    with engine.begin() as conn:
        conn.execute(text("CREATE SCHEMA IF NOT EXISTS raw"))

    total = 0
    for file_name, table in RAW_FILES.items():
        path = os.path.join(RAW_DIR, file_name)
        if not os.path.exists(path):
            sys.exit(f"Missing {path}. Run without --skip-download or put the Kaggle CSVs in data/raw/.")

        start = time.time()
        # utf-8-sig strips the hidden BOM character at the start of the translation file's header
        df = pd.read_csv(path, encoding="utf-8-sig")
        df.to_sql(table, engine, schema="raw", if_exists="replace", index=False,
                  chunksize=10_000, method="multi")
        total += len(df)
        print(f"raw.{table:<22} {len(df):>8,} rows  {df.shape[1]:>2} cols  ({time.time() - start:.1f}s)")

    with engine.connect() as conn:
        n_items = conn.execute(text("SELECT COUNT(*) FROM raw.order_items")).scalar()
    print(f"\nLoaded {total:,} rows across {len(RAW_FILES)} tables.")
    print(f"Transaction records (order line items): {n_items:,}")


if __name__ == "__main__":
    os.makedirs(RAW_DIR, exist_ok=True)
    if "--skip-download" not in sys.argv:
        download_from_kaggle()
    load_to_postgres()
