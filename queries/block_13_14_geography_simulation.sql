-- ============================================================
-- DRIVER LIFECYCLE ANALYSIS — CHICAGO TNP DATASET
-- Blocks 13–14: Geography · Advanced Interview Simulation
-- Stakeholder: Lars Visser, Head of Driver Operations EMEA
-- Tool: PostgreSQL + DataGrip
-- ============================================================


-- ============================================================
-- BLOCK 13 — DRIVER QUALITY BY GEOGRAPHY
-- ============================================================

-- ============================================================
-- Q1: Performance profile by pickup community area
-- ============================================================

-- One row in result = pickup community area

WITH trip_base AS (
    SELECT
        COALESCE(t.pickup_community_area::TEXT, 'Unknown')  AS pickup_community_area,
        COUNT(t.*)                                          AS total_trips,
        ROUND(AVG(t.fare)::NUMERIC, 2)                      AS avg_fare,
        ROUND(AVG(t.trip_seconds / 60)::NUMERIC, 2)         AS avg_minutes,
        ROUND(AVG(t.trip_total)::NUMERIC, 2)                AS avg_trip_total,
        ROUND(AVG(fare / NULLIF(trip_miles, 0))::NUMERIC, 2) AS avg_fare_per_mile
    FROM tnp_trips t
    WHERE t.trip_total IS NOT NULL
    GROUP BY t.pickup_community_area
    HAVING COUNT(t.*) >= 1000
),
quantiled AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY total_trips DESC) AS trips_quantiled
    FROM trip_base
)
SELECT
    pickup_community_area,
    total_trips,
    avg_fare,
    avg_minutes,
    avg_trip_total,
    avg_fare_per_mile,
    CASE
        WHEN trips_quantiled = 1       THEN 'High Volume'
        WHEN trips_quantiled IN (2, 3) THEN 'Mid Volume'
        WHEN trips_quantiled = 4       THEN 'Low Volume'
    END AS volume_tier
FROM quantiled
ORDER BY total_trips DESC;

