-- ============================================================
-- DRIVER LIFECYCLE ANALYSIS — CHICAGO TNP DATASET
-- Blocks 10–12: Fare Analysis · Vehicle Performance · Peak Hour Utilisation
-- Stakeholder: Lars Visser, Head of Driver Operations EMEA
-- Tool: PostgreSQL + DataGrip
-- Dataset: tnp_trips (500K rows, Jan 4 2023) + tnp_vehicles (12.5M rows, 2015–2026)
-- ============================================================


-- ============================================================
-- BLOCK 10 — FARE & DISTANCE ANALYSIS
-- ============================================================

-- ============================================================
-- Q1: Overall trip profile — single summary row
-- ============================================================

-- One row in result = entire dataset

SELECT
    COUNT(trip_id)                                                                           AS total_trips,
    ROUND(AVG(trip_seconds)::NUMERIC, 2)                                                     AS avg_seconds,
    ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)                                                AS avg_minutes,
    ROUND(AVG(trip_miles)::NUMERIC, 2)                                                       AS avg_miles,
    ROUND(AVG(fare)::NUMERIC, 2)                                                             AS avg_fare,
    ROUND(AVG(tip)::NUMERIC, 2)                                                              AS avg_tip,
    ROUND(AVG(additional_charges)::NUMERIC, 2)                                               AS avg_additional_charges,
    ROUND(AVG(trip_total)::NUMERIC, 2)                                                       AS avg_trip_total,
    ROUND((COUNT(*) FILTER (WHERE tip = 0) * 100.0 / NULLIF(COUNT(*), 0))::NUMERIC, 2)      AS zero_tip_pct
FROM tnp_trips;

-- KEY FINDING: Avg trip = 16 min, 7.28 miles, $18.82 fare, $24.49 total.
-- Additional charges ($4.55) — not tips — bridge the fare-to-total gap.
-- 70% zero tip likely reflects cash tip recording artefact, not passenger behaviour.


-- ============================================================
-- Q2: Fare distribution — 4 equal buckets by fare
-- ============================================================

-- One row in result = fare tier (NTILE bucket)

WITH trip_base AS (
    SELECT
        trip_id,
        fare,
        tip,
        trip_seconds,
        trip_miles
    FROM tnp_trips
    WHERE fare IS NOT NULL
),
quantiled AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY fare DESC) AS fare_ntile
    FROM trip_base
)
SELECT
    CASE
        WHEN fare_ntile = 1 THEN 'Top 25%'
        WHEN fare_ntile = 2 THEN 'Mid-High 25%'
        WHEN fare_ntile = 3 THEN 'Mid-Low 25%'
        WHEN fare_ntile = 4 THEN 'Bottom 25%'
    END                                                                                         AS fare_tier,
    CONCAT('$', ROUND(MIN(fare)::NUMERIC, 2), ' - $', ROUND(MAX(fare)::NUMERIC, 2))            AS fare_range,
    COUNT(trip_id)                                                                              AS trip_count,
    ROUND(AVG(trip_miles)::NUMERIC, 2)                                                          AS avg_miles,
    ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)                                                   AS avg_minutes,
    ROUND(AVG(fare)::NUMERIC, 2)                                                                AS avg_fare,
    ROUND(AVG(tip)::NUMERIC, 2)                                                                 AS avg_tip,
    ROUND((COUNT(*) FILTER (WHERE tip = 0) * 100.0 / COUNT(*))::NUMERIC, 2)                    AS zero_tip_pct
FROM quantiled
GROUP BY fare_ntile
ORDER BY fare_ntile ASC;

-- KEY FINDING: Higher fare = longer trip — relationship clean across all 4 buckets.
-- Top tier tips highest in absolute terms ($2.37) but zero-tip rate is paradoxically
-- lowest for cheapest trips (81% vs 73%). Bottom tier tips 7% of fare vs 5% for mid tiers
-- — short trips may have higher social tipping pressure.


-- ============================================================
-- Q3: Solo vs shared trip performance
-- ============================================================

-- One row in result = trip type

WITH trip_base AS (
    SELECT
        CASE
            WHEN shared_trip_match = 'false' AND trips_pooled = 1              THEN 'Solo Trip'
            WHEN shared_trip_match = 'true'  AND trips_pooled IN (2,3,4,5)    THEN 'Shared Trip'
            ELSE 'Other'
        END                                         AS trip_type,
        COUNT(*)                                    AS trip_count,
        ROUND((COUNT(*) * 100.0 / SUM(COUNT(*)) OVER ())::NUMERIC, 2)
                                                    AS pct_of_total,
        ROUND(AVG(fare)::NUMERIC, 2)                AS avg_fare,
        ROUND(AVG(trip_miles)::NUMERIC, 2)          AS avg_miles,
        ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)   AS avg_minutes,
        ROUND(AVG(fare / NULLIF(trip_miles, 0))::NUMERIC, 2)
                                                    AS avg_fare_per_mile,
        ROUND(AVG(tip)::NUMERIC, 2)                 AS avg_tip
    FROM tnp_trips
    WHERE fare IS NOT NULL
    GROUP BY CASE
        WHEN shared_trip_match = 'false' AND trips_pooled = 1           THEN 'Solo Trip'
        WHEN shared_trip_match = 'true'  AND trips_pooled IN (2,3,4,5) THEN 'Shared Trip'
        ELSE 'Other'
    END
)
SELECT * FROM trip_base
ORDER BY trip_count DESC;

-- KEY FINDING: Shared trips = 1.95% of all trips. Drivers on shared trips drive 74% more
-- distance (12.45 vs 7.17 miles) for 7% less fare ($17.50 vs $18.85) and 74% worse
-- per-mile rate ($1.78 vs $6.94). Tips are 68% lower on shared trips ($0.36 vs $1.13).
-- Drivers are doing significantly more work for materially worse pay on pooled trips.


-- ============================================================
-- Q4: Trip performance by hour of day
-- ============================================================

-- One row in result = hour of day

SELECT
    EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP)      AS hour_of_day,
    COUNT(*)                                                AS trip_count,
    ROUND((COUNT(*) * 100.0 / SUM(COUNT(*)) OVER ())::NUMERIC, 2)
                                                            AS pct_of_daily_trips,
    ROUND(AVG(fare)::NUMERIC, 2)                            AS avg_fare,
    ROUND(AVG(trip_miles)::NUMERIC, 2)                      AS avg_miles,
    ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)               AS avg_minutes,
    ROUND(AVG(fare / NULLIF(trip_miles, 0))::NUMERIC, 2)    AS avg_fare_per_mile
FROM tnp_trips
WHERE fare IS NOT NULL
GROUP BY 1
ORDER BY hour_of_day;

-- KEY FINDING: Two distinct demand patterns. Evening peak (15–18) = highest volume
-- (25–27K trips/hr) at moderate fares ($14–16). Late night (0–1) = lower volume but
-- premium fares ($20–33) driven by nightlife/airport surge pricing. Off-peak (4–8)
-- shows longer avg_minutes — wider trip mix reduces per-driver efficiency.


-- ============================================================
-- BLOCK 11 — VEHICLE TYPE PERFORMANCE
-- ============================================================

-- ============================================================
-- Q1: Top 10 vehicle makes by total trips — platform-wide
-- ============================================================

-- One row in result = make

SELECT
    make,
    COUNT(DISTINCT model)                                                       AS distinct_models,
    SUM(NULLIF(number_of_trips, '')::INT)                                       AS total_trips,
    ROUND((SUM(NULLIF(number_of_trips, '')::INT) * 100.0 /
           SUM(SUM(NULLIF(number_of_trips, '')::INT)) OVER ())::NUMERIC, 2)     AS pct_of_total,
    ROUND(SUM(NULLIF(number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)         AS avg_trips_per_vehicle_month
FROM tnp_vehicles
WHERE NULLIF(number_of_trips, '')::INT > 0
GROUP BY make
ORDER BY total_trips DESC
LIMIT 10;

-- KEY FINDING: Toyota = 25% of all platform trips, nearly 3x Nissan. Toyota vehicles also
-- most productive per active month (153 avg vs 114 Nissan). Distinct model counts appear
-- inflated (Toyota 212, Jeep 39) — inconsistent model name entry. Recommend deduplication
-- before model-level recruitment targeting.


-- ============================================================
-- Q2: Fleet age analysis — productivity and compliance by age group
-- ============================================================

-- One row in result = age group

WITH ref AS (
    SELECT
        EXTRACT(YEAR FROM MAX(TO_DATE(month_reported || '-01', 'YYYY-MM-DD')))::INT AS max_year
    FROM tnp_vehicles
)
SELECT
    CASE
        WHEN max_year - year::INT <= 3                THEN '0-3 years'
        WHEN max_year - year::INT BETWEEN 3 AND 6     THEN '3-6 years'
        WHEN max_year - year::INT BETWEEN 7 AND 10    THEN '7-10 years'
        ELSE '10+ years'
    END                                                                         AS age_group,
    COUNT(*)                                                                    AS vehicle_count,
    SUM(NULLIF(number_of_trips, '')::INT)                                       AS total_trips,
    ROUND(SUM(NULLIF(number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)         AS avg_trips_per_vehicle_month,
    ROUND(COUNT(*) FILTER (WHERE last_inspection_month IS NOT NULL) * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                               AS inspection_compliance_pct,
    ROUND(COUNT(*) FILTER (WHERE multiple_tnps = 'true') * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                               AS multi_app_pct
FROM tnp_vehicles, ref
WHERE NULLIF(number_of_trips, '')::INT > 0
GROUP BY CASE
    WHEN max_year - year::INT <= 3             THEN '0-3 years'
    WHEN max_year - year::INT BETWEEN 3 AND 6  THEN '3-6 years'
    WHEN max_year - year::INT BETWEEN 7 AND 10 THEN '7-10 years'
    ELSE '10+ years'
END
ORDER BY age_group;

-- KEY FINDING: Productivity peaks at 3-6 year vehicles (129 avg trips/month). Older vehicles
-- (10+) = 55% of platform volume but lowest productivity (112). Older vehicle drivers are
-- most platform-loyal (16% multi-app vs 23% for newer). Strategic tension: most loyal
-- segment operates least productive vehicles.


-- ============================================================
-- Q3: Top 10 make-model combinations — last 12 months, Illinois only
-- ============================================================

-- One row in result = make + model

WITH ref AS (
    SELECT
        MAX(month_reported)                                                                             AS max_month,
        TO_CHAR(MAX(TO_DATE(month_reported || '-01', 'YYYY-MM-DD')) - INTERVAL '11 months', 'YYYY-MM') AS start_month
    FROM tnp_vehicles
)
SELECT
    make,
    model,
    SUM(NULLIF(number_of_trips, '')::INT)                                               AS total_trips,
    ROUND(AVG(year::INT), 2)                                                            AS avg_vehicle_year,
    ROUND(SUM(NULLIF(number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)                 AS avg_trips_per_vehicle_month,
    ROUND(COUNT(*) FILTER (WHERE last_inspection_month IS NOT NULL) * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                                       AS inspection_compliance_pct
FROM tnp_vehicles, ref
WHERE month_reported BETWEEN start_month AND max_month
GROUP BY make, model
ORDER BY total_trips DESC
LIMIT 10;

-- KEY FINDING: 9 of top 10 most active models are Toyota. Prius leads volume (6.5M trips)
-- with oldest avg fleet age (2013) yet 98.61% compliance — fuel efficiency drives driver
-- loyalty to ageing vehicles. Chevrolet Malibu only non-Toyota at 93.18% compliance —
-- flag for inspection reminders.


-- ============================================================
-- Q4: Hybrid vs non-hybrid head-to-head comparison
-- ============================================================

-- One row in result = vehicle type

SELECT
    CASE
        WHEN model ILIKE '%hybrid%' THEN 'Hybrid'
        ELSE 'Non Hybrid'
    END                                                                                         AS vehicle_type,
    SUM(NULLIF(number_of_trips, '')::INT)                                                       AS total_trips,
    COUNT(DISTINCT (make || '|' || model || '|' || year || '|' || COALESCE(color, 'Unknown'))) AS vehicle_count,
    ROUND(SUM(NULLIF(number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)                         AS avg_trips_per_vehicle_month,
    ROUND(AVG(year::INT), 2)                                                                    AS avg_vehicle_year,
    ROUND(COUNT(*) FILTER (WHERE last_inspection_month IS NOT NULL) * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                                               AS inspection_compliance_pct,
    ROUND(COUNT(*) FILTER (WHERE multiple_tnps = 'true') * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                                               AS multi_app_pct
FROM tnp_vehicles
WHERE NULLIF(number_of_trips, '')::INT > 0
GROUP BY CASE WHEN model ILIKE '%hybrid%' THEN 'Hybrid' ELSE 'Non Hybrid' END
ORDER BY total_trips DESC;

-- KEY FINDING: Hybrids deliver 41% higher productivity (161 vs 114 avg trips/month), are
-- newer (2017 vs 2014 avg year), and 91% compliant vs 78% for non-hybrid. Hybrid drivers
-- multi-app 35% more (24.86% vs 18.41%) — most productive segment is also least loyal.
-- NOTE: vehicle_count is approximate — no vehicle_id in dataset; concatenated surrogate key used.


-- ============================================================
-- Q5: Vehicle aging trends — fleet freshness by first appearance year
-- ============================================================

-- One row in result = first appearance year

WITH vehicle_first AS (
    SELECT
        make || '|' || model || '|' || year || '|' || COALESCE(color, 'Unknown') AS vehicle_key,
        year,
        EXTRACT(YEAR FROM TO_DATE(MIN(month_reported) || '-01', 'YYYY-MM-DD'))::INT
            AS first_appearance_year,
        EXTRACT(YEAR FROM TO_DATE(MIN(month_reported) || '-01', 'YYYY-MM-DD'))::INT - year::INT
            AS vehicle_age_at_entry
    FROM tnp_vehicles
    WHERE NULLIF(number_of_trips, '')::INT > 0
    GROUP BY make || '|' || model || '|' || year || '|' || COALESCE(color, 'Unknown'), year
)
SELECT
    v.first_appearance_year,
    ROUND(AVG(t.year::INT), 2)                                                  AS avg_manufacture_year,
    ROUND(AVG(v.vehicle_age_at_entry), 2)                                       AS avg_vehicle_age_at_entry,
    ROUND(SUM(NULLIF(t.number_of_trips, '')::INT)::NUMERIC / COUNT(*), 2)       AS avg_trips_per_vehicle_month,
    ROUND(COUNT(*) FILTER (WHERE t.last_inspection_month IS NOT NULL) * 100.0 /
          NULLIF(COUNT(*), 0), 2)                                               AS inspection_compliance_pct,
    COUNT(DISTINCT v.vehicle_key)                                               AS vehicle_count
FROM tnp_vehicles t
JOIN vehicle_first v
    ON (t.make || '|' || t.model || '|' || t.year || '|' || COALESCE(t.color, 'Unknown')) = v.vehicle_key
WHERE NULLIF(t.number_of_trips, '')::INT > 0
GROUP BY v.first_appearance_year
HAVING COUNT(DISTINCT t.month_reported) >= 6
ORDER BY first_appearance_year;

-- KEY FINDING: Fleet has gotten significantly fresher. 2015 vehicles joined aged 3.1 years,
-- 66.76% compliance. By 2020-2022 vehicles joined near-new (0.07 years), 97-98% compliance.
-- Driver confidence in platform earnings drove shift to newer vehicle registration.
-- 2023-2025 productivity decline is right-censoring — newer vehicles have less time to
-- accumulate trips.


-- ============================================================
-- BLOCK 12 — PEAK HOUR UTILISATION
-- ============================================================

-- ============================================================
-- Q1: 24-hour demand profile with Peak/Shoulder/Off-Peak classification
-- ============================================================

-- One row in base CTE = hour of day

WITH trip_base AS (
    SELECT
        EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP) AS hour_of_day,
        COUNT(*)                                           AS trip_count,
        ROUND((COUNT(*) * 100.0 / SUM(COUNT(*)) OVER ())::NUMERIC, 2)
                                                           AS pct_of_daily_trips,
        ROUND(AVG(fare)::NUMERIC, 2)                       AS avg_fare,
        ROUND(AVG(trip_total)::NUMERIC, 2)                 AS avg_trip_total,
        ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)          AS avg_minutes
    FROM tnp_trips
    WHERE trip_total IS NOT NULL
    GROUP BY 1
),
quantiled AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY trip_count DESC) AS hourly_ntile
    FROM trip_base
)
SELECT
    hour_of_day,
    CASE
        WHEN hourly_ntile = 1 THEN 'Peak'
        WHEN hourly_ntile IN (2,3) THEN 'Shoulder'
        WHEN hourly_ntile = 4 THEN 'Off-Peak'
    END     AS demand_classification,
    trip_count,
    pct_of_daily_trips,
    avg_fare,
    avg_trip_total,
    avg_minutes
FROM quantiled
ORDER BY hour_of_day;

-- KEY FINDING: Two Peak windows — evening (15–18, commuter, $14–16 fare) and late night
-- (0–1, nightlife/airport, $20–33 fare). Off-Peak transition hours (7–9, 19–22) are the
-- scheduling risk — drivers logging off between peak windows creates wait time spikes.


-- ============================================================
-- Q2: Solo vs shared split during Peak hours only
-- ============================================================

-- One row in result = hour + trip type

WITH hourly_totals AS (
    SELECT
        EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP) AS hour_of_day,
        COUNT(*)                                           AS hour_total,
        NTILE(4) OVER (ORDER BY COUNT(*) DESC)             AS hourly_ntile
    FROM tnp_trips
    GROUP BY 1
),
trip_breakdown AS (
    SELECT
        EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP)          AS hour_of_day,
        CASE
            WHEN shared_trip_match = 'false' AND trips_pooled = 1           THEN 'Solo Trip'
            WHEN shared_trip_match = 'true'  AND trips_pooled IN (2,3,4,5) THEN 'Shared Trip'
            ELSE 'Other'
        END                                                          AS trip_type,
        COUNT(*)                                                     AS total_trips,
        ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (
            PARTITION BY EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP)
        ), 2)                                                        AS pct_of_hour_trips,
        ROUND(AVG(fare)::NUMERIC, 2)                                 AS avg_fare,
        ROUND(AVG(trip_total)::NUMERIC, 2)                           AS avg_trip_total,
        ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)                    AS avg_minutes
    FROM tnp_trips
    WHERE trip_total IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    t.hour_of_day,
    t.trip_type,
    t.total_trips,
    t.pct_of_hour_trips,
    t.avg_fare,
    t.avg_trip_total,
    t.avg_minutes
FROM trip_breakdown t
JOIN hourly_totals h ON t.hour_of_day = h.hour_of_day
WHERE h.hourly_ntile = 1
ORDER BY t.hour_of_day, t.trip_type;

-- KEY FINDING: Pooling is effectively dead at peak — 97–98% solo across all Peak hours.
-- Shared trips take 27–28 min vs 14–18 min solo during peak. A driver on a shared trip
-- during hour 1 foregoes $33+ solo fares for a $27 shared fare taking twice as long.
-- Pooling is structurally uncompetitive during peak without driver incentive redesign.


-- ============================================================
-- Q3: Trip duration distribution by hour — predictability analysis
-- ============================================================

-- One row in result = hour of day

WITH hourly_mins AS (
    SELECT
        EXTRACT(HOUR FROM trip_start_timestamp::TIMESTAMP) AS hour_of_day,
        trip_seconds
    FROM tnp_trips
    WHERE trip_total IS NOT NULL
),
aggregating_hours AS (
    SELECT
        hour_of_day,
        ROUND(AVG(trip_seconds / 60)::NUMERIC, 2)                              AS avg_minutes,
        PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY trip_seconds / 60 ASC)    AS p25_minutes,
        PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY trip_seconds / 60 ASC)    AS p50_minutes,
        PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY trip_seconds / 60 ASC)    AS p75_minutes
    FROM hourly_mins
    GROUP BY hour_of_day
),
duration AS (
    SELECT
        *,
        ROUND((p75_minutes - p25_minutes)::NUMERIC, 2) AS duration_spread
    FROM aggregating_hours
)
SELECT
    hour_of_day,
    avg_minutes,
    p25_minutes,
    p50_minutes,
    p75_minutes,
    duration_spread,
    CASE
        WHEN duration_spread > AVG(duration_spread) OVER () THEN 'Unpredictable'
        ELSE 'Predictable'
    END AS predictability
FROM duration
ORDER BY hour_of_day;

-- KEY FINDING: Daytime hours (05–17) are Unpredictable — spread exceeds avg 13-min window
-- due to mixed trip types (short commutes, long airport runs, errands). Late night (0–4)
-- and evening (20–23) are Predictable — homogeneous nightlife trips narrow the variance.
-- Drivers cannot forecast trips-per-hour during daytime, affecting earnings planning.
