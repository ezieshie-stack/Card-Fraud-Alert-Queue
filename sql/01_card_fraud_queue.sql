-- Run from the project folder in DuckDB (for example DBeaver). Raw files go in raw/cards/ (see README).

-- Load both card files into one table.
-- Personal columns (names, street, date of birth, job) are left out on purpose.
CREATE TABLE card_txns AS
SELECT trans_num,
       trans_date_trans_time AS txn_time,
       cc_num                AS card_id,
       merchant,
       category,
       amt                   AS amount,
       lat, long, merch_lat, merch_long,
       is_fraud
FROM read_csv_auto([
  'raw/cards/fraudTrain.csv',
  'raw/cards/fraudTest.csv'
], union_by_name = true);

-- First look
SELECT COUNT(*)                       AS transactions,
       SUM(is_fraud)                  AS fraud,
       ROUND(100 * AVG(is_fraud), 3)  AS fraud_pct,
       COUNT(DISTINCT card_id)        AS cards,
       MIN(txn_time)                  AS first_txn,
       MAX(txn_time)                  AS last_txn
FROM card_txns;

-- Fraud by merchant category
SELECT category,
       COUNT(*)                      AS transactions,
       SUM(is_fraud)                 AS fraud,
       ROUND(100 * AVG(is_fraud), 2) AS fraud_pct
FROM card_txns
GROUP BY category
ORDER BY fraud_pct DESC;

-- Add each card's history to every transaction (window functions)
CREATE TABLE card_features AS
SELECT *,
       AVG(amount) OVER (PARTITION BY card_id ORDER BY txn_time
                         ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING)          AS card_avg_before,
       COUNT(*)    OVER (PARTITION BY card_id ORDER BY txn_time
                         RANGE BETWEEN INTERVAL 24 HOURS PRECEDING AND CURRENT ROW) AS txns_last_24h,
       HOUR(txn_time)                                                              AS hour_of_day
FROM card_txns;

-- Do fraud purchases look different from the card's normal behaviour?
SELECT is_fraud,
       COUNT(*)                                          AS transactions,
       ROUND(MEDIAN(amount), 2)                          AS median_amount,
       ROUND(MEDIAN(amount / NULLIF(card_avg_before, 0)), 1) AS median_times_card_usual,
       MEDIAN(txns_last_24h)                             AS median_txns_last_24h
FROM card_features
GROUP BY is_fraud;

-- Fraud by hour of day
SELECT hour_of_day,
       COUNT(*)                      AS transactions,
       SUM(is_fraud)                 AS fraud,
       ROUND(100 * AVG(is_fraud), 2) AS fraud_pct
FROM card_features
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Risk score per transaction (0 to 4 points)
CREATE TABLE card_scored AS
SELECT *,
       (CASE WHEN amount >= 5 * card_avg_before                 THEN 2 ELSE 0 END)
     + (CASE WHEN hour_of_day >= 22 OR hour_of_day <= 3         THEN 1 ELSE 0 END)   -- night: 10 pm up to 3:59 am
     + (CASE WHEN category IN ('shopping_net','misc_net','grocery_pos') THEN 1 ELSE 0 END) AS risk_score
FROM card_features;

-- Alert queue at each threshold: 2019 (design) vs 2020 (test)
SELECT YEAR(txn_time)                                  AS yr,
       t.min_score,
       COUNT(*)                                         AS alerts,
       ROUND(COUNT(*) / (CASE WHEN YEAR(txn_time) = 2020 THEN 366.0 ELSE 365.0 END), 1) AS alerts_per_day,  -- 2020 is a leap year
       SUM(is_fraud)                                    AS fraud_caught,
       ROUND(100 * AVG(is_fraud), 1)                    AS pct_alerts_that_are_fraud
FROM card_scored
JOIN (VALUES (4), (3), (2)) AS t(min_score) ON risk_score >= t.min_score
GROUP BY yr, t.min_score
ORDER BY yr, t.min_score DESC;

-- Dollar value: fraud caught by the score-3+ queue (2020 only)
SELECT ROUND(SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END), 0)                       AS total_fraud_dollars,
       ROUND(SUM(CASE WHEN is_fraud = 1 AND risk_score >= 3 THEN amount ELSE 0 END), 0)   AS fraud_dollars_caught,
       ROUND(100 * SUM(CASE WHEN is_fraud = 1 AND risk_score >= 3 THEN amount ELSE 0 END)
                 / SUM(CASE WHEN is_fraud = 1 THEN amount ELSE 0 END), 1)                 AS pct_dollars_caught,
       SUM(CASE WHEN is_fraud = 0 AND risk_score >= 3 THEN 1 ELSE 0 END)                  AS false_alarms
FROM card_scored
WHERE YEAR(txn_time) = 2020;

-- Export 1: the trade-off at each threshold (2020 test year; 2020 has 366 days)
COPY (
  SELECT t.min_score                                                             AS min_score,
         ROUND(COUNT(*) FILTER (WHERE s.risk_score >= t.min_score) / 366.0, 1)   AS alerts_per_day,
         ROUND(100.0 * COUNT(*) FILTER (WHERE s.is_fraud = 1 AND s.risk_score >= t.min_score)
                     / COUNT(*) FILTER (WHERE s.is_fraud = 1), 1)                AS pct_fraud_cases_caught,
         ROUND(100.0 * SUM(s.amount) FILTER (WHERE s.is_fraud = 1 AND s.risk_score >= t.min_score)
                     / SUM(s.amount) FILTER (WHERE s.is_fraud = 1), 1)           AS pct_fraud_dollars_caught,
         ROUND(100.0 * AVG(s.is_fraud) FILTER (WHERE s.risk_score >= t.min_score), 1) AS pct_alerts_that_are_fraud
  FROM card_scored s
  CROSS JOIN (VALUES (4), (3), (2), (1)) AS t(min_score)
  WHERE YEAR(s.txn_time) = 2020
  GROUP BY t.min_score
  ORDER BY t.min_score DESC
) TO 'data/threshold_tradeoff.csv' (HEADER);

-- Export 2: fraud rate by hour of day
COPY (
  SELECT hour_of_day, COUNT(*) AS transactions, SUM(is_fraud) AS fraud,
         ROUND(100 * AVG(is_fraud), 2) AS fraud_pct
  FROM card_features GROUP BY hour_of_day ORDER BY hour_of_day
) TO 'data/fraud_by_hour.csv' (HEADER);

-- Export 3: fraud rate by category
COPY (
  SELECT category, COUNT(*) AS transactions, SUM(is_fraud) AS fraud,
         ROUND(100 * AVG(is_fraud), 2) AS fraud_pct
  FROM card_txns GROUP BY category ORDER BY fraud_pct DESC
) TO 'data/fraud_by_category.csv' (HEADER);