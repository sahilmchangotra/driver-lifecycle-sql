-- ============================================================
-- DRIVER LIFECYCLE ANALYSIS — CHICAGO TNP DATASET
-- Blocks 1–4: Data Cleaning · Activation · Engagement · Churn
-- Stakeholder: Lars Visser, Head of Driver Operations EMEA
-- Tool: PostgreSQL + DataGrip
-- ============================================================


-- ============================================================
-- DATA CLEANING
-- ============================================================

-- Check raw data range
SELECT
    MIN(driver_start_month) AS earliest_signup,
    MAX(month_reported)     AS latest_activity,
    COUNT(*)                AS total_rows
FROM tnp_drivers;

-- Identify corrupt pre-launch rows (platform launched Feb 2015)
SELECT
    driver_start_month,
    COUNT(*) AS rows
FROM tnp_drivers
WHERE driver_start_month < '2015-02-01'
   OR driver_start_month IS NULL
GROUP BY 1
ORDER BY 1;

-- Count clean rows before creating clean table
SELECT COUNT(*) AS clean_rows
FROM tnp_drivers
WHERE driver_start_month >= '2015-02-01'
  AND month_reported      >= '2015-02-01'
  AND month_reported      >= driver_start_month;

-- Create clean working table (11,464,460 rows — 97.5% retained)
CREATE TABLE tnp_drivers_clean AS
SELECT *
FROM tnp_drivers
WHERE driver_start_month >= '2015-02-01'
  AND month_reported      >= '2015-02-01'
  AND month_reported      >= driver_start_month
  AND number_of_trips     IS NOT NULL;

-- Confirm clean table
SELECT
    MIN(driver_start_month) AS earliest_signup,
    MAX(month_reported)     AS latest_activity,
    COUNT(*)                AS total_rows
FROM tnp_drivers_clean;


-- ============================================================
-- BLOCK 1 — DRIVER ACTIVATION FUNNEL
-- Q1: How many signup cohorts exist per year?
-- ============================================================

SELECT
    EXTRACT(YEAR FROM driver_start_month) AS signup_year,
    COUNT(DISTINCT driver_start_month)    AS months_in_year,
    COUNT(*)                              AS total_records
FROM tnp_drivers_clean
GROUP BY 1
ORDER BY 1;


-- ============================================================
-- BLOCK 1 — Q2: Gap between signup and first active month
-- ============================================================

WITH driver_first_activity AS (
    SELECT
        driver_start_month,
        MIN(month_reported) AS first_active_month
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY driver_start_month
)
SELECT
    driver_start_month,
    first_active_month,
    (EXTRACT(YEAR FROM first_active_month) - EXTRACT(YEAR FROM driver_start_month)) * 12 +
    (EXTRACT(MONTH FROM first_active_month) - EXTRACT(MONTH FROM driver_start_month))
        AS activation_lag_months
FROM driver_first_activity
ORDER BY driver_start_month;


-- ============================================================
-- BLOCK 1 — Q3: Activation funnel — % active within 1, 3, 6 months
-- ============================================================

WITH driver_first_activity AS (
    SELECT
        driver_start_month,
        MIN(month_reported) AS first_active_month
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY driver_start_month
),
activation_flags AS (
    SELECT
        driver_start_month,
        first_active_month,
        (EXTRACT(YEAR FROM first_active_month) - EXTRACT(YEAR FROM driver_start_month)) * 12 +
        (EXTRACT(MONTH FROM first_active_month) - EXTRACT(MONTH FROM driver_start_month))
            AS activation_lag_months
    FROM driver_first_activity
)
SELECT
    activation_lag_months,
    COUNT(*)                                                AS cohorts,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2)     AS pct_of_total,
    CASE
        WHEN activation_lag_months = 0  THEN 'Same month'
        WHEN activation_lag_months <= 3 THEN 'Within 3 months'
        WHEN activation_lag_months <= 6 THEN 'Within 6 months'
        ELSE 'More than 6 months'
    END AS activation_bucket
FROM activation_flags
GROUP BY 1
ORDER BY 1;

-- KEY FINDING: Every cohort's first active month equals its signup month — the dataset is
-- structured at cohort level, not individual driver level. Activation lag = 0 for all cohorts.
-- Individual driver activation funnels require driver-level trip data (driver_id not available).


-- ============================================================
-- BLOCK 1 — Cohort size check: active cohorts per month
-- ============================================================

SELECT
    month_reported,
    COUNT(DISTINCT driver_start_month) AS active_cohorts,
    SUM(number_of_trips)               AS total_trips,
    ROUND(AVG(number_of_trips), 1)     AS avg_trips_per_cohort
FROM tnp_drivers_clean
GROUP BY 1
ORDER BY 1;


-- ============================================================
-- BLOCK 1 — Cohort survival: lifetime activity per signup cohort
-- ============================================================

SELECT
    driver_start_month,
    COUNT(DISTINCT month_reported)  AS months_active,
    MAX(month_reported)             AS last_seen_month,
    SUM(number_of_trips)            AS lifetime_trips,
    ROUND(AVG(number_of_trips), 1)  AS avg_monthly_trips
FROM tnp_drivers_clean
WHERE number_of_trips > 0
GROUP BY 1
ORDER BY 1;


