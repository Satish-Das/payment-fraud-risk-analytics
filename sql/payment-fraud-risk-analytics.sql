-- 1. Make sure the table exists in public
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


-- 2. Load the CSV (requires PostgreSQL server read access to the file path)
COPY transactions
FROM '/Users/satishdas/Documents/Developer/payment-fraud-risk-analytics/data/PS_20174392719_1491204439457_log.csv'
WITH (FORMAT csv, HEADER true);


-- Query 1: Fraud Concentration & Financial Exposure by Transaction Type
-- Insight: Fraud in PaySim occurs almost exclusively in TRANSFER and CASH_OUT.
SELECT 
    type,
    COUNT(*) AS total_tx,
    SUM(is_fraud) AS fraud_tx,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 4) AS fraud_rate_pct,
    SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END) AS total_fraud_exposure
FROM transactions
GROUP BY type
ORDER BY total_fraud_exposure DESC;

-- Query 2: Baseline Rule Audit (isFlaggedFraud vs. Actual Fraud)
-- Insight: The legacy static rule (flagging transfers > 200,000) misses over 99% of actual fraud.
SELECT 
    is_fraud,
    is_flagged_fraud,
    COUNT(*) AS tx_count,
    SUM(amount) AS total_volume
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY is_fraud, is_flagged_fraud
ORDER BY is_fraud DESC, is_flagged_fraud DESC;

-- Query 3: Velocity & Time-of-Day Anomaly Check (step maps to 1 hour, 744 hours = 31 days)
SELECT 
    (step % 24) AS hour_of_day,
    COUNT(*) AS total_tx,
    SUM(is_fraud) AS fraud_count,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3) AS hourly_fraud_rate_pct
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY (step % 24)
ORDER BY hour_of_day;

-- Check Total Row
SELECT COUNT(*) AS total_rows FROM transactions;
SELECT * FROM transactions LIMIT 5;


-- total_tx: Total number of transactions in that group (COUNT(*)), combining both normal and fraudulent activity.
-- legit_tx: Count of legitimate (non-fraudulent) transactions in that group, calculated where is_fraud = 0.
-- fraud_tx: Count of fraudulent transactions in that group, calculated where is_fraud = 1 (or SUM(is_fraud) since is_fraud is 0 or 1).

-- Question 1: Do Fraudsters Drain the Exact Starting Balance?
-- Checks if amount equals old_balance_orig in high-risk transfers and cash-outs.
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

-- Question 2: Do Destination Accounts Receive Rapid Bursts of Transfers?
-- Checks how often the same destination account (name_dest) appears across TRANSFER and CASH_OUT transactions.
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

-- Question 3: Do Origin Accounts Make Multiple High-Risk Moves in the Same Hour?
-- Checks same-hour (step) transaction bursts per origin account (name_orig).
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

-- Question 4 : How Much Fraud Happens Below the $200k Static Rule?
-- Shows how much fraud volume slips past high-amount static cutoffs while legitimate users also transact above those limits.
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