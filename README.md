# Payment Fraud & Behavioral Risk Analytics

## About Project & Description

Mobile money platforms process millions of daily transactions where fraudulent account takeovers move rapidly across accounts, while legitimate high-value transfers require uninterrupted execution. Traditional fraud systems often rely on static, single-threshold dollar rules—creating a costly operational dilemma: **setting thresholds too high leaves billions in fraud undetected, while setting them too low triggers false-positive blocks that frustrate legitimate customers**.

This project delivers an end-to-end financial risk analytics solution built on **6,362,620 PaySim mobile money transactions** spanning **31 days (744 hourly steps)** and **$12,056,415,427.84 in total fraud exposure**. Working across three integrated analytical phases—**PostgreSQL risk auditing**, **Python behavioral machine learning**, and an **Executive Tableau Dashboard**—the project proves that pre-transaction behavioral signals outperform legacy static rules, closing a **99.81% detection gap** and preventing **99.99% of fraud dollars with zero false positives** under chronological out-of-time validation.

### Core Business Objectives
- **Quantify & Isolate Risk Exposure:** Identify exactly which payment channels and operating hours drive financial fraud losses.
- **Audit Legacy Controls:** Measure how effectively existing static dollar-threshold rules intercept actual fraud.
- **Prevent Leakage in Risk Scoring:** Build predictive behavioral models strictly from pre-transaction attributes available prior to settlement, validated chronologically to mirror real-world deployment.
- **Calibrate Actionable Risk Policy:** Evaluate score thresholds across recall, precision, customer friction (false positives), and fraud dollars saved to support automated blocking and step-up verification tiers.

---

## Repository Structure

```text
payment-fraud-risk-analytics/
├── dashboard_and_dashboard_data/
│   ├── 01_channel_hourly_summary.csv
│   ├── 02_model_benchmark.csv
│   ├── 03_threshold_tradeoffs.csv
│   └── Payment Fraud & Behavioral Risk Analytics — Executive Dashboard.twb
├── data/
│   └── PS_20174392719_1491204439457_log.csv
├── notebooks/
│   └── 01_fraud_modeling_and_thresholds.ipynb
├── sql/
│   └── payment-fraud-risk-analytics.sql
├── .gitignore
├── Link_of _Data_set.py
└── README.md
```

---

## Phase 1: Exploratory Risk Audit & Hypothesis Testing (SQL / PostgreSQL)

**Artifact:** [sql/payment-fraud-risk-analytics.sql](sql/payment-fraud-risk-analytics.sql)

Phase 1 establishes a relational audit foundation in PostgreSQL (`transactions` table) to validate data completeness, pinpoint where fraud concentrates, benchmark legacy rules, and formulate behavioral hypotheses prior to modeling.

### Analytical Breakdown & Key Findings

1. **Schema Standardization & Data Integrity**
   - Structured all 11 transaction attributes—time step (`step`), channel (`type`), transaction amount (`amount`), origin and destination account identifiers, pre- and post-transaction balances, ground-truth fraud labels (`is_fraud`), and legacy static rule flags (`is_flagged_fraud`).
   - Confirmed complete ingestion of **6,362,620 transactions** with zero missing values.

2. **Channel Exposure Concentration**
   - Evaluated transaction volume, fraud count, fraud rate, and financial exposure across all five channels (`TRANSFER`, `CASH_OUT`, `CASH_IN`, `DEBIT`, and `PAYMENT`).
   - **Finding:** **100% of fraud (8,213 cases and $12.06B in exposure)** occurs exclusively in **`TRANSFER`** (4,097 cases / $6.07B / 50.32% dollar share) and **`CASH_OUT`** (4,116 cases / $5.99B / 49.68% dollar share). `CASH_IN`, `DEBIT`, and `PAYMENT` register zero fraud cases, narrowing the active risk monitoring surface to **2,770,409 high-risk transactions** (0.30% fraud rate).

3. **Legacy Static Rule Audit (`is_flagged_fraud`)**
   - Cross-tabulated confirmed fraud against the legacy static rule (which flags `TRANSFER` transactions exceeding $200,000).
   - **Finding:** The static rule caught only **16 out of 8,213** actual fraud transactions—a **0.19% catch rate**—missing **99.81%** of fraud volume.

