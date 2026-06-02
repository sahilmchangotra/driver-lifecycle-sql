# 🚗 Driver Lifecycle Analysis — Chicago TNP Dataset

**End-to-end SQL analytics portfolio | 11.4M driver records | 14 question blocks | Chicago ride-hailing platform**

Sahil Changotra · The Hague, Netherlands · 2026

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-DataGrip-336791)](https://github.com/sahilmchangotra/driver-lifecycle-sql)
[![Status](https://img.shields.io/badge/Status-Complete-brightgreen)](https://github.com/sahilmchangotra/driver-lifecycle-sql)
[![Dataset](https://img.shields.io/badge/Dataset-Chicago%20Open%20Data-orange)](https://data.cityofchicago.org)

---

## 📌 What This Project Is

This repository contains SQL analysis across 14 blocks written against the **City of Chicago Transportation Network Provider (TNP) dataset** — a government-collected record of every ride-hailing driver, vehicle, and trip on Chicago's licensed platforms from February 2015 to March 2026.

Every question is framed as a real business request from **Lars Visser, Head of Driver Operations EMEA** — mirroring how operations analytics teams work at companies like Uber and Lyft. The project covers driver lifecycle management, fleet health, fare economics, peak hour utilisation, and platform growth — the exact problems ride-hailing operations analysts solve day to day.

**Target roles:** Data Analyst · Operations Analyst · Product Analyst · The Hague / Amsterdam / Netherlands

---

## 🗂️ Dataset Overview

| Table | Source | Rows | Coverage | Download |
|---|---|---|---|---|
| `tnp_drivers_clean` | City of Chicago Open Data Portal | 11,464,460 | Feb 2015 – Mar 2026 | [Drivers dataset](https://data.cityofchicago.org/Transportation/Transportation-Network-Providers-Drivers/j6wf-834c) |
| `tnp_vehicles` | City of Chicago Open Data Portal | 12,567,091 | Mar 2015 – Mar 2026 | [Vehicles dataset](https://data.cityofchicago.org/Transportation/Transportation-Network-Providers-Vehicles/bc6b-sq4u) |
| `tnp_trips` | City of Chicago Open Data (Socrata API) | 500,000 | Jan 4, 2023 | [Trips API](https://data.cityofchicago.org/resource/n26f-ihde.csv?$where=trip_start_timestamp>='2023-01-01T00:00:00'AND%20trip_start_timestamp<'2023-04-01T00:00:00'&$limit=500000) |

**Trips API command used to pull data:**
```
https://data.cityofchicago.org/resource/n26f-ihde.csv?$where=trip_start_timestamp>='2023-01-01T00:00:00'AND trip_start_timestamp<'2023-04-01T00:00:00'&$limit=500000
```

**Important:** The dataset is anonymised — no `driver_id` links drivers to individual trips. All driver analysis is at **cohort level** (grouped by signup month). This is a real-world data architecture constraint that shapes every analysis decision in this project.

---

## ⚠️ Critical SQL Rules Applied Throughout

| Rule | Why |
|---|---|
| `GROUP BY + SUM()` before window functions on drivers table | Multiple rows per cohort+month break ROW_NUMBER and streak calculations |
| Integer month arithmetic instead of `INTERVAL` for streaks | `INTERVAL '1 month'` overflows for large ROW_NUMBER values (134 months) |
| `NULLIF(number_of_trips, '')::INT` on vehicles table | `number_of_trips` stored as empty string, not NULL — direct cast errors |
| `TO_DATE(month_reported \|\| '-01', 'YYYY-MM-DD')` | Dates stored as `YYYY-MM` text — must append day before casting |
| `MAX(month_reported)` not `CURRENT_DATE` for recency | Historical dataset — system clock gives wrong age calculations |
| `NULLIF(denominator, 0)` always | Prevents divide-by-zero on sparse cohort months |
| Window functions in CTE, filter in outer query | LAG/NTILE/ROW_NUMBER must complete before WHERE filtering |
| `FILTER(WHERE)` not CASE WHEN for conditional aggregation | Cleaner, more readable, and correctly handles NULLs |

---

## 📁 Repository Structure

```
driver-lifecycle-sql/
├── queries/
│   ├── block_01_04_activation_engagement_churn.sql      ← Blocks 1–4
│   ├── block_05_09_retention_loyalty_simulation.sql     ← Blocks 5–9
│   ├── block_10_12_fare_vehicle_peak.sql                ← Blocks 10–12
│   └── block_13_14_geography_simulation.sql             ← Blocks 13–14
└── README.md
```

---

## 📦 SQL Question Blocks — Complete

### Block 1 · Activation Funnel
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Data cleaning, cohort structure audit, activation lag calculation, and platform-wide cohort growth tracking.

**Key findings:**
- Dataset is structured at cohort level — activation lag = 0 for all cohorts by data design
- Individual driver activation funnels require driver-level trip data (driver_id not available in public dataset)
- 134 distinct cohort generations active simultaneously by Mar 2026
- Clean table: 11,464,460 rows retained (97.5%) after removing pre-launch, negative lag, and null-trip records

**Concepts:** `DATE_TRUNC` · Multi-condition `WHERE` cleaning · CTE for first active month · Activation lag arithmetic

---

### Block 2 · Engagement Tiers
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Monthly NTILE segmentation of cohorts by trip volume to identify high-engagement patterns.

**Key findings:**
- Tier 4 (top 25%) consistently peaks in **March** — seasonal post-winter demand recovery, not random
- Tier 1 avg_trips = 0 every single month — large permanently inactive cohort population
- March 2022 produced the highest single Tier 4 avg (302 trips), stabilised ~275 post-2023

**Concepts:** `NTILE(4) PARTITION BY month_reported` · `FILTER(WHERE)` for tier aggregation · `ORDER BY avg_trips DESC`

---

### Block 3 · Consecutive Active Month Streaks
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Gaps-and-islands analysis to identify unbroken cohort activity streaks across 134 months.

**Key findings:**
- Every cohort from Feb 2015 has been continuously active with **zero gaps** through Mar 2026
- Feb 2015 cohort = 134 consecutive months — the platform has never lost an entire cohort generation
- This is cohort-level survival — individual driver churn exists but cannot be measured without driver_id

**Concepts:** Gaps-and-islands `ROW_NUMBER` subtraction · Integer month conversion `(YEAR * 12 + MONTH) - rn` · `GROUP BY + SUM` pre-aggregation to fix duplicate rows

---

### Block 4 · Churn Detection
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Month-over-month churn and reactivation tracking using cohort spine + LAG pattern.

**Key findings:**
- Cohort-level churn is effectively **zero** across 11 years
- Only exception: Apr 2020 COVID cohort had 2 inactive months in 2023
- Individual driver churn requires driver_id — not measurable from this public dataset

**Concepts:** `CROSS JOIN` cohort spine generation · `LEFT JOIN` for gap detection · `LAG` for is_active comparison · `FILTER(WHERE bucket IN (...))` classification

---

### Block 5 · Cohort Retention Curve
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Retention curve measuring trip volume at months 3, 6, 12, 24 relative to peak volume per cohort.

**Key findings:**
- Stable decay curve: M3 ~65% · M6 ~42% · M12 ~22% · M24 ~10%
- COVID cohorts (Mar–Apr 2020) retained at 88–94% at M3 — only committed drivers joined during lockdown
- May 2023 cohort shows anomalous 3.17M peak vs ~700K neighbours — data spike, flagged before presenting

**Concepts:** Integer month offset calculation · `FILTER(WHERE months_since_signup = N)` pivot · `HAVING MAX(months) >= 24` completeness filter

---

### Block 6 · Multi-Platform Loyalty
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Comparison of exclusive vs multi-app (competitor platform) driver productivity.

**Key findings:**
- Multi-apping is near-universal — **98–100%** of cohorts every month
- Multi-app drivers do **30–50% MORE trips** than exclusive drivers (Mar 2022: exclusive 124 vs multiapp 199)
- Multi-app drivers are high-volume professionals, not split-attention casuals
- Recommendation: don't try to convert them to exclusivity — focus on keeping them active

**Concepts:** `BOOLEAN` filter (`= true` / `= false` without quotes) · `AVG FILTER` for segment comparison · `COUNT(DISTINCT driver_start_month)`

---

### Block 7 · Employment Type Retention
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

YoY productivity comparison between NULL-classified (pre-2020) and Independent Contractor (post-2020) drivers.

**Key findings:**
- NULL-classified dominated 2015–2019 with strong growth: +34% in 2016, +17% in 2017
- Independent Contractor classification appeared 2020 — Chicago regulatory change, not platform decision
- -10.9% trip drop in 2020 = COVID, not classification effect
- Gradual decline 2022→2025 = market saturation (more cohorts, same demand pool), NOT a loyalty problem

**Concepts:** `COALESCE` for NULL labelling · `LAG PARTITION BY employment_classification` for YoY · `ROUND` safe division

---

### Block 8 · City Level Driver Engagement
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Top 10 cities by total trips with grand total row and platform-wide percentage share.

**Key findings:**
- Chicago = **57.2%** of all 787M platform trips — extreme single-city concentration risk
- Suburban performance gap is a **demand density problem, not a driver quality problem**: Skokie (152 avg) vs Aurora (70 avg) reflects proximity to Chicago, not driver skill
- March = Chicago peak month — seasonal post-winter recovery confirmed at city level
- Recommendation: build suburb-specific benchmarks; city-level benchmarks misclassify suburban drivers

**Concepts:** `ROLLUP` for grand total · `SUM(SUM()) OVER()` for platform-wide pct · `RANK() OVER NULLS LAST` · `COALESCE` for Grand Total label · `ROLLUP + window function` conflict fix

---

### Block 9 · Interview Simulation *(4 questions, timed, no hints)*
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Four cold questions under time pressure simulating a live technical interview.

**Key findings:**
- Chicago peaked Mar 2019 (5.5M trips); suburban cities peak in different months — different demand drivers
- Three alert-level MoM drops in 11 years: Apr 2018 (-33% unknown), Mar 2020 (-41.6% COVID), Apr 2020 (-71% COVID)
- Declining avg_months_active in newer cohorts is **right-censoring**, not loyalty decline — 2024 cohort tracks at same 96% activity rate as 2015 when adjusted for observation window
- 101 cohorts show recent trip declines; actionable cases = 2020–2022 cohorts at 20–23% drops

**Concepts:** Top-N + `JOIN` to filter + window function within filtered set · Running total with MoM alert flag · Right-censoring identification · `ROW_NUMBER DESC` for reverse ranking

---

### Block 10 · Fare & Distance Analysis
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Platform-wide trip profile, fare distribution, solo vs shared economics, and hourly fare patterns.

**Key findings:**
- Average trip: 16 min · 7.28 miles · $18.82 fare · $24.49 total
- 70% zero-tip rate = cash recording artefact, not passenger behaviour
- Shared trips: drivers cover **74% more distance** for **7% less fare** at **74% worse per-mile rate** ($1.78 vs $6.94) — drivers are right to resist pooling
- Late night (00–01) generates $20–33 avg fare on short trips — surge pricing on nightlife demand
- Daytime hours show lower fare-per-mile despite high volume — shared trip concentration likely contributor

**Concepts:** `NTILE` fare buckets · `CASE WHEN shared_trip_match + trips_pooled` classification · `SUM(COUNT(*)) OVER()` for pct · `EXTRACT(HOUR FROM timestamp::TIMESTAMP)`

---

### Block 11 · Vehicle Type Performance
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Fleet make analysis, vehicle age productivity curves, inspection compliance, and hybrid vs non-hybrid comparison.

**Key findings:**
- Toyota = **25%** of all platform trips, 3x nearest competitor (Nissan), most productive per active month (153 avg vs 114)
- Fleet productivity peaks at **3–6 year vehicle age** (129 avg trips/month) — the sweet spot
- Older vehicle (10+) drivers are most platform-loyal: **16% multi-app vs 23%** for newer vehicles
- Hybrid vehicles deliver **41% higher productivity** (161 vs 114), newer fleet, 91% compliant vs 78% non-hybrid
- Prius case: highest trip volume model, avg fleet age 2013 (12 years old), 98.61% compliance — fuel savings drive loyalty to ageing vehicles
- `vehicle_count` is approximate — no vehicle_id in dataset; concatenated surrogate key used

**Concepts:** `ILIKE '%hybrid%'` detection · `CROSS JOIN ref` for MAX year anchor · `TO_DATE` text conversion · Surrogate key via string concatenation · `NULLIF(number_of_trips, '')::INT`

---

### Block 12 · Peak Hour Utilisation
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

24-hour demand classification, solo vs shared split at Peak hours, and trip duration predictability analysis.

**Key findings:**
- Two distinct Peak windows: **evening (15–18)** = high volume, moderate fares ($14–16); **late night (0–1)** = premium fares ($20–33) from nightlife surge pricing
- Pooling is **effectively dead at peak** — 97–98% solo across all Peak hours
- Shared trips take 28 min vs 14–18 min solo during peak — driver accepts worse economics for twice the time
- Daytime (05–17) = Unpredictable: P25 9 min to P75 24 min spread — mixed trip types prevent earnings forecasting
- Off-Peak to Shoulder transition (07–09, 19–22) = scheduling risk; drivers logging off create wait time spikes

**Concepts:** `NTILE` for Peak/Shoulder/Off-Peak · Separate hourly totals CTE before trip-type breakdown · `PARTITION BY hour_of_day` for within-hour pct · `PERCENTILE_CONT` for P25/P50/P75

---

### Block 13 · Driver Quality by Geography
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA

Community area performance profiling, top corridor flow analysis, and cross-table join assessment.

**Key findings:**
- Community area 8 (Chicago Loop) = 67,277 trips, appears in 10 of 15 top corridors
- High Volume zones earn $6–14/mile vs Low Volume at $2.60–$3.42/mile
- O'Hare Airport (area 76) = structural outlier ($36.71 avg fare, $2.22/mile) — long-haul economics require separate analysis
- 40,131 trips (8% of dataset) have no pickup community area — flag before regulatory reporting
- **Data integrity finding:** `tnp_drivers_clean` and `tnp_trips` share no common key — the requested driver vintage vs fare analysis cannot be completed honestly. Flagged to stakeholder rather than producing misleading output

**Concepts:** `COALESCE` for unknown zones · `NTILE` volume tier · Same-zone vs Cross-zone `CASE WHEN` · Knowing when **not** to run a query

---

### Block 14 · Advanced Interview Simulation *(4 questions, timed, no hints)*
**Stakeholder:** Lars Visser — Head of Driver Operations EMEA (regulatory meeting preparation)

Four cold questions combining drivers, vehicles, and trips tables under time pressure.

**Key findings:**
- No Critical months (MoM drop >20%) in last 24 months — platform oscillating but structurally stable
- Active cohorts grew 111→134 but total trips range-bound at 7–8M — **supply outpacing demand**, compressing per-driver earnings
- Illinois fleet: 0-3yr vehicles = compliance risk (94–96%); 7-10yr and 10+yr vehicles = 99.8%+ compliance — experienced drivers build compliance habits
- 2019 cohort m12 retention anomaly (8.48%) = peak multi-platform competition in Chicago, not platform quality problem
- 'Declining' cohort_trend classification is structural artefact — early months aggregate all active drivers, later months retain only committed core. `m12_retention_rate` is the actionable metric
- March = consistently strongest month across all analyses — seasonal post-winter demand recovery

**Concepts:** `MODE() WITHIN GROUP` for majority label · `HAVING` on JOIN to filter 24-month cohorts · Structural artefact identification · `CASE WHEN > 1.10 / < 0.90` for ±10% threshold

---

## 🧠 SQL Concepts Reference

| Concept | Applied In |
|---|---|
| Gaps-and-islands `ROW_NUMBER` subtraction | Block 3 |
| `CROSS JOIN` cohort spine generation | Block 4 |
| `FILTER(WHERE)` conditional aggregation | Blocks 5, 6, 9, 10, 14 |
| `NTILE` for segmentation | Blocks 2, 10, 12 |
| `LAG` for MoM and YoY calculations | Blocks 7, 9, 14 |
| `ROLLUP` for grand total rows | Block 8 |
| `SUM(SUM()) OVER()` for platform-wide percentage | Block 8 |
| `PERCENTILE_CONT` for distribution analysis | Block 12 |
| `MODE() WITHIN GROUP` for majority label aggregation | Block 14 |
| Integer month arithmetic for cohort offset | Blocks 3, 5, 14 |
| `TO_DATE` text-to-date conversion | Blocks 11, 12, 14 |
| `NULLIF(denominator, 0)` safe division | Throughout |
| Surrogate key via string concatenation | Block 11 |
| Right-censoring identification in cohort data | Blocks 9, 11, 14 |
| Data limitation flagging vs misleading join | Block 13 |

---

## ⚠️ Data Quality Findings

| Issue | Fix Applied |
|---|---|
| Pre-launch corrupt rows (`driver_start_month` before Feb 2015) | Filtered in `CREATE TABLE tnp_drivers_clean` |
| Negative activation lags (`month_reported < driver_start_month`) | Filtered in clean table creation |
| Date stored as `YYYY-MM` text | `TO_DATE(month_reported \|\| '-01', 'YYYY-MM-DD')` |
| Multiple rows per cohort+month (duplicate records) | `GROUP BY + SUM()` in base CTE before window functions |
| `number_of_trips` empty string instead of NULL | `NULLIF(number_of_trips, '')::INT` on every cast |
| May 2023 trip spike (3.17M vs ~700K neighbours) | Flagged as data artefact before presenting retention curves |
| 70% zero-tip rate in trips table | Identified as cash recording artefact, not behaviour |
| `trips` table covers single day (Jan 4, 2023) | Documented as Socrata API extraction limit; noted in all trip-level findings |

---

## 🎯 Stakeholder Directory

| Stakeholder | Company | Role | Blocks |
|---|---|---|---|
| Lars Visser | Uber / JET SODA | Head of Driver Operations EMEA | All 14 blocks |

---

## 🔗 Related Portfolio Projects

| Repository | Stack | Status |
|---|---|---|
| [olist-logistics-analysis](https://github.com/sahilmchangotra/olist-logistics-analysis) | PostgreSQL · Tableau | ✅ Published |
| [dataco-supply-chain-analysis](https://github.com/sahilmchangotra/dataco-supply-chain-analysis) | PostgreSQL · Tableau | ✅ Published |
| [urbannest-rental-analytics](https://github.com/sahilmchangotra/urbannest-rental-analytics) | PostgreSQL · Python · Tableau | ✅ Published |
| [nyc-taxi-analytics](https://github.com/sahilmchangotra/nyc-taxi-analytics) | Python (pandas · scipy · sklearn) | ⏳ In progress |

---

## 👤 About

**Sahil Changotra** — Data Analyst · The Hague, Netherlands

Available for Data Analyst and Operations Analyst roles in the Netherlands and India. Focused on ride-hailing, logistics, e-commerce, and product analytics.

[GitHub](https://github.com/sahilmchangotra) · [Tableau Public](https://public.tableau.com/app/profile/sahil.changotra) · [LinkedIn](https://www.linkedin.com/in/sahilchangotra)