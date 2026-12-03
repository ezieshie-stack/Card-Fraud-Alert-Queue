-- Dataset check (PaySim). Not part of the final analysis: it shows why this dataset was dropped (see README).
-- Raw file goes in raw/paysim/.

-- Load the PaySim file into a table (takes about 20-40 seconds)
CREATE TABLE transactions AS
SELECT * FROM read_csv_auto('raw/paysim/PS_20174392719_1491204439457_log.csv');

-- How many transactions, how many are fraud, over how many hours
SELECT COUNT(*)                     AS total_transactions,
       SUM(isFraud)                 AS fraud_transactions,
       ROUND(100 * AVG(isFraud), 3) AS fraud_pct,
       MIN(step)                    AS first_hour,
       MAX(step)                    AS last_hour
FROM transactions;

-- Fraud by transaction type
SELECT type,
       COUNT(*)                     AS transactions,
       SUM(isFraud)                 AS fraud,
       ROUND(100 * AVG(isFraud), 3) AS fraud_pct
FROM transactions
GROUP BY type
ORDER BY fraud DESC;

-- Why the old rules fail
SELECT
  (SELECT MAX(n) FROM (SELECT nameOrig, COUNT(*) AS n
                       FROM transactions GROUP BY nameOrig))      AS max_txns_per_customer,
  ROUND(100 * AVG(CASE WHEN amount >= 1000 THEN 1 ELSE 0 END), 1)  AS pct_over_1000,
  SUM(CASE WHEN isFraud = 1 AND nameDest LIKE 'M%' THEN 1 ELSE 0 END) AS fraud_to_merchants
FROM transactions;

-- Does fraud empty the account? (TRANSFER and CASH_OUT only)
SELECT isFraud,
       COUNT(*)                                                              AS transactions,
       ROUND(100 * AVG(CASE WHEN amount = oldbalanceOrg THEN 1 ELSE 0 END), 1) AS pct_emptied_account
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY isFraud
ORDER BY isFraud;

-- Fraud by hour of day (TRANSFER and CASH_OUT only)
SELECT step % 24                     AS hour_of_day,
       COUNT(*)                      AS transactions,
       SUM(isFraud)                  AS fraud,
       ROUND(100 * AVG(isFraud), 2)  AS fraud_pct
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Alert queue: two signals combined (TRANSFER and CASH_OUT only)
SELECT amount = oldbalanceOrg                AS emptied_account,
       step % 24 BETWEEN 1 AND 6            AS night_1am_to_6am,
       COUNT(*)                             AS transactions,
       SUM(isFraud)                         AS fraud,
       ROUND(COUNT(*) / 31.0, 1)            AS per_day
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT')
GROUP BY emptied_account, night_1am_to_6am
ORDER BY emptied_account, night_1am_to_6am;