-- KEY FINDING: High Volume zones generate $17–19 avg fare at $6–14/mile vs Low Volume
-- zones at $13–15 fare and $2.60–$3.42/mile. Community area 8 (Chicago Loop) dominates
-- with 67,277 trips. Two data quality flags: area 76 (O'Hare Airport) is a structural
-- outlier at $36.71 avg fare — analyse separately. 40,131 trips have no pickup area
-- recorded — investigate before geography-based regulatory reporting.


-- ============================================================
-- Q2: Top 15 pickup-dropoff corridor pairs
-- ============================================================

-- One row in result = pickup + dropoff community area pair

WITH trip_base AS (
    SELECT
        COALESCE(pickup_community_area::TEXT, 'Unknown')   AS pickup_community_area,
        COALESCE(dropoff_community_area::TEXT, 'Unknown')  AS dropoff_community_area,
        COUNT(*)                                           AS total_trips,
        ROUND(AVG(fare)::NUMERIC, 2)                       AS avg_fare,
        ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)          AS avg_minutes,
        ROUND(AVG(fare / NULLIF(trip_miles, 0))::NUMERIC, 2) AS avg_fare_per_mile
    FROM tnp_trips
    WHERE trip_total IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    pickup_community_area,
    dropoff_community_area,
    CASE
        WHEN pickup_community_area = dropoff_community_area THEN 'Same Zone'
        ELSE 'Cross Zone'
    END         AS corridor_type,
    total_trips,
    avg_fare,
    avg_minutes,
    avg_fare_per_mile
FROM trip_base
WHERE pickup_community_area != 'Unknown'
  AND dropoff_community_area != 'Unknown'
ORDER BY total_trips DESC
LIMIT 15;

-- KEY FINDING: Community area 8 (Chicago Loop) appears in 10 of 15 top corridors.
-- Same-zone trips have highest fare_per_mile ($36.35) but lowest avg fare ($12.30) —
-- high-turnover micro trips. Cross-zone corridors 8↔6 offer best absolute fares
-- ($19–22). Asymmetric fares on same corridors (8→6 $21.79 vs 6→8 $19.83) reflect
-- slight trip length differences by direction.


-- ============================================================
-- Q3: Driver cohort vintage vs trip economics
-- DATA LIMITATION NOTE: tnp_drivers_clean and tnp_trips share no common key.
-- Individual driver-to-trip linking is not possible without driver_id.
-- This analysis cannot be completed as specified — presenting limitation to stakeholder.
-- ============================================================

-- Attempting this join would produce Chicago-wide trip averages replicated across all
-- signup years — misleading output presented as driver-vintage insight.
-- Recommendation: flag as data gap. Internal Uber/TNP database required for this analysis.
-- Public TNP dataset is intentionally anonymised at the individual driver level.

-- What the drivers table CAN tell us reliably:
SELECT
    EXTRACT(YEAR FROM driver_start_month) AS signup_year,
    d.city,
    SUM(number_of_trips)                  AS driver_trips,
    ROUND(AVG(number_of_trips), 2)        AS avg_monthly_trips
FROM tnp_drivers_clean d
WHERE d.city = 'Chicago'
  AND d.state = 'IL'
  AND number_of_trips > 0
GROUP BY 1, 2
ORDER BY 1;

-- KEY LESSON: Knowing when NOT to run a query is as important as knowing how to write one.
-- Presenting misleading joins to meet a brief is worse than flagging a data limitation.


-- ============================================================
-- BLOCK 14 — ADVANCED INTERVIEW SIMULATION (4 questions, no hints)
-- ============================================================

-- ============================================================
-- Q1: Executive summary — Peak and Off-Peak hours only
-- ============================================================

-- One row in result = hour of day (Peak and Off-Peak only)

WITH trip_base AS (
    SELECT
        EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP)          AS hour_of_day,
        COUNT(*)                                                     AS total_trips,
        ROUND(AVG(fare)::NUMERIC, 2)                                 AS avg_fare,
        ROUND(AVG(trip_total)::NUMERIC, 2)                           AS avg_trip_total,
        COUNT(*) FILTER (WHERE shared_trip_match = 'true'
                          AND trips_pooled IN (2,3,4,5))             AS shared_trip_count,
        ROUND(COUNT(*) FILTER (WHERE shared_trip_match = 'true'
                                AND trips_pooled IN (2,3,4,5)) * 100.0 /
              NULLIF(COUNT(*), 0), 2)                                AS shared_trip_pct,
        ROUND(AVG(fare / NULLIF(trip_miles, 0))::NUMERIC, 2)         AS avg_fare_per_mile
    FROM tnp_trips
    WHERE trip_total IS NOT NULL
      AND pickup_community_area IS NOT NULL
    GROUP BY 1
),
quantiled AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY total_trips DESC) AS hourly_ntiled
    FROM trip_base
)
SELECT
    hour_of_day,
    CASE
        WHEN hourly_ntiled = 1 THEN 'Peak'
        WHEN hourly_ntiled = 4 THEN 'Off-Peak'
    END             AS demand_classification,
    total_trips,
    avg_fare,
    avg_trip_total,
    shared_trip_count,
    shared_trip_pct,
    avg_fare_per_mile
FROM quantiled
WHERE hourly_ntiled NOT IN (2, 3)
ORDER BY hour_of_day;

-- KEY FINDING: Two Peak windows with opposing fare profiles — late night (0–1) at $20–33
-- avg fare vs evening (15–18) at $14–16. Shared trips <3% across all hours. No Critical
-- months (MoM drop >20%) in the period.


-- ============================================================
-- Q2: Fleet health snapshot — last 3 years, Illinois only,
-- by age group and activity year
-- ============================================================

-- One row in result = activity year + age group

