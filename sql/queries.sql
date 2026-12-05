CREATE DATABASE IF NOT EXISTS temperature_project;
USE temperature_project;

SELECT COUNT(*) FROM cleaned_station_temperature;   

ALTER TABLE cleaned_station_temperature
ADD COLUMN temp_category VARCHAR(20)
GENERATED ALWAYS AS (
    CASE
        WHEN Average_Temperature_C < 0  THEN 'Extreme Cold'
        WHEN Average_Temperature_C < 10 THEN 'Cold'
        WHEN Average_Temperature_C < 20 THEN 'Mild'
        WHEN Average_Temperature_C < 27 THEN 'Warm'
        ELSE 'Hot'
    END
) STORED;

CREATE INDEX idx_category ON cleaned_station_temperature(temp_category);

SELECT temp_category, COUNT(*) FROM cleaned_station_temperature GROUP BY temp_category;
 
-- 1: Top 10 Hottest Countries

SELECT Country_Code, ROUND(AVG(Average_Temperature_C),2) AS avg_temperature, COUNT(*) AS record_count
FROM cleaned_station_temperature
GROUP BY Country_Code
HAVING COUNT(*) >= 100
ORDER BY avg_temperature DESC
LIMIT 10;


-- 2: Record Count and % Share per Temperature Category

SELECT temp_category, COUNT(*) AS record_count,
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM cleaned_station_temperature), 2) AS pct_share
FROM cleaned_station_temperature
GROUP BY temp_category
ORDER BY record_count DESC;

-- 3: Countries with Highest % of Extreme-Cold Months

