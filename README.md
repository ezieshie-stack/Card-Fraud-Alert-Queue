# Card Fraud Alert Queue: Flagging the Most Fraud a Team Can Actually Review

I built a three-signal risk score in SQL on 1.85 million simulated card transactions. Reviewing about 25 alerts a day,
it flags 78% of fraud dollars in a year the rules were never designed on.

![Fraud Alert Queue dashboard](docs/dashboard.png)

**Dashboard:** [Fraud Alert Queue on Tableau Public](https://public.tableau.com/views/FraudAlertQueue/FraudAlertQueue)

| Transactions | Fraud | Signals | Recommended queue (2020 test year) | Fraud dollars flagged |
|---|---|---|---|---|
| 1,852,394 over 2 years, 999 cards | 9,651 (0.52%) | Unusual amount for the card, night, risky category | Score 3+: about 25 alerts a day, 1 in 4 is fraud | $1.83M of $2.35M (77.9%) |

## The problem

Only about 1 in 190 card transactions here is fraud, so flagging at random gives a team almost nothing but false
alarms, and flagging everything is impossible. A fraud team needs a short daily review list that flags as much fraud,
and as many fraud dollars, as possible for the hours it has. The questions were: which signals really separate fraud,
and where should the alert threshold sit?

## What I did

1. **Tested the data before trusting it.** I first used PaySim, the dataset behind the original version of this
   project. Its rules could not work there (no customer makes more than 3 transactions, 97.8% of transactions are over
   $1,000, and no fraud goes to merchants), and one simulator quirk gave the answer away: 97.8% of fraud emptied the
   account, while not one of 2.76 million normal transfers and cash-outs did. A rule that perfect would teach nothing about real
   trade-offs, so I switched datasets ([sql/00_paysim_check.sql](sql/00_paysim_check.sql)).
2. **Loaded only what the work needs.** Names, street addresses, dates of birth and jobs were left out at load.
3. **Compared every purchase with that card's own history** using window functions: the card's average spend before
   this purchase, and its number of purchases in the previous 24 hours.
4. **Found the signals:** amount against the card's usual spend, time of day, and merchant category.
5. **Built a 0 to 4 point risk score** (2 points for an amount 5 times or more the card's usual, 1 for night, 10 pm to just before 4 am,
   1 for a risky category). Designed on 2019, tested on 2020 so the result is not a coincidence.
6. **Sized the queue** at each threshold: alerts a day, fraud cases flagged, fraud dollars flagged, false alarms.
7. **Built the dashboard** in Tableau Public from three small result files ([data/](data/)).

All SQL: [sql/01_card_fraud_queue.sql](sql/01_card_fraud_queue.sql).

## The result

| Finding | Evidence |
|---|---|
| Fraud is far bigger than the card's usual spend | Median fraud purchase is 5.3 times that card's earlier average (normal purchases: 0.7 times); $390 vs $47 |
| Night is the riskiest time | 10 pm to just before 4 am: 85% of fraud in 23% of transactions; fraud rate 1.3% to 2.6% an hour vs about 0.1% in the day |
| Three categories carry most fraud | Online shopping, online misc and in-store grocery: 58% of fraud in 22% of transactions |
| Spending bursts do not help here | Purchases in the previous 24 hours: median 5 for fraud vs 4 for normal |
| The score holds on new data | Score 3+: 2,471 fraud cases flagged in 2019 (design), 2,327 in 2020 (test), with 25% of alerts being fraud both years |

**The trade-off (2020 test year):**

| Review every transaction scoring | Alerts a day | Fraud cases flagged | Fraud dollars flagged | Alerts that are fraud |
|---|---|---|---|---|
| 4 | 7.8 | 35.0% | 51.8% | 54.5% |
| **3 or more (recommended)** | **25.2** | **52.5%** | **77.9%** | **25.3%** |
| 2 or more | 204.1 | 69.6% | 93.4% | 4.1% |
| 1 or more | 1,004.9 | 95.4% | 99.2% | 1.1% |

**Recommendation:** review every transaction scoring 3 or more, about 25 a day. It flags $1.83M of the $2.35M lost to
fraud in 2020. Going to score 2 would add 15 points of fraud dollars but multiply the workload by 8, with 24 of every
25 alerts a false alarm.

## Key decisions and why

**Score 3+, not the highest share of fraud flagged.** A queue only works if the team can clear it every day. 25 alerts a day is a
realistic load; 204 is not, and a backlog means fraud is found after the money has gone.

**Fraud dollars, not only fraud cases.** The queue flags 53% of fraud cases but 78% of fraud dollars, because the
strongest signal finds the expensive fraud. The money is what the business loses.

**The card's own history, not one fixed amount.** $500 is normal for one customer and alarming for another. Comparing
each purchase with the same card's earlier average (never including the purchase itself) picks that up.

**Rules a person can explain.** Every alert comes with its reasons (big for this card, at night, risky category), which
an analyst needs when calling a customer or blocking a card.

**Dropped PaySim instead of reporting its 98% result.** A rule with zero false alarms does not exist in real banking.
Reporting it would have overstated what the analysis shows.

## Limits

- **Simulated data.** The transactions were generated with the Sparkov simulator, not taken from a real bank, so the
  exact rates will differ on real data. The method (card history, threshold sizing, a fair test year) carries over.
- **Flagged does not mean stopped.** A flagged transaction is one put in front of a reviewer. The figures assume an
  analyst confirms the fraud once it is in the queue. Nothing here measures money recovered or prevented.
- **About 19 false alarms a day** (6,881 in 2020) at the recommended threshold. That is normal for a fraud queue, but
  each one is a customer who may get a call.
- **New cards have no history**, so their first purchase cannot score on the amount signal.

## Data

[Credit Card Transactions Fraud Detection Dataset](https://www.kaggle.com/datasets/kartik2112/fraud-detection)
(Kartik Shenoy, Kaggle), generated with the Sparkov Data Generation tool by Brandon Harris. Licence: CC0 Public Domain.
1 January 2019 to 31 December 2020. The data is simulated; this is a portfolio project on public data, not client work.

## My role

Independent project. I tested the original dataset and rules, chose the signals and the score, ran the analysis in SQL,
set the score-3 threshold and built the dashboard.

## Technical detail

| Step | Tool | File |
|---|---|---|
| Dataset check (why PaySim was dropped) | DuckDB SQL (DBeaver) | `sql/00_paysim_check.sql` |
| Load, card history (window functions), signals, score, threshold sizing, exports | DuckDB SQL (DBeaver) | `sql/01_card_fraud_queue.sql` |
| Dashboard data | CSV | `data/threshold_tradeoff.csv`, `data/fraud_by_hour.csv`, `data/fraud_by_category.csv` |
| Dashboard | Tableau Public | link above |

Window functions used: `AVG(amount) OVER (PARTITION BY card_id ORDER BY txn_time ROWS BETWEEN UNBOUNDED PRECEDING AND
1 PRECEDING)` for the card's earlier average, and `COUNT(*) OVER (... RANGE BETWEEN INTERVAL 24 HOURS PRECEDING AND
CURRENT ROW)` for spending bursts.

To reproduce: download both CSV files from Kaggle into `raw/cards/`, open DuckDB in the project folder and run
`sql/01_card_fraud_queue.sql` from the top. The raw files (500 MB, with simulated personal details) and the database
are not stored in this repository.