4. **Time-of-Day Anomaly Profiling**
   - Mapped hourly steps into 24-hour operating cycles (`step % 24`) to measure intraday risk shifts across `TRANSFER` and `CASH_OUT`.
   - **Finding:** Fraud probability surges sharply during off-peak overnight hours (**3:00 AM – 6:00 AM**), peaking around 4:00–5:00 AM at **~71% on `TRANSFER`** and **~50% on `CASH_OUT`**, compared to **<1%** during normal daytime hours.

5. **Behavioral Hypothesis Validation**
   - **Exact Balance Draining:** Measured how often fraudulent transactions empty the sender's entire pre-transaction balance compared to legitimate transactions.
   - **Counterparty Clustering & Velocity Bursts:** Analyzed repeated incoming flows to high-frequency destination accounts and same-hour transaction bursts per origin account to surface automated cash-out patterns.
   - **Static Cutoff Trade-Offs:** Bucketed transactions across `< $50k`, `$50k–$200k`, and `>= $200k` to quantify how much fraud occurs below static cutoffs while legitimate customers transact above them.

---

## Phase 2: Feature Engineering, Out-of-Time ML Modeling & Threshold Optimization (Python / Jupyter Notebook)

**Artifact:** [notebooks/01_fraud_modeling_and_thresholds.ipynb](notebooks/01_fraud_modeling_and_thresholds.ipynb)

Phase 2 operationalizes the SQL audit findings into a leakage-free machine learning workflow using `pandas`, `numpy`, `matplotlib`, and `scikit-learn`.

### Analytical Breakdown & Key Findings

1. **Risk Surface Filtering & Target Leakage Prevention**
   - Scoped modeling strictly to the **2,770,409 `TRANSFER` and `CASH_OUT` records** where fraud occurs.
   - Removed post-transaction settlement balances (`newbalanceOrig`, `newbalanceDest`) so every feature uses exclusively pre-authorization information available before a payment completes.

2. **Pre-Transaction Behavioral Feature Engineering (12 Signals)**
   - **Temporal & Channel Features:** Time progression (`step`), hour-of-day cycle (`hour_of_day`), and transfer channel indicator (`is_transfer`).
   - **Amount & Balance Dynamics:** Transaction size (`amount`), starting origin and destination balances (`oldbalanceOrg`, `oldbalanceDest`), transaction-to-balance ratio (`amount_to_orig_bal_ratio`), exact starting-balance drain flag (`is_exact_balance_drain`), and insufficient-balance indicator (`orig_insufficient_bal`).
   - **Account & Velocity Indicators:** Merchant destination indicator (`dest_is_merchant`) plus same-hour origin and destination transaction velocity counts (`orig_hourly_tx_count`, `dest_hourly_tx_count`).

3. **Chronological Out-of-Time Train / Test Validation**
   - Replaced random sampling with a strict chronological cutoff at **Day 21 (hour 504)** to prevent future data leakage:
     - **Training Set (Days 1–21, `step <= 504`):** 2,646,363 transactions (5,621 fraud cases; 0.2124% fraud rate).
     - **Out-of-Time Test Set (Days 22–31, `step > 504`):** 124,046 transactions (2,592 fraud cases; 2.0895% fraud rate).

4. **Multi-Model Benchmarking (Out-of-Time Performance)**
   - Ranked models using **PR-AUC** (primary metric for imbalanced fraud detection), **ROC-AUC**, and training runtime:
     - **Random Forest:** `1.0000` PR-AUC | `1.0000` ROC-AUC | `58.61s` training time
     - **HistGradientBoosting:** `0.9996` PR-AUC | `0.9996` ROC-AUC | `2.14s` training time
     - **Logistic Regression (Scaled + Balanced):** `0.9996` PR-AUC | `0.9996` ROC-AUC | `3.10s` training time
     - **Isolation Forest (Unsupervised):** `0.7402` PR-AUC | `0.9914` ROC-AUC | `7.20s` training time
   - **Model Selection Insight:** Supervised behavioral classifiers strongly outperform unsupervised anomaly scoring, and **`HistGradientBoosting`** provides near-perfect discrimination (`0.9996` PR-AUC) ~27x faster than Random Forest.

