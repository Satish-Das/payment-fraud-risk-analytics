# Payment Fraud & Risk Anomaly Detection

## Project Overview
This repository presents an end-to-end payment fraud and risk analysis workflow on mobile money transaction logs (PaySim dataset, `PS_20174392719_1491204439457_log.csv`). It combines **PostgreSQL** for exploratory risk auditing and **Python (`scikit-learn`)** for pre-transaction feature engineering, multi-model benchmarking, and decision-threshold trade-off analysis.

The core objective is to **minimize financial loss from payment fraud without blocking legitimate customers**, by proving that behavioral risk modeling outperforms legacy static threshold rules.

---

## Repository Structure

```text
payment-fraud-risk-analytics/
├── data/                                          # Raw PaySim CSV (ignored via .gitignore; .gitkeep tracked)
├── notebooks/
│   ├── .gitkeep                                   # Folder placeholder
│   └── 01_fraud_modeling_and_thresholds.ipynb     # Feature engineering, 4-model comparison & threshold analysis
├── sql/
│   └── payment-fraud-risk-analytics.sql           # PostgreSQL DDL, CSV load, and audit queries
├── .gitignore                                     # Ignores large data files and local artifacts
├── Link_of _Data_set.py                           # Dataset reference/download helper
└── README.md                                      # Project documentation
```

---

## Phase 1: PostgreSQL Schema, Ingestion & Risk Audit

### `transactions` Table (`public` schema)

| Column | Type | Description |
| :--- | :--- | :--- |
| `step` | `INT` | Hourly time unit (`1` step = 1 hour; 744 hours = 31 days) |
| `type` | `VARCHAR(20)` | Transaction channel (e.g., `TRANSFER`, `CASH_OUT`, `PAYMENT`, `DEBIT`, `CASH_IN`) |
| `amount` | `NUMERIC(15, 2)` | Transaction amount |
| `name_orig` | `VARCHAR(50)` | Origin account identifier |
| `old_balance_orig` | `NUMERIC(15, 2)` | Origin account balance before transaction |
| `new_balance_orig` | `NUMERIC(15, 2)` | Origin account balance after transaction |
| `name_dest` | `VARCHAR(50)` | Destination account identifier |
| `old_balance_dest` | `NUMERIC(15, 2)` | Destination account balance before transaction |
| `new_balance_dest` | `NUMERIC(15, 2)` | Destination account balance after transaction |
| `is_fraud` | `SMALLINT` | Actual fraud indicator (`1` = fraud, `0` = legitimate) |
| `is_flagged_fraud` | `SMALLINT` | Legacy static rule flag (`1` = flagged, `0` = not flagged) |

### Schema & Bulk Load SQL

```sql
CREATE TABLE IF NOT EXISTS transactions (
    step INT,
    type VARCHAR(20),
    amount NUMERIC(15, 2),
    name_orig VARCHAR(50),
    old_balance_orig NUMERIC(15, 2),
    new_balance_orig NUMERIC(15, 2),
    name_dest VARCHAR(50),
    old_balance_dest NUMERIC(15, 2),
    new_balance_dest NUMERIC(15, 2),
    is_fraud SMALLINT,
    is_flagged_fraud SMALLINT
);

-- Requires PostgreSQL server read access to the file path (or use client-side \copy in psql)
COPY transactions
FROM '/Users/satishdas/Documents/Developer/payment-fraud-risk-analytics/data/PS_20174392719_1491204439457_log.csv'
WITH (FORMAT csv, HEADER true);

-- Sanity checks
SELECT COUNT(*) AS total_rows FROM transactions;
SELECT * FROM transactions LIMIT 5;
```

### Baseline Exposure, Legacy Rule & Hourly Queries

```sql
-- Query 1: Fraud Concentration & Financial Exposure by Transaction Type
SELECT
    type,
    COUNT(*) AS total_tx,
    SUM(is_fraud) AS fraud_tx,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 4) AS fraud_rate_pct,
    SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END) AS total_fraud_exposure
FROM transactions
GROUP BY type
ORDER BY total_fraud_exposure DESC;

-- Query 2: Baseline Rule Audit (is_flagged_fraud vs. is_fraud)
SELECT
    is_fraud,
    is_flagged_fraud,
    COUNT(*) AS tx_count,
    SUM(amount) AS total_volume
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY is_fraud, is_flagged_fraud
ORDER BY is_fraud DESC, is_flagged_fraud DESC;

-- Query 3: Velocity & Time-of-Day Anomaly Check
SELECT
    (step % 24) AS hour_of_day,
    COUNT(*) AS total_tx,
    SUM(is_fraud) AS fraud_count,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3) AS hourly_fraud_rate_pct
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY (step % 24)
ORDER BY hour_of_day;
```

### Behavioral Signals & Threshold Trade-Off Queries

```sql
-- Question 1: Exact Starting Balance Drain (amount = old_balance_orig)
SELECT
    is_fraud,
    CASE WHEN amount = old_balance_orig THEN 'exact_balance_drain' ELSE 'partial_or_other' END AS drain_pattern,
    COUNT(*) AS tx_count,
    SUM(amount) AS total_amount
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY
    is_fraud,
    CASE WHEN amount = old_balance_orig THEN 'exact_balance_drain' ELSE 'partial_or_other' END
ORDER BY is_fraud DESC, tx_count DESC;

-- Question 2: Destination Account Incoming Bursts
SELECT
    name_dest,
    COUNT(*) AS incoming_tx_count,
    SUM(is_fraud) AS fraud_tx_count,
    SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END) AS fraud_amount
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY name_dest
HAVING COUNT(*) >= 5
ORDER BY fraud_tx_count DESC, incoming_tx_count DESC
LIMIT 20;

-- Question 3: Same-Hour Origin Account Velocity
WITH hourly_orig AS (
    SELECT
        step,
        name_orig,
        COUNT(*) AS tx_in_hour,
        SUM(is_fraud) AS fraud_in_hour,
        SUM(amount) AS volume_in_hour
    FROM transactions
    WHERE type IN ('TRANSFER', 'CASH_OUT')
    GROUP BY step, name_orig
)
SELECT
    tx_in_hour,
    COUNT(*) AS account_hour_windows,
    SUM(fraud_in_hour) AS total_fraud_tx,
    SUM(volume_in_hour) AS total_volume
FROM hourly_orig
GROUP BY tx_in_hour
ORDER BY tx_in_hour DESC;

-- Question 4: Fraud Below the $200k Static Cutoff
SELECT
    CASE
        WHEN amount < 50000 THEN 'under_50k'
        WHEN amount < 200000 THEN '50k_to_200k'
        ELSE '200k_and_above'
    END AS amount_bucket,
    COUNT(*) AS total_tx,
    SUM(CASE WHEN is_fraud = 0 THEN 1 ELSE 0 END) AS legit_tx,
    SUM(CASE WHEN is_fraud = 1 THEN 1 ELSE 0 END) AS fraud_tx,
    SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END) AS fraud_dollars
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY
    CASE
        WHEN amount < 50000 THEN 'under_50k'
        WHEN amount < 200000 THEN '50k_to_200k'
        ELSE '200k_and_above'
    END
ORDER BY fraud_dollars DESC;
```

### Key SQL Audit Findings
- **Channel Concentration:** Fraud occurs almost exclusively in `TRANSFER` and `CASH_OUT` transactions.
- **Static Rule Gap:** The legacy static rule (`is_flagged_fraud`, flagging transfers above `200,000`) misses over 99% of actual fraud.
- **Behavioral Signals:** Evaluating balance-draining transfers (`amount = old_balance_orig`), hourly activity (`step % 24`), account bursts (`name_dest` and same-hour `name_orig` counts), and amount buckets (`< 50k`, `50k–200k`, `>= 200k`) exposes clear behavioral risk patterns and static-cutoff trade-offs.