-- ============================================================
-- BLOCK 2 — ENGAGEMENT TIERS
-- Segment cohorts monthly into 4 tiers by trip volume.
-- Which months had the highest Tier 4 (top 25%) activity?
-- ============================================================

-- One row in base CTE = one driver_start_month + month_reported

WITH cohort_base AS (
    SELECT
        month_reported,
        driver_start_month,
        number_of_trips,
        NTILE(4) OVER (
            PARTITION BY month_reported
            ORDER BY number_of_trips ASC
        ) AS engagement_tier
    FROM tnp_drivers_clean
)
SELECT
    month_reported,
    engagement_tier,
    COUNT(*)                       AS cohort_count,
    ROUND(AVG(number_of_trips), 1) AS avg_trips
FROM cohort_base
WHERE engagement_tier = 4
GROUP BY 1, 2
ORDER BY avg_trips DESC
LIMIT 10;

-- KEY FINDING: Tier 4 cohorts consistently peak in March — seasonal post-winter demand recovery.
-- March dominates top 10 highest Tier 4 months. Tier 1 avg_trips = 0 every month — large
-- inactive population exists regardless of season.


-- ============================================================
-- BLOCK 3 — CONSECUTIVE ACTIVE MONTH STREAKS
-- Which signup cohorts have the longest unbroken activity streaks?
-- ============================================================

-- One row in base CTE = month_reported + driver_start_month
-- Gap-and-islands: integer month number minus ROW_NUMBER = constant for consecutive months

WITH driver_base AS (
    SELECT
        month_reported,
        driver_start_month,
        SUM(number_of_trips) AS total_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY month_reported, driver_start_month
),
flag AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY driver_start_month
            ORDER BY month_reported
        ) AS rn
    FROM driver_base
),
aggregate AS (
    SELECT
        driver_start_month,
        month_reported,
        (EXTRACT(YEAR FROM month_reported)::int * 12 + EXTRACT(MONTH FROM month_reported)::int) - rn
            AS streak_group
    FROM flag
)
SELECT
    driver_start_month,
    MIN(month_reported) AS streak_start,
    MAX(month_reported) AS streak_end,
    COUNT(*)            AS streak_length
FROM aggregate
GROUP BY driver_start_month, streak_group
HAVING COUNT(*) > 1
ORDER BY streak_length DESC
LIMIT 20;

-- KEY FINDING: Every cohort from Feb 2015 has been continuously active with zero gaps through
-- Mar 2026. Feb 2015 cohort = 134 consecutive months. No cohort has ever gone fully dark.
-- This is cohort-level survival — individual driver churn exists but cannot be measured
-- without driver_id.


-- ============================================================
-- BLOCK 4 — CHURN DETECTION
-- Month-over-month churn and reactivation at cohort level.
-- ============================================================

-- One row in result = month_reported

WITH cohort_spine AS (
    SELECT
        c.driver_start_month,
        m.month_reported
    FROM (SELECT DISTINCT driver_start_month FROM tnp_drivers_clean) c
    CROSS JOIN (SELECT DISTINCT month_reported FROM tnp_drivers_clean) m
    WHERE m.month_reported >= c.driver_start_month
),
aggregate AS (
    SELECT
        driver_start_month,
        month_reported,
        SUM(number_of_trips) AS total_trips
    FROM tnp_drivers_clean
    GROUP BY driver_start_month, month_reported
),
cohort_activity AS (
    SELECT
        s.driver_start_month,
        s.month_reported,
        CASE WHEN a.total_trips IS NULL THEN 0 ELSE 1 END AS is_active
    FROM cohort_spine s
    LEFT JOIN aggregate a
        ON s.driver_start_month = a.driver_start_month
        AND s.month_reported = a.month_reported
),
previous_month AS (
    SELECT
        *,
        LAG(is_active) OVER (
            PARTITION BY driver_start_month
            ORDER BY month_reported
        ) AS last_month
    FROM cohort_activity
),
classification AS (
    SELECT
        month_reported,
        driver_start_month,
        CASE
            WHEN is_active = 0 AND last_month = 1 THEN 'Churned'
            WHEN is_active = 1 AND last_month = 0 THEN 'Reactivated'
            WHEN is_active = 1 AND last_month = 1 THEN 'Retained'
            WHEN is_active = 1 AND last_month IS NULL THEN 'New'
        END AS bucket
    FROM previous_month
)
SELECT
    month_reported,
    COUNT(*) FILTER (WHERE bucket = 'Retained')    AS active_cohorts,
    COUNT(*) FILTER (WHERE bucket = 'Churned')     AS churned_cohorts,
    COUNT(*) FILTER (WHERE bucket = 'Reactivated') AS reactivated_cohorts,
    ROUND(
        COUNT(*) FILTER (WHERE bucket = 'Churned') * 100.0 /
        NULLIF(COUNT(*) FILTER (WHERE bucket IN ('Churned','Retained')), 0),
    2) AS churn_pct
FROM classification
GROUP BY month_reported
ORDER BY month_reported;

-- KEY FINDING: Cohort-level churn is effectively zero. The only exception is the Apr 2020
-- COVID cohort which had 2 inactive months in 2023. Individual driver churn cannot be
-- measured without driver_id.