5. **Feature Importance & Threshold Trade-Off Calibration**
   - **Dominant Risk Driver:** Permutation importance on out-of-time test data confirmed **`is_exact_balance_drain`** (`0.8529` mean PR-AUC drop when removed) is the primary predictor of fraud, supported by `amount` (`0.0279`), `oldbalanceOrg` (`0.0262`), and `amount_to_orig_bal_ratio` (`0.0056`).
   - **Threshold Evaluation (`0.10`, `0.25`, `0.50`, `0.75`, `0.90`):** Across all five decision thresholds, `HistGradientBoosting` detected **2,591 out of 2,592** out-of-time fraud cases (**99.96% recall**, **100.00% precision**, **99.99% fraud dollars saved**) with **0 false positives blocked**, validating clean risk score separation for tiered auto-block and step-up authentication workflows.

6. **Dashboard Summary Export**
   - Exported three summarized datasets into `dashboard_and_dashboard_data/` (`01_channel_hourly_summary.csv`, `02_model_benchmark.csv`, and `03_threshold_tradeoffs.csv`) to power downstream BI reporting.

---

## Phase 3: Executive Visualization & Decision Dashboard (Tableau)

**Primary Artifact:** [dashboard_and_dashboard_data/Payment Fraud & Behavioral Risk Analytics — Executive Dashboard.twb](dashboard_and_dashboard_data/Payment%20Fraud%20%26%20Behavioral%20Risk%20Analytics%20%E2%80%94%20Executive%20Dashboard.twb)

Phase 3 consolidates the SQL baseline audit and Python ML evaluation metrics into an executive Tableau workbook designed for Fraud Operations, Risk Strategy, and Leadership teams.

### Dashboard Panels & Business Insights

1. **Executive Fraud Risk Scorecard — Baseline Exposure & Static Rule Gap**
   - Highlights headline portfolio risk metrics: **$12,056,415,427.84** in fraud dollars, **8,213** fraudulent transactions, **0.30%** fraud rate within `TRANSFER` and `CASH_OUT`, and the **0.19%** static rule catch rate.

2. **Off-Peak Fraud Surge (`0–23` Hour Trend)**
   - Tracks hourly fraud rates across `TRANSFER` and `CASH_OUT`, visualizing the steep overnight escalation between **3:00 AM and 6:00 AM** (~71% transfer risk and ~50% cash-out risk at 4:00–5:00 AM vs. <1% during daytime hours) to guide time-of-day risk rules and operations coverage.

3. **Out-of-Time Model Comparison (PR-AUC)**
   - Benchmarks supervised classifiers (`Random Forest` at `1.0000`, `HistGradientBoosting` at `0.9996`, `Logistic Regression` at `0.9996`) against unsupervised `Isolation Forest` (`0.7402`) on chronological test data (`step > 504`), demonstrating the ROI of behavioral gradient boosting.

4. **Threshold Trade-Off Analysis (`0.10–0.90`)**
   - Dual-axis operational view pairing **Fraud Dollars Saved (%)** (`99.99%`) against **False Positives Blocked** (`0`) across risk thresholds from `0.10` to `0.90`, illustrating how behavioral scoring eliminates customer friction while capturing virtually all financial loss.

---

## Key Strategic Takeaways & Dataset Reference

- **Why Behavioral Modeling Wins:** Replacing static dollar rules (`0.19%` catch rate) with pre-transaction balance-drain, ratio, and temporal features enables near-complete fraud capture (`99.99%` dollars saved) without blocking legitimate users (`0` false positives on out-of-time evaluation).
- **Recommended Deployment Policy:** Apply a tiered risk policy—automatically blocking high-confidence scores while routing borderline alerts to step-up OTP verification, with heightened monitoring during **3:00 AM – 6:00 AM**.
- **Dataset Source:** PaySim synthetic mobile money dataset referenced in [Link_of _Data_set.py](Link_of%20_Data_set.py) (`https://www.kaggle.com/datasets/ealaxi/paysim1`). The raw CSV (`PS_20174392719_1491204439457_log.csv`) is stored locally under `data/` and excluded from Git via [.gitignore](.gitignore).