SELECT Country_Code,
       ROUND(SUM(CASE WHEN temp_category='Extreme Cold' THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 2) AS extreme_cold_pct,
       COUNT(*) AS record_count
FROM cleaned_station_temperature
GROUP BY Country_Code
HAVING COUNT(*) >= 100
ORDER BY extreme_cold_pct DESC
LIMIT 10;


-- 4: Average Temperature and 3-Month Rolling Average by Category

SELECT temp_category,
       ROUND(AVG(Average_Temperature_C),2) AS mean_temp,
       ROUND(AVG(Rolling_3M_Avg_C),3) AS mean_rolling_3m,
       ROUND(STDDEV(Average_Temperature_C),2) AS temp_stddev
FROM cleaned_station_temperature
GROUP BY temp_category
ORDER BY mean_temp;

-- 5: Rank Months Within Each Country

SELECT Country_Code, Date, Average_Temperature_C,
       RANK() OVER (PARTITION BY Country_Code ORDER BY Average_Temperature_C DESC) AS rank_in_country
FROM cleaned_station_temperature
ORDER BY Country_Code, rank_in_country
LIMIT 20;

-- 6: ROW_NUMBER vs. RANK vs. DENSE_RANK

SELECT Country_Code, Date, Average_Temperature_C,
       ROW_NUMBER() OVER (ORDER BY Average_Temperature_C DESC) AS row_num,
       RANK() OVER (ORDER BY Average_Temperature_C DESC) AS rnk,
       DENSE_RANK() OVER (ORDER BY Average_Temperature_C DESC) AS dense_rnk
FROM cleaned_station_temperature
LIMIT 15;

-- 7: Running (12-Month Rolling) Average per Station, India

SELECT Station_ID, Station_Name, Date, Average_Temperature_C,
       ROUND(AVG(Average_Temperature_C) OVER (
           PARTITION BY Station_ID ORDER BY Date
           ROWS BETWEEN 11 PRECEDING AND CURRENT ROW
       ), 2) AS rolling_12mo_avg
FROM cleaned_station_temperature
WHERE Country_Code = 'IN'
ORDER BY Station_ID, Date;


-- 8: LAG/LEAD Month-over-Month Comparison, India

SELECT Station_ID, Station_Name, Date, Average_Temperature_C,
       LAG(Average_Temperature_C)  OVER (PARTITION BY Station_ID ORDER BY Date) AS prev_month_temp,
       LEAD(Average_Temperature_C) OVER (PARTITION BY Station_ID ORDER BY Date) AS next_month_temp,
       ROUND(Average_Temperature_C - LAG(Average_Temperature_C) OVER (PARTITION BY Station_ID ORDER BY Date), 2) AS mom_change
FROM cleaned_station_temperature
WHERE Country_Code = 'IN'
ORDER BY Station_ID, Date
LIMIT 20;

-- 9: Countries Above the Global Average (Subquery)

SELECT Country_Code, ROUND(AVG(Average_Temperature_C),2) AS avg_temperature
FROM cleaned_station_temperature
GROUP BY Country_Code
HAVING AVG(Average_Temperature_C) > (SELECT AVG(Average_Temperature_C) FROM cleaned_station_temperature)
ORDER BY avg_temperature DESC;

-- 10: Same Result Rewritten as a CTE

WITH country_avg AS (
    SELECT Country_Code, AVG(Average_Temperature_C) AS avg_temp_country
    FROM cleaned_station_temperature
    GROUP BY Country_Code
),
global_avg AS (
    SELECT AVG(Average_Temperature_C) AS avg_temp_global FROM cleaned_station_temperature
)
SELECT c.Country_Code, ROUND(c.avg_temp_country,2) AS avg_temperature
FROM country_avg c, global_avg g
WHERE c.avg_temp_country > g.avg_temp_global
ORDER BY avg_temperature DESC;

-- 11: EXISTS Pattern

SELECT DISTINCT a.Country_Code
FROM cleaned_station_temperature a
WHERE EXISTS (
    SELECT 1 FROM cleaned_station_temperature b
    WHERE b.Country_Code = a.Country_Code AND b.temp_category = 'Extreme Cold'
)
ORDER BY a.Country_Code;

-- 12: Classify Records via CASE (SQL-side re-derivation)

SELECT Country_Code, Date, Average_Temperature_C,
       CASE
           WHEN Average_Temperature_C < 0  THEN 'Extreme Cold'
           WHEN Average_Temperature_C < 10 THEN 'Cold'
           WHEN Average_Temperature_C < 20 THEN 'Mild'
           WHEN Average_Temperature_C < 27 THEN 'Warm'
           ELSE 'Hot'
       END AS derived_category
FROM cleaned_station_temperature
LIMIT 20;


-- 13: Self-Join: Hottest and Coldest Month per Country

SELECT hot.Country_Code,
       hot.Date  AS hottest_month, hot.Average_Temperature_C  AS hottest_temp,
       cold.Date AS coldest_month, cold.Average_Temperature_C AS coldest_temp,
       ROUND(hot.Average_Temperature_C - cold.Average_Temperature_C, 2) AS amplitude
FROM (SELECT Country_Code, Date, Average_Temperature_C, RANK() OVER (PARTITION BY Country_Code ORDER BY Average_Temperature_C DESC) rnk
      FROM cleaned_station_temperature) hot
JOIN (SELECT Country_Code, Date, Average_Temperature_C, RANK() OVER (PARTITION BY Country_Code ORDER BY Average_Temperature_C ASC) rnk
      FROM cleaned_station_temperature) cold
  ON hot.Country_Code = cold.Country_Code
WHERE hot.rnk = 1 AND cold.rnk = 1
ORDER BY amplitude DESC
LIMIT 10;

-- 14: UNION: Combined Extreme Watchlist

SELECT Country_Code, Date, Average_Temperature_C, 'EXTREME_HEAT_WATCH' AS list_type
FROM cleaned_station_temperature WHERE temp_category = 'Hot' AND Average_Temperature_C > 35
UNION
SELECT Country_Code, Date, Average_Temperature_C, 'EXTREME_COLD_WATCH' AS list_type
FROM cleaned_station_temperature WHERE temp_category = 'Extreme Cold' AND Average_Temperature_C < -20
ORDER BY list_type, Average_Temperature_C DESC;

-- 15: Reusable View: Country Summary

DROP VIEW IF EXISTS country_summary;
CREATE VIEW country_summary AS
SELECT Country_Code,
       COUNT(*) AS record_count,
       ROUND(AVG(Average_Temperature_C),2) AS avg_temp,
       ROUND(MIN(Average_Temperature_C),2) AS min_temp,
       ROUND(MAX(Average_Temperature_C),2) AS max_temp,
       ROUND(MAX(Average_Temperature_C) - MIN(Average_Temperature_C),2) AS seasonal_amplitude
FROM cleaned_station_temperature
GROUP BY Country_Code;
 
SELECT * FROM country_summary ORDER BY avg_temp DESC LIMIT 10;

-- 16: Stored Procedure: Parameterized Top-N Countries


DROP PROCEDURE IF EXISTS GetTopWarmingCountries;
DELIMITER //
CREATE PROCEDURE GetTopWarmingCountries(IN min_records INT, IN top_n INT)
BEGIN
    SELECT Country_Code, ROUND(AVG(Average_Temperature_C),2) AS avg_temp, COUNT(*) AS record_count
    FROM cleaned_station_temperature
    GROUP BY Country_Code
    HAVING COUNT(*) >= min_records
    ORDER BY avg_temp DESC
    LIMIT top_n;
END //
DELIMITER ;
 
CALL GetTopWarmingCountries(100, 5);

-- 17: GROUP BY with ROLLUP (Grand Total Row)

SELECT
    COALESCE(Country_Code, 'GRAND TOTAL') AS Country_Code,
    ROUND(AVG(Average_Temperature_C),2) AS avg_temp,
    COUNT(*) AS record_count
FROM cleaned_station_temperature
WHERE Country_Code IN ('IN','CH','BR','NI')
GROUP BY Country_Code WITH ROLLUP;

-- 18: NTILE: Quartile Bucketing of Records by Temperature

SELECT Station_ID, Date, Average_Temperature_C,
       NTILE(4) OVER (ORDER BY Average_Temperature_C) AS temp_quartile
FROM cleaned_station_temperature
WHERE Country_Code = 'IN';

-- 19: Correlated Subquery: Records Above Their Own Country's Average

SELECT a.Country_Code, a.Date, a.Average_Temperature_C
FROM cleaned_station_temperature a
JOIN (
    SELECT Country_Code, AVG(Average_Temperature_C) AS country_avg
    FROM cleaned_station_temperature
    GROUP BY Country_Code
) b ON b.Country_Code = a.Country_Code
WHERE a.Average_Temperature_C > b.country_avg
ORDER BY a.Country_Code, a.Date
LIMIT 20;

-- 20: Multi-Level CTE: Top-3 Countries' Decade Detail

WITH ranked_countries AS (
    SELECT Country_Code, ROUND(AVG(Average_Temperature_C),2) AS avg_temp
    FROM cleaned_station_temperature
    GROUP BY Country_Code
    HAVING COUNT(*) >= 100
    ORDER BY avg_temp DESC
    LIMIT 3
),
decade_detail AS (
    SELECT ct.Country_Code, (ct.Year DIV 10)*10 AS decade_start,
           ROUND(AVG(ct.Average_Temperature_C),2) AS decade_avg_temp
    FROM cleaned_station_temperature ct
    JOIN ranked_countries rc ON ct.Country_Code = rc.Country_Code
    GROUP BY ct.Country_Code, (ct.Year DIV 10)*10
)
SELECT * FROM decade_detail ORDER BY Country_Code, decade_start;

SELECT COUNT(*) AS total_rows FROM cleaned_station_temperature; 

