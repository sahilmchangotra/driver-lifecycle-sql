-- ============================================================
-- DRIVER LIFECYCLE ANALYSIS — CHICAGO TNP DATASET
-- Blocks 5–9: Retention · Loyalty · Employment · Geography · Interview Simulation
-- Stakeholder: Lars Visser, Head of Driver Operations EMEA
-- Tool: PostgreSQL + DataGrip
-- ============================================================


-- ============================================================
-- BLOCK 5 — COHORT RETENTION CURVE
-- For each cohort, what % of peak trip volume remains at M3, M6, M12, M24?
-- ============================================================

-- One row in result = driver_start_month

WITH month_active AS (
    SELECT
        driver_start_month,
        (EXTRACT(YEAR FROM month_reported)::INT * 12 + EXTRACT(MONTH FROM month_reported)::INT)
          - (EXTRACT(YEAR FROM driver_start_month)::INT * 12 + EXTRACT(MONTH FROM driver_start_month)::INT)
            AS months_since_signup,
        SUM(number_of_trips) AS total_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY driver_start_month, month_reported
)
SELECT
    driver_start_month,
    MAX(total_trips)                                                                                    AS peak_trips,
    SUM(total_trips) FILTER (WHERE months_since_signup = 3)                                            AS trips_month_3,
    SUM(total_trips) FILTER (WHERE months_since_signup = 6)                                            AS trips_month_6,
    SUM(total_trips) FILTER (WHERE months_since_signup = 12)                                           AS trips_month_12,
    SUM(total_trips) FILTER (WHERE months_since_signup = 24)                                           AS trips_month_24,
    ROUND(SUM(total_trips) FILTER (WHERE months_since_signup = 3)  * 100.0 / NULLIF(MAX(total_trips), 0), 2) AS retention_m3_pct,
    ROUND(SUM(total_trips) FILTER (WHERE months_since_signup = 6)  * 100.0 / NULLIF(MAX(total_trips), 0), 2) AS retention_m6_pct,
    ROUND(SUM(total_trips) FILTER (WHERE months_since_signup = 12) * 100.0 / NULLIF(MAX(total_trips), 0), 2) AS retention_m12_pct,
    ROUND(SUM(total_trips) FILTER (WHERE months_since_signup = 24) * 100.0 / NULLIF(MAX(total_trips), 0), 2) AS retention_m24_pct
FROM month_active
GROUP BY driver_start_month
HAVING MAX(months_since_signup) >= 24
ORDER BY driver_start_month;

-- KEY FINDING: Stable decay curve — M3: ~65%, M6: ~42%, M12: ~22%, M24: ~10%.
-- COVID cohorts (Mar–Apr 2020) show strongest early retention (88–94% at M3) — only
-- committed drivers joined during lockdown. May 2023 cohort shows anomalous 3.17M peak
-- vs ~700K neighbours — data spike, flag before presenting.


-- ============================================================
-- BLOCK 6 — MULTI-PLATFORM LOYALTY
-- Are drivers working for competitor platforms simultaneously?
-- Do multi-app drivers do more or fewer trips than exclusive drivers?
-- ============================================================

-- One row in result = month_reported

SELECT
    month_reported,
    COUNT(DISTINCT driver_start_month)                                                  AS total_active_cohorts,
    COUNT(DISTINCT driver_start_month) FILTER (WHERE multiple_tnps = false)             AS exclusive_cohorts,
    COUNT(DISTINCT driver_start_month) FILTER (WHERE multiple_tnps = true)              AS multiapp_cohorts,
    ROUND(
        COUNT(DISTINCT driver_start_month) FILTER (WHERE multiple_tnps = true) * 100.0 /
        NULLIF(COUNT(DISTINCT driver_start_month), 0),
    2)                                                                                  AS multiapp_pct,
    ROUND(AVG(number_of_trips) FILTER (WHERE multiple_tnps = false), 2)                AS avg_trips_exclusive,
    ROUND(AVG(number_of_trips) FILTER (WHERE multiple_tnps = true), 2)                 AS avg_trips_multiapp
FROM tnp_drivers_clean
WHERE number_of_trips > 0
GROUP BY month_reported
ORDER BY month_reported;

-- KEY FINDING: Multi-apping is near-universal — 98–100% of cohorts every month.
-- Counterintuitively, multi-app drivers do 30–50% MORE trips than exclusive drivers
-- (Mar 2022: exclusive 124 vs multiapp 199). Multi-app drivers are high-volume
-- professionals, not split-attention casuals. Recommendation: don't try to convert them
-- to exclusivity — focus on keeping them active.