---

## Phase 2: Machine Learning & Threshold Analysis (`notebooks/01_fraud_modeling_and_thresholds.ipynb`)

### 1. Data Filtering & Target Leakage Prevention
- Filters PaySim logs to high-risk channels (`TRANSFER` and `CASH_OUT`) and sorts chronologically by `step`.
- Excludes post-transaction balance columns (`newbalanceOrig`, `newbalanceDest`) so features reflect only information available before a transaction settles.

### 2. Pre-Transaction Feature Engineering
Engineers 12 pre-transaction features:
- **Timing & Channel:** `step`, `hour_of_day` (`step % 24`), `is_transfer`
- **Amount & Balance Signals:** `amount`, `oldbalanceOrg`, `oldbalanceDest`, `amount_to_orig_bal_ratio` (`amount / (oldbalanceOrg + 1.0)`), `is_exact_balance_drain`, `orig_insufficient_bal`
- **Account & Velocity Signals:** `dest_is_merchant`, `orig_hourly_tx_count`, `dest_hourly_tx_count`

### 3. Out-of-Time Validation & Model Benchmarking
- **Chronological Split:** Trains on `step <= 504` (first 21 days) and evaluates on `step > 504` (remaining days) to prevent future data leakage.
- **Models Compared:**
  - **Logistic Regression** (`StandardScaler` + `class_weight="balanced"`) as an interpretable linear baseline.
  - **Random Forest** (`class_weight="balanced_subsample"`) to capture non-linear feature interactions.
  - **HistGradientBoosting** as a fast gradient-boosted tabular model.
  - **Isolation Forest** as an unsupervised anomaly detector trained without `isFraud` labels.
- **Evaluation Metrics:** Uses **PR-AUC (Average Precision)** as the primary metric for severe class imbalance, alongside **ROC-AUC**.

### 4. Feature Importance & Decision Threshold Trade-Offs
- Computes permutation importance on a test sample to identify top `PR-AUC` drivers.
- Evaluates probability thresholds (`0.10`, `0.25`, `0.50`, `0.75`, `0.90`) across recall, precision, false positives, and fraud dollars saved to support a tiered action strategy (such as auto-blocking high-risk scores while routing medium-risk activity to step-up authentication).

---

## How to Run

### SQL Audit
1. Place `PS_20174392719_1491204439457_log.csv` in `data/`.
2. Ensure the file path in the `COPY` statement matches your local path (or use `\copy` in `psql`).
3. Run the SQL script against PostgreSQL:

```bash
psql -d <your_database> -f sql/payment-fraud-risk-analytics.sql
```

### Python Notebook
1. Install dependencies:

```bash
pip install numpy pandas matplotlib seaborn scikit-learn jupyterlab
```

2. Open and run `notebooks/01_fraud_modeling_and_thresholds.ipynb` from top to bottom.

---

## Key Results & Next Steps

- **Model Benchmark Summary:** Fill in your final out-of-time `PR-AUC`, `ROC-AUC`, and training times for `HistGradientBoosting`, `Random Forest`, `Logistic Regression`, and `Isolation Forest` (`[INSERT_HGB_PR_AUC]`, `[INSERT_RF_PR_AUC]`, `[INSERT_LR_PR_AUC]`, `[INSERT_ISO_PR_AUC]`).
- **Recommended Risk Policy:** Document your chosen high-risk block threshold (`[INSERT_HIGH_DOLLAR_PCT]%` fraud dollars saved, `[INSERT_HIGH_FP]` false positives) and medium-risk step-up verification threshold (`[INSERT_MED_RECALL_PCT]%` recall).
- **Next Iteration:** Add a `requirements.txt` file for reproducible environment setup and expand into the next portfolio project (B2B SaaS telemetry & retention analytics).