WITH ref AS (
    SELECT
        EXTRACT(YEAR FROM MAX(TO_DATE(month_reported || '-01', 'YYYY-MM-DD')))::INT AS max_year
    FROM tnp_vehicles
)
SELECT
    EXTRACT(YEAR FROM TO_DATE(month_reported, 'YYYY-MM'))                   AS activity_year,
    CASE
        WHEN max_year - year::INT <= 3                THEN '1-(0-3 years)'
        WHEN max_year - year::INT BETWEEN 3 AND 6     THEN '2-(3-6 years)'
        WHEN max_year - year::INT BETWEEN 7 AND 10    THEN '3-(7-10 years)'
        ELSE '4-(10+ years)'
    END                                                                     AS age_group,
    COUNT(*)                                                                AS vehicle_count,
    SUM(NULLIF(number_of_trips, '')::INT)                                   AS total_trips,
    ROUND(SUM(NULLIF(number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)     AS avg_trips_per_vehicle_month,
    ROUND(COUNT(*) FILTER (WHERE last_inspection_month IS NOT NULL) * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                           AS inspection_compliance_pct,
    ROUND(COUNT(*) FILTER (WHERE multiple_tnps = 'true') * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                           AS multi_app_pct
FROM tnp_vehicles, ref
WHERE NULLIF(number_of_trips, '')::INT > 0
  AND state = 'IL'
  AND EXTRACT(YEAR FROM TO_DATE(month_reported, 'YYYY-MM')) >= max_year - 2
GROUP BY 1, 2
ORDER BY activity_year, age_group;

-- NOTE: 2026 excluded from interpretation — partial year (3 months only).
-- KEY FINDING: Fleet health is strong. 7-10yr and 10+yr vehicles maintain 99.8%+ compliance.
-- 0-3yr vehicles = compliance risk at 94-96% — newer drivers still building platform habits.
-- Avg trips per vehicle declining = market saturation, not quality deterioration.
-- Multi-app rates rising across all age groups — growing driver platform diversification.


-- ============================================================
-- Q3: Cohort survival summary — m12 retention rate and trend
-- by signup year, Illinois only, cohorts with 24+ months data
-- ============================================================

-- One row in result = signup year

WITH monthly AS (
    SELECT
        driver_start_month,
        (EXTRACT(YEAR FROM month_reported)::INT * 12 + EXTRACT(MONTH FROM month_reported)::INT)
          - (EXTRACT(YEAR FROM driver_start_month)::INT * 12 + EXTRACT(MONTH FROM driver_start_month)::INT)
            AS months_since_signup,
        SUM(number_of_trips) AS total_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
      AND state = 'IL'
    GROUP BY 1, 2
),
cohort_max AS (
    SELECT
        driver_start_month,
        MAX(months_since_signup) AS max_months
    FROM monthly
    GROUP BY driver_start_month
),
cohort_summary AS (
    SELECT
        m.driver_start_month,
        SUM(m.total_trips)                                                          AS total_trips,
        ROUND(SUM(m.total_trips)::NUMERIC / COUNT(m.months_since_signup), 2)        AS avg_trips_per_month,
        ROUND(SUM(m.total_trips) FILTER (WHERE m.months_since_signup = 12) * 100.0 /
              NULLIF(SUM(m.total_trips) FILTER (WHERE m.months_since_signup = 1), 0), 2)
                                                                                    AS m12_retention_rate,
        ROUND(SUM(m.total_trips) FILTER (WHERE m.months_since_signup BETWEEN 1 AND 3)::NUMERIC / 3, 2)
                                                                                    AS first_3_avg,
        ROUND(SUM(m.total_trips) FILTER (WHERE m.months_since_signup >= cm.max_months - 2)::NUMERIC / 3, 2)
                                                                                    AS last_3_avg
    FROM monthly m
    JOIN cohort_max cm ON m.driver_start_month = cm.driver_start_month
    WHERE cm.max_months >= 24
    GROUP BY m.driver_start_month
),
cohort_trend AS (
    SELECT
        *,
        CASE
            WHEN last_3_avg > first_3_avg * 1.10 THEN 'Growing'
            WHEN last_3_avg < first_3_avg * 0.90 THEN 'Declining'
            ELSE 'Stable'
        END AS cohort_trend
    FROM cohort_summary
)
SELECT
    EXTRACT(YEAR FROM driver_start_month)               AS signup_year,
    SUM(total_trips)                                    AS total_trips,
    ROUND(AVG(avg_trips_per_month), 2)                  AS avg_trips_per_month,
    ROUND(AVG(m12_retention_rate), 2)                   AS m12_retention_rate,
    MODE() WITHIN GROUP (ORDER BY cohort_trend)         AS cohort_trend
FROM cohort_trend
GROUP BY 1
ORDER BY 1;

-- KEY FINDING: 'Declining' cohort_trend is a structural artefact — early months show high
-- volume (all drivers active), later months retain only committed core. Actionable metric
-- is m12_retention_rate. 2019 cohort anomaly (8.48%) = peak multi-platform competition
-- in Chicago. COVID V-shape: 2020 dip → 2021 recovery (30.05%). Post-COVID stabilised
-- at 16–21% m12 retention.


-- ============================================================
-- Q4: Platform health scorecard — last 24 months
-- MoM growth + health status flag
-- ============================================================

-- One row in result = month reported
-- NOTE: All metrics available from tnp_drivers_clean — trips table not required.

WITH ref AS (
    SELECT MAX(month_reported) AS max_month
    FROM tnp_drivers_clean
),
monthly AS (
    SELECT
        month_reported,
        COUNT(DISTINCT driver_start_month)                          AS active_cohorts,
        SUM(number_of_trips)                                        AS total_trips,
        ROUND(AVG(number_of_trips), 1)                              AS avg_trips_per_cohort,
        ROUND(COUNT(*) FILTER (WHERE multiple_tnps = 'true') * 100.0 /
              NULLIF(COUNT(*), 0), 2)                               AS multi_app_rate
    FROM tnp_drivers_clean, ref
    WHERE number_of_trips > 0
      AND month_reported > max_month - INTERVAL '24 months'
      AND month_reported <= max_month
    GROUP BY month_reported
),
month_over_month AS (
    SELECT
        *,
        LAG(total_trips) OVER (ORDER BY month_reported) AS last_month_trips
    FROM monthly
)
SELECT
    month_reported,
    active_cohorts,
    total_trips,
    avg_trips_per_cohort,
    multi_app_rate,
    ROUND((total_trips - last_month_trips) * 100.0 / NULLIF(last_month_trips, 0), 2)
                                                                    AS mom_growth_pct,
    CASE
        WHEN ROUND((total_trips - last_month_trips) * 100.0 / NULLIF(last_month_trips, 0), 2) < -20
            THEN 'Critical'
        WHEN ROUND((total_trips - last_month_trips) * 100.0 / NULLIF(last_month_trips, 0), 2) BETWEEN -20 AND 0
            THEN 'Warning'
        WHEN ROUND((total_trips - last_month_trips) * 100.0 / NULLIF(last_month_trips, 0), 2) > 10
            THEN 'Growing'
        ELSE 'Stable'
    END                                                             AS health_status
FROM month_over_month
ORDER BY month_reported;

-- KEY FINDING: Platform is oscillating but structurally stable — no Critical months in
-- 24-month window. 12 Warning, 9 Stable, 2 Growing (both in March — seasonal signal).
-- Active cohorts grew 111→134 but total trips range-bound at 7–8M — supply outpacing
-- demand growth. Multi-app rates rising (23–25%) — driver diversification risk.
-- March consistently strongest month — seasonal post-winter demand recovery.