-- ============================================================
-- BLOCK 7 — EMPLOYMENT TYPE RETENTION
-- Does employment classification affect driver productivity YoY?
-- ============================================================

-- One row in base CTE = employment_classification + year

WITH cohort_base AS (
    SELECT
        COALESCE(employment_classification, 'NULL-classified') AS employment_classification,
        EXTRACT(YEAR FROM month_reported)                      AS reported_year,
        COUNT(DISTINCT driver_start_month)                     AS cohort_count,
        ROUND(AVG(number_of_trips), 2)                         AS avg_monthly_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY 1, 2
),
monthly_change AS (
    SELECT
        *,
        LAG(avg_monthly_trips) OVER (
            PARTITION BY employment_classification
            ORDER BY reported_year
        ) AS previous_avg_trips
    FROM cohort_base
)
SELECT
    reported_year,
    employment_classification,
    cohort_count,
    avg_monthly_trips,
    previous_avg_trips,
    ROUND(
        (avg_monthly_trips - previous_avg_trips) * 100.0 / NULLIF(previous_avg_trips, 0),
    2) AS yoy_change_pct
FROM monthly_change
ORDER BY reported_year, employment_classification;

-- KEY FINDING: NULL-classified drivers dominated 2015–2019 with strong YoY growth
-- (34% in 2016, 17% in 2017). Independent Contractor classification appeared 2020 —
-- Chicago regulatory change. COVID caused -10.9% drop in 2020 — not classification change.
-- Post-COVID recovery to 133 avg trips by 2022. Gradual decline 2022→2025 is market
-- saturation (more cohorts sharing demand), NOT a loyalty problem.


-- ============================================================
-- BLOCK 8 — CITY LEVEL DRIVER ENGAGEMENT
-- Top 10 cities by total trips with grand total row.
-- ============================================================

-- One row in base CTE = city (ROLLUP adds grand total row)

WITH city_base AS (
    SELECT
        city,
        SUM(number_of_trips)           AS total_trips,
        ROUND(AVG(number_of_trips), 2) AS avg_monthly_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
      AND city IS NOT NULL
    GROUP BY ROLLUP(city)
),
ranking AS (
    SELECT
        *,
        ROUND(
            total_trips * 100.0 / NULLIF(MAX(total_trips) OVER (), 0),
        4)                                                                          AS pct_of_platform_total,
        RANK() OVER (
            ORDER BY CASE WHEN city IS NULL THEN NULL ELSE total_trips END DESC NULLS LAST
        )                                                                           AS rank
    FROM city_base
)
SELECT
    COALESCE(city, 'Grand Total') AS city,
    total_trips,
    avg_monthly_trips,
    CASE WHEN city IS NULL THEN NULL ELSE rank END AS rank,
    pct_of_platform_total
FROM ranking
WHERE rank <= 10
   OR city IS NULL
ORDER BY CASE WHEN city IS NULL THEN 999 ELSE rank END;

-- KEY FINDING: Chicago = 57.2% of all 787M platform trips. Single-city concentration risk.
-- Suburban performance gap: Skokie (152 avg) vs Aurora (70 avg) = demand density problem,
-- not driver quality. March = Chicago peak month (seasonal). Recommendation: city-specific
-- benchmarks and suburban acquisition campaign targeting Calumet City and Aurora.


-- ============================================================
-- BLOCK 9 — INTERVIEW SIMULATION (4 questions, no hints)
-- ============================================================

-- ============================================================
-- Q1: For each of the top 5 cities, find the single highest
-- trip volume month ever. Show city, peak_month, peak_trips,
-- peak_month_pct of all-time city total.
-- ============================================================

WITH top_5_cities AS (
    SELECT
        city,
        SUM(number_of_trips) AS city_total
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
      AND city IS NOT NULL
    GROUP BY city
    ORDER BY SUM(number_of_trips) DESC
    LIMIT 5
),
city_monthly AS (
    SELECT
        t.city,
        t.month_reported,
        SUM(t.number_of_trips) AS monthly_trips
    FROM tnp_drivers_clean t
    JOIN top_5_cities p ON t.city = p.city
    GROUP BY t.city, t.month_reported
),
city_ranked AS (
    SELECT
        city,
        month_reported,
        monthly_trips,
        RANK() OVER (PARTITION BY city ORDER BY monthly_trips DESC) AS month_rank
    FROM city_monthly
)
SELECT
    cr.city,
    cr.month_reported                                                       AS peak_month,
    cr.monthly_trips                                                        AS peak_trips,
    ROUND(cr.monthly_trips * 100.0 / NULLIF(p.city_total, 0), 2)           AS peak_month_pct
FROM city_ranked cr
JOIN top_5_cities p ON cr.city = p.city
WHERE month_rank = 1
ORDER BY peak_trips DESC;

-- KEY FINDING: Chicago peaked Mar 2019 (5.5M trips). March pattern consistent across
-- Chicago and Cicero. Suburban cities show different peak months (Skokie Aug 2025,
-- Evanston Jun 2018) — suburban demand driven by different factors than city centre.
-- Peak month = only 1.2–1.4% of lifetime trips — demand is stable, not event-driven.


-- ============================================================
-- Q2: Running total of platform trips Feb 2015–Mar 2026.
-- Flag months where trips dropped >20% MoM as 'Alert'.
-- ============================================================

WITH trip_base AS (
    SELECT
        month_reported,
        SUM(number_of_trips) AS monthly_trips
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY month_reported
),
previous_month AS (
    SELECT
        *,
        SUM(monthly_trips) OVER (ORDER BY month_reported)  AS running_total,
        LAG(monthly_trips) OVER (ORDER BY month_reported)  AS prev_trips
    FROM trip_base
),
month_change AS (
    SELECT
        *,
        ROUND((monthly_trips - prev_trips) * 100.0 / NULLIF(prev_trips, 0), 2) AS mom_change_pct
    FROM previous_month
)
SELECT
    month_reported,
    monthly_trips,
    running_total,
    mom_change_pct,
    CASE
        WHEN mom_change_pct < -20 THEN 'Alert'
        ELSE 'Normal'
    END AS flag
FROM month_change
ORDER BY month_reported;

-- KEY FINDING: 3 Alert months in 11 years. Mar 2020 (-41.6%) and Apr 2020 (-71%) = COVID.
-- Apr 2018 (-33%) = unknown cause, warrants investigation. Platform crossed 800M cumulative
-- trips by Mar 2026. Monthly volumes stabilised at 7–8M since 2023.


-- ============================================================
-- Q3: By signup year, avg months active, max and min.
-- Are newer cohorts staying active longer or shorter?
-- ============================================================

WITH cohort_base AS (
    SELECT
        driver_start_month,
        COUNT(DISTINCT month_reported) AS months_active
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY driver_start_month
)
SELECT
    EXTRACT(YEAR FROM driver_start_month) AS signup_year,
    COUNT(*)                              AS cohort_count,
    ROUND(AVG(months_active), 2)          AS avg_months_active,
    MAX(months_active)                    AS max_months_active,
    MIN(months_active)                    AS min_months_active
FROM cohort_base
GROUP BY 1
ORDER BY 1;

-- KEY FINDING: Declining avg_months_active is RIGHT-CENSORING, not loyalty decline.
-- 2015 cohort: 96% activity rate (129/134 months). 2024 cohort: same 96% rate when
-- adjusted for observation window. No evidence of declining loyalty post-COVID.


-- ============================================================
-- Q4: Cohorts with declining trip volume in last 3 vs prior 3 months.
-- Rank by steepest decline. Only show negative decline_pct.
-- ============================================================

WITH cohort_base AS (
    SELECT
        driver_start_month,
        month_reported,
        SUM(number_of_trips) AS total_trips,
        ROW_NUMBER() OVER (
            PARTITION BY driver_start_month
            ORDER BY month_reported DESC
        ) AS rank
    FROM tnp_drivers_clean
    WHERE number_of_trips > 0
    GROUP BY driver_start_month, month_reported
),
aggregating AS (
    SELECT
        driver_start_month,
        AVG(total_trips) FILTER (WHERE rank <= 3)            AS avg_last_3_months,
        AVG(total_trips) FILTER (WHERE rank BETWEEN 4 AND 6) AS avg_prev_3_months
    FROM cohort_base
    GROUP BY driver_start_month
)
SELECT
    driver_start_month,
    ROUND(avg_last_3_months,  2) AS avg_last_3_months,
    ROUND(avg_prev_3_months,  2) AS avg_prev_3_months,
    ROUND(
        (avg_last_3_months - avg_prev_3_months) * 100.0 / NULLIF(avg_prev_3_months, 0),
    2) AS decline_pct
FROM aggregating
WHERE ROUND(
    (avg_last_3_months - avg_prev_3_months) * 100.0 / NULLIF(avg_prev_3_months, 0),
2) < 0
ORDER BY decline_pct ASC;

-- KEY FINDING: 101 cohorts show declining trip volume. Steepest declines in 2025 cohorts
-- are right-censoring artefacts (early burst inflates comparison). Actionable declines:
-- 2020–2022 cohorts showing 20–23% drops — genuine retention signal for re-engagement.
