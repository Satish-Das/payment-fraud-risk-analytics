# Payment Fraud & Risk Anomaly Detection (PostgreSQL Audit)

## Project Overview

This repository provides a PostgreSQL-based exploratory risk audit of mobile money transaction logs (PaySim dataset, `PS_20174392719_1491204439457_log.csv`). All schema creation, data ingestion, sanity checks, and analytical queries are consolidated in [`sql/payment-fraud-risk-analytics.sql`](sql/payment-fraud-risk-analytics.sql).

The audit evaluates where fraud exposure is concentrated, tests the effectiveness of the legacy static fraud rule (`is_flagged_fraud`), and investigates behavioral indicators—time-of-day patterns, exact balance drains, destination clustering, same-hour origin velocity, and amount distribution trade-offs.

---

## Repository Structure

```text
payment-fraud-risk-analytics/
├── data/                                  # Raw PaySim CSV log directory
├── notebooks/                             # Notebooks directory
├── sql/
│   └── payment-fraud-risk-analytics.sql   # PostgreSQL DDL, CSV load, and audit queries
└── README.md
```

---

## Database Schema & Data Ingestion

Defined in [`sql/payment-fraud-risk-analytics.sql`](sql/payment-fraud-risk-analytics.sql):

### `transactions` Table (`public` schema)

| Column | Type | Description |
| :--- | :--- | :--- |
| `step` | `INT` | Hourly time unit (`1` step = 1 hour; 744 hours = 31 days) |
| `type` | `VARCHAR(20)` | Transaction channel (e.g., `TRANSFER`, `CASH_OUT`, etc.) |
| `amount` | `NUMERIC(15, 2)` | Transaction amount |
| `name_orig` | `VARCHAR(50)` | Origin account identifier |
| `old_balance_orig` | `NUMERIC(15, 2)` | Origin account balance before transaction |
| `new_balance_orig` | `NUMERIC(15, 2)` | Origin account balance after transaction |
| `name_dest` | `VARCHAR(50)` | Destination account identifier |
| `old_balance_dest` | `NUMERIC(15, 2)` | Destination account balance before transaction |
| `new_balance_dest` | `NUMERIC(15, 2)` | Destination account balance after transaction |
| `is_fraud` | `SMALLINT` | Actual fraud indicator (`1` = fraud, `0` = legitimate) |
| `is_flagged_fraud` | `SMALLINT` | Legacy static rule flag (`1` = flagged, `0` = not flagged) |

### Data Loading

- Uses `COPY transactions FROM '...' WITH (FORMAT csv, HEADER true);` to load `data/PS_20174392719_1491204439457_log.csv`.
- **Note:** The script currently references a local absolute path and requires PostgreSQL server read access to that CSV file (or switching to client-side `\copy` in `psql`).

---

## SQL Audit Breakdown

[`sql/payment-fraud-risk-analytics.sql`](sql/payment-fraud-risk-analytics.sql) contains data verification checks and seven analytical queries:

### 1. Baseline Exposure, Rule Audit & Time Profiling

- **Query 1 — Fraud Concentration & Financial Exposure by Transaction Type**
  - Groups all rows by `type` to compute `total_tx`, `fraud_tx`, `fraud_rate_pct`, and `total_fraud_exposure`, ordered by exposure descending.
  - *SQL Insight:* Fraud in PaySim occurs almost exclusively in `TRANSFER` and `CASH_OUT` transactions.
- **Query 2 — Baseline Rule Audit (`is_flagged_fraud` vs. `is_fraud`)**
  - Filters to `TRANSFER` and `CASH_OUT` and cross-tabulates `(is_fraud, is_flagged_fraud)` with `tx_count` and `total_volume`.
  - *SQL Insight:* The legacy static threshold rule (flagging transfers above `200,000`) misses over 99% of actual fraud.
- **Query 3 — Velocity & Time-of-Day Anomaly Check**
  - Derives `hour_of_day` (`step % 24`) across `TRANSFER` and `CASH_OUT` to inspect `total_tx`, `fraud_count`, and `hourly_fraud_rate_pct` across the 24-hour cycle.
- **Row Count & Sample Sanity Checks**
  - Runs `SELECT COUNT(*) AS total_rows FROM transactions;` and `SELECT * FROM transactions LIMIT 5;` to verify ingestion.

### 2. Behavioral Signals & Threshold Trade-Offs

All four behavioral queries focus on the high-risk `TRANSFER` and `CASH_OUT` channels:

- **Question 1 — Exact Starting Balance Drain (`amount = old_balance_orig`)**
  - Segments transactions by `is_fraud` and `drain_pattern` (`exact_balance_drain` vs. `partial_or_other`) with `tx_count` and `total_amount` to test whether fraudsters empty the exact origin balance.
- **Question 2 — Destination Account Incoming Bursts**
  - Aggregates by `name_dest` (`HAVING COUNT(*) >= 5`) to rank the top 20 destination accounts by `fraud_tx_count` and `incoming_tx_count`, surfacing repeated incoming transfer targets and total `fraud_amount`.
- **Question 3 — Same-Hour Origin Account Velocity**
  - Uses CTE `hourly_orig` grouped by `(step, name_orig)` and summarizes by `tx_in_hour` (`account_hour_windows`, `total_fraud_tx`, `total_volume`) to measure how often origin accounts execute multiple high-risk moves within the same hour.
- **Question 4 — Fraud Below the $200k Static Cutoff**
  - Buckets transactions into `under_50k`, `50k_to_200k`, and `200k_and_above`, reporting `total_tx`, `legit_tx`, `fraud_tx`, and `fraud_dollars` to quantify both undetected fraud below `200,000` and legitimate volume above that threshold.

---

## How to Run

1. Place the PaySim CSV (`PS_20174392719_1491204439457_log.csv`) in `data/`.
2. Update the file path in the `COPY transactions FROM ...` statement inside [`sql/payment-fraud-risk-analytics.sql`](sql/payment-fraud-risk-analytics.sql) to match your local environment (or replace `COPY` with `\copy` if running via `psql` without server-side file permissions).
3. Execute the script against your PostgreSQL database:

```bash
psql -d <your_database> -f sql/payment-fraud-risk-analytics.sql
```

---

## SQL Implementation Notes & Potential Improvements

- **Idempotent Data Load:** `CREATE TABLE IF NOT EXISTS` is followed unconditionally by `COPY`, so re-running the full script against an already populated table will append duplicate rows unless `TRUNCATE` or a separate load step is used.
- **Indexing for Large Scans:** No indexes are currently defined; adding indexes on `(type)`, `(step)`, `(name_orig)`, and `(name_dest)` (or a partial index on `WHERE type IN ('TRANSFER', 'CASH_OUT')`) can speed up repeated analytical queries.
- **Portability:** Replacing the hardcoded `COPY` path with a parameterized `\copy` or separate schema/load/analysis scripts makes the workflow easier to reproduce across machines.

