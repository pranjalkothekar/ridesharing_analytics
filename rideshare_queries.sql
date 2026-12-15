
create database rideshare;
use rideshare;
RENAME TABLE drivercsv TO drivers,
             usercsv TO users,
             paymentsv TO payments,
             rides_workingcsv To rides,
             supportticketsv TO tickets;
DESCRIBE rides;
DESCRIBE drivers;
DESCRIBE users;
DESCRIBE payments;
DESCRIBE tickets;

SELECT RideDate FROM rides LIMIT 3;
SELECT JoinDate FROM users LIMIT 3;
SELECT OpenDate, CloseDate FROM tickets LIMIT 3;

SET SQL_SAFE_UPDATES = 0;

ALTER TABLE rides ADD COLUMN RideDate_new DATE;

UPDATE rides
SET RideDate_new = STR_TO_DATE(LEFT(RideDate,10), '%d-%m-%Y');

SELECT COUNT(*) FROM rides WHERE RideDate_new IS NULL;   -- expect 0
SELECT RideID, RideDate, RideDate_new FROM rides LIMIT 5;
SELECT MIN(RideDate_new), MAX(RideDate_new) FROM rides;  -- should be Jan to Jul 2025

ALTER TABLE rides DROP COLUMN RideDate;
ALTER TABLE rides CHANGE RideDate_new RideDate DATE;

UPDATE tickets SET CloseDate = NULL WHERE CloseDate = '';

ALTER TABLE users   MODIFY JoinDate DATE;
ALTER TABLE tickets MODIFY OpenDate DATE;
ALTER TABLE tickets MODIFY CloseDate DATE;
ALTER TABLE payments MODIFY PaymentDate DATE;

DESCRIBE rides;
DESCRIBE users;
DESCRIBE tickets;
DESCRIBE payments;   
DESCRIBE drivers;  
SELECT JoinDate FROM drivers LIMIT 5; 
UPDATE drivers SET JoinDate = NULL WHERE JoinDate = '';
ALTER TABLE drivers MODIFY JoinDate DATE;
DESCRIBE drivers;                                   -- JoinDate should say date
SELECT MIN(JoinDate), MAX(JoinDate) FROM drivers;   -- dates should look reasonable
SELECT COUNT(*) FROM drivers WHERE JoinDate IS NULL;

-- 1. All users who joined in 2024 and used a referral.
SELECT * FROM users
WHERE YEAR(JoinDate) = 2024 AND UPPER(ReferralUsed) = 'YES';

-- 2. List all rides over 30 km that were paid by Wallet and completed successfully.
SELECT *
FROM rides
WHERE Distance_km > 30 AND PaymentMethod = 'Wallet' AND Status = 'Completed';

-- 3. Get the count of rides per driver.
SELECT DriverID, COUNT(*) AS ride_count FROM rides
GROUP BY DriverID ORDER BY ride_count DESC;
-- All rides (matches a pivot with no Status filter)
SELECT DriverID, COUNT(*) AS rides
FROM rides GROUP BY DriverID ORDER BY rides DESC;

-- Completed only (matches a pivot filtered to Completed)
SELECT DriverID, COUNT(*) AS rides
FROM rides WHERE Status = 'Completed'
GROUP BY DriverID ORDER BY rides DESC;
-- 4. Which drivers have not completed any rides in the last 60 days?
--    (60 days counted back from the latest ride date in the data)
SELECT d.DriverID, d.Name, d.City, d.VehicleType
FROM drivers d
WHERE NOT EXISTS (
    SELECT 1
    FROM rides r
    WHERE r.DriverID = d.DriverID
      AND r.Status = 'Completed'
      AND r.RideDate >= (SELECT MAX(RideDate) FROM rides) - INTERVAL 60 DAY
);


-- 5. Find all support tickets with status ≠ 'Resolved', showing user name, ride date, and issue type.
SELECT u.Name AS user_name,
       r.RideDate,
       t.IssueType,
       t.Status
FROM tickets t
JOIN users u ON u.UserID = t.UserID
JOIN rides r ON r.RideID = t.RideID
WHERE t.Status <> 'Resolved';


-- 6. Get average fare per vehicle type.
use rideshare;
SELECT d.VehicleType,
       ROUND(AVG(r.Fare), 2) AS avg_fare
FROM rides r
JOIN drivers d ON d.DriverID = r.DriverID
GROUP BY d.VehicleType
ORDER BY avg_fare DESC;




-- 7. How many rides were completed for each payment method per city?
SELECT Start_Location AS city,
       PaymentMethod,
       COUNT(*) AS completed_rides
FROM rides
WHERE Status = 'Completed'
GROUP BY Start_Location, PaymentMethod
ORDER BY city, completed_rides DESC;


-- 8. Get average distance and duration per driver.
SELECT DriverID,
       ROUND(AVG(Distance_km), 1)  AS avg_distance_km,
       ROUND(AVG(Duration_min), 1) AS avg_duration_min
FROM rides
GROUP BY DriverID
ORDER BY DriverID;

-- 9. Which drivers have the highest tip-to-fare ratio on average?
use rideshare;
SELECT DriverID,
       COUNT(*) AS rides,
       ROUND(AVG(Tip / Fare), 3) AS avg_tip_to_fare_ratio
FROM rides
WHERE Fare > 0
GROUP BY DriverID
ORDER BY avg_tip_to_fare_ratio DESC
LIMIT 10;
SELECT ROUND(AVG(Tip / Fare), 3) FROM rides WHERE Fare > 0;


-- 10. Show total number of support tickets per issue type per city.
--     (city = the user's city)
SELECT u.City,
       t.IssueType,
       COUNT(*) AS ticket_count
FROM tickets t
JOIN users u ON u.UserID = t.UserID
GROUP BY u.City, t.IssueType
ORDER BY u.City, ticket_count DESC;


-- 11. Rank drivers within each city by total rides completed.
SELECT d.City,
       d.DriverID,
       COUNT(*) AS completed_rides,
       RANK() OVER (PARTITION BY d.City ORDER BY COUNT(*) DESC) AS city_rank
FROM rides r
JOIN drivers d ON d.DriverID = r.DriverID
WHERE r.Status = 'Completed'
GROUP BY d.City, d.DriverID
ORDER BY d.City, city_rank;


-- 12. Calculate cumulative revenue per user ordered by RideDate.
SELECT UserID,
       RideID,
       RideDate,
       Fare + Tip AS ride_revenue,
       SUM(Fare + Tip) OVER (
           PARTITION BY UserID
           ORDER BY RideDate, RideID
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS cumulative_revenue
FROM rides
WHERE Status = 'Completed'
ORDER BY UserID, RideDate, RideID;


-- 13. Find the last ride date for each user.
SELECT UserID,
       MAX(RideDate) AS last_ride_date
FROM rides
GROUP BY UserID
ORDER BY last_ride_date DESC;


-- 14. For each ride, show the average fare given by that user (up to that point).
SELECT UserID,
       RideID,
       RideDate,
       Fare,
       ROUND(AVG(Fare) OVER (
           PARTITION BY UserID
           ORDER BY RideDate, RideID
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ), 2) AS running_avg_fare
FROM rides
ORDER BY UserID, RideDate, RideID;


-- 15. Find users who have submitted support tickets but never tipped on any ride.
SELECT DISTINCT t.UserID
FROM tickets t
WHERE NOT EXISTS (
    SELECT 1
    FROM rides r
    WHERE r.UserID = t.UserID
      AND r.Tip > 0
);


-- 16. Use a CTE to find drivers whose monthly average rating is increasing for the past 3 months.
--     (3 months = the latest month in the data and the 2 months before it)
WITH monthly AS (
    SELECT DriverID,
           DATE_FORMAT(RideDate, '%Y-%m') AS ym,
           AVG(Rating) AS avg_rating
    FROM rides
    WHERE Status = 'Completed'
    GROUP BY DriverID, DATE_FORMAT(RideDate, '%Y-%m')
),
lagged AS (
    SELECT DriverID,
           ym,
           avg_rating,
           LAG(avg_rating, 1) OVER (PARTITION BY DriverID ORDER BY ym) AS prev_1,
           LAG(avg_rating, 2) OVER (PARTITION BY DriverID ORDER BY ym) AS prev_2
    FROM monthly
)
SELECT DriverID,
       ym AS latest_month,
       ROUND(prev_2, 2)     AS rating_2_months_ago,
       ROUND(prev_1, 2)     AS rating_1_month_ago,
       ROUND(avg_rating, 2) AS rating_latest
FROM lagged
WHERE ym = (SELECT MAX(DATE_FORMAT(RideDate, '%Y-%m')) FROM rides)
  AND avg_rating > prev_1
  AND prev_1 > prev_2;


-- 17. Using a subquery, return the top 3 cities by total revenue.
SELECT city, total_revenue
FROM (
    SELECT Start_Location AS city,
           SUM(Fare + Tip) AS total_revenue FROM rides
    WHERE Status = 'Completed'
    GROUP BY Start_Location
) AS city_revenue
ORDER BY total_revenue DESC LIMIT 3;


-- 18. For each driver, find how many rides they completed in the same city as their home city
--     (e.g., if Driver is from Delhi and took 3 rides starting from Delhi, then show count = 3).
SELECT d.DriverID,
       d.City AS home_city,
       COUNT(r.RideID) AS rides_in_home_city
FROM drivers d
LEFT JOIN rides r
       ON r.DriverID = d.DriverID
      AND r.Status = 'Completed'
      AND r.Start_Location = d.City
GROUP BY d.DriverID, d.City
ORDER BY rides_in_home_city DESC;


-- 19. Identify the most commonly used vehicle type among drivers with more than 1000 rides.
--     NOTE: may return no rows. Check with: SELECT MAX(TotalRides) FROM drivers;
SELECT VehicleType,
       COUNT(*) AS driver_count
FROM drivers
WHERE TotalRides > 1000
GROUP BY VehicleType
ORDER BY driver_count DESC
LIMIT 1;


-- 20. Which users have taken more than 5 rides but have no payments marked as 'Success'?
SELECT u.UserID, u.Name
FROM users u
WHERE (SELECT COUNT(*) FROM rides r WHERE r.UserID = u.UserID) > 5
  AND NOT EXISTS (
      SELECT 1
      FROM rides r
      JOIN payments p ON p.RideID = r.RideID
      WHERE r.UserID = u.UserID
        AND p.Status = 'Success'
  );


-- 21. Find drivers with the highest average fare per minute (Fare / Duration) for rides over 10km.
use rideshare;
SELECT DriverID,
       ROUND(AVG(Fare / Duration_min), 2) AS avg_fare_per_min
FROM rides
WHERE Distance_km > 10
  AND Duration_min > 0
GROUP BY DriverID
ORDER BY avg_fare_per_min DESC
LIMIT 10;

use rideshare;
SELECT COUNT(*) FROM rides;
SELECT SUM(Fare+Tip) FROM rides WHERE Status='Completed';
SELECT ROUND(100*SUM(Status='Completed')/COUNT(*),1) FROM rides;
SELECT ROUND(AVG(Fare),2) FROM rides;
SELECT ROUND(100*SUM(Status<>'Success')/COUNT(*),1) FROM payments;

select RideDate from rides order by RideDate DESC ;

WITH d AS (
  SELECT DriverID, COUNT(*) AS rides,
         AVG(CASE WHEN Status='Completed' THEN Rating END) AS avg_rating,
         SUM(Status='Cancelled')/COUNT(*) AS cancel_rate
  FROM rides GROUP BY DriverID
),
scored AS (
  SELECT *,
         PERCENT_RANK() OVER (ORDER BY avg_rating)       AS r_rating,
         PERCENT_RANK() OVER (ORDER BY rides)            AS r_volume,
         PERCENT_RANK() OVER (ORDER BY cancel_rate DESC) AS r_cancel
  FROM d
),
top_drivers AS (
  SELECT s.DriverID, dr.Name, dr.City, dr.VehicleType, s.rides,
         ROUND(s.avg_rating,2) AS avg_rating, ROUND(s.cancel_rate,3) AS cancel_rate,
         ROUND((s.r_rating + s.r_volume + s.r_cancel)/3, 3) AS score
  FROM scored s JOIN drivers dr ON dr.DriverID = s.DriverID
  ORDER BY score DESC LIMIT 16
)
SELECT * FROM top_drivers;
-- For patterns, replace the last line with:
-- SELECT City, VehicleType, COUNT(*) AS drivers_in_top5pct
-- FROM top_drivers GROUP BY City, VehicleType ORDER BY drivers_in_top5pct DESC;

SELECT Start_Location, End_Location, COUNT(*) AS rides,
       ROUND(AVG(Distance_km),1) AS avg_km, ROUND(AVG(Duration_min),1) AS avg_min,
       ROUND(AVG(Duration_min / Distance_km),2) AS min_per_km
FROM rides
WHERE Status = 'Completed' AND Distance_km > 0 AND Distance_km < 30
GROUP BY Start_Location, End_Location
HAVING COUNT(*) >= 5
ORDER BY min_per_km DESC LIMIT 10;

SELECT p.PromoApplied,
       COUNT(DISTINCT r.UserID) AS users, COUNT(*) AS rides,
       ROUND(COUNT(*)/COUNT(DISTINCT r.UserID),2) AS rides_per_user,
       ROUND(AVG(r.Tip),2) AS avg_tip,
       ROUND(100*AVG(r.Tip/r.Fare),2) AS avg_tip_pct
FROM rides r JOIN payments p ON p.RideID = r.RideID
WHERE r.Fare > 0
GROUP BY p.PromoApplied;

WITH per_driver AS (
  SELECT d.DriverID, d.Name, d.City, d.VehicleType, d.JoinDate,
         COUNT(r.RideID) AS rides, AVG(r.Rating) AS avg_rating,
         COUNT(r.RideID) / (DATEDIFF((SELECT MAX(RideDate) FROM rides),
                            GREATEST(d.JoinDate, (SELECT MIN(RideDate) FROM rides))) + 1) AS rides_per_day
  FROM drivers d
  LEFT JOIN rides r ON r.DriverID = d.DriverID AND r.Status = 'Completed'
  GROUP BY d.DriverID, d.Name, d.City, d.VehicleType, d.JoinDate
)
SELECT p.*,
       (SELECT AVG(rides_per_day) FROM per_driver) AS avg_rides_per_day_all,
       (SELECT AVG(avg_rating) FROM per_driver)    AS avg_rating_all
FROM per_driver p
WHERE p.JoinDate >= (SELECT MAX(RideDate) FROM rides) - INTERVAL 3 MONTH
  AND p.rides_per_day > (SELECT AVG(rides_per_day) FROM per_driver)
  AND p.avg_rating    > (SELECT AVG(avg_rating) FROM per_driver);

WITH u AS (
  SELECT UserID,
         SUM(RideDate >  (SELECT MAX(RideDate) FROM rides) - INTERVAL 90 DAY) AS last_90,
         SUM(RideDate <= (SELECT MAX(RideDate) FROM rides) - INTERVAL 90 DAY
             AND RideDate > (SELECT MAX(RideDate) FROM rides) - INTERVAL 180 DAY) AS prev_90,
         ROUND(AVG(Rating),2) AS avg_rating
  FROM rides GROUP BY UserID
)
SELECT u.*, (SELECT COUNT(*) FROM tickets t WHERE t.UserID = u.UserID) AS tickets
FROM u
WHERE prev_90 >= 2 AND last_90 <= prev_90 * 0.5
ORDER BY prev_90 DESC;
SELECT IssueType, COUNT(*) FROM tickets GROUP BY IssueType;
SELECT PaymentMethod, COUNT(*) AS payments,
       SUM(Status <> 'Success') AS failed,
       ROUND(100*SUM(Status <> 'Success')/COUNT(*),1) AS failure_pct
FROM payments GROUP BY PaymentMethod ORDER BY failure_pct DESC;
 
SELECT IssueType, COUNT(*) AS tickets FROM tickets GROUP BY IssueType;

-- Users with many cancellations
SELECT DriverID, COUNT(*) AS rides, SUM(Status='Cancelled') AS cancelled,
       ROUND(100*SUM(Status='Cancelled')/COUNT(*),1) AS cancel_pct
FROM rides GROUP BY DriverID and HAVING COUNT(*) >= 8
ORDER BY cancelled DESC, cancel_pct DESC LIMIT 15;
-- For drivers: use DriverID and HAVING COUNT(*) >= 8
 
-- Heavy promo use per user
SELECT r.UserID, COUNT(*) AS payments, SUM(p.PromoApplied='YES') AS promo_uses
FROM payments p JOIN rides r ON r.RideID = p.RideID
GROUP BY r.UserID ORDER BY promo_uses DESC LIMIT 15;

SELECT UserID, COUNT(*) AS rides, SUM(Status='Cancelled') AS cancelled,
       ROUND(100*SUM(Status='Cancelled')/COUNT(*),1) AS cancel_pct
FROM rides
GROUP BY UserID
HAVING COUNT(*) >= 4
ORDER BY cancelled DESC, cancel_pct DESC
LIMIT 15; 


SELECT Start_Location AS city, DAYNAME(RideDate) AS weekday,
       COUNT(*) AS rides, COUNT(DISTINCT DriverID) AS drivers_used,
       ROUND(COUNT(*) / COUNT(DISTINCT DriverID), 2) AS rides_per_driver
FROM rides
GROUP BY Start_Location, DAYNAME(RideDate)
ORDER BY   rides_per_driver DESC LIMIT 15;

WITH rev AS (
  SELECT u.City, SUM(r.Fare + r.Tip) AS revenue, COUNT(DISTINCT u.UserID) AS users
  FROM rides r JOIN users u ON u.UserID = r.UserID
  WHERE r.Status = 'Completed' GROUP BY u.City
),
tk AS (
  SELECT u.City, COUNT(*) AS tickets
  FROM tickets t JOIN users u ON u.UserID = t.UserID GROUP BY u.City
)
SELECT rev.City, rev.users, ROUND(rev.revenue / rev.users, 0) AS revenue_per_user,
       COALESCE(tk.tickets, 0) AS tickets,
       ROUND(100 * COALESCE(tk.tickets, 0) / rev.users, 1) AS tickets_per_100_users
FROM rev LEFT JOIN tk ON tk.City = rev.City
ORDER BY revenue_per_user DESC;

WITH m AS (
  SELECT UserID, DATE_FORMAT(RideDate, '%Y-%m') AS ym, COUNT(*) AS rides
  FROM rides WHERE Status = 'Completed'
  GROUP BY UserID, DATE_FORMAT(RideDate, '%Y-%m')
)
SELECT COUNT(DISTINCT UserID) AS users_over_5,
       ROUND(100 * COUNT(DISTINCT UserID) / (SELECT COUNT(*) FROM users), 2) AS pct_of_users
FROM m WHERE rides >=2;
-- Repeat with: WHERE rides >= 2   (lower threshold)

SELECT d.VehicleType,
       ROUND(SUM(r.Fare)/SUM(r.Distance_km),2) AS fare_per_km,
       ROUND(AVG(r.Rating),2) AS avg_rating, COUNT(*) AS rides
FROM rides r JOIN drivers d ON d.DriverID = r.DriverID
WHERE r.Status = 'Completed'
GROUP BY d.VehicleType ORDER BY fare_per_km DESC;

SELECT IssueType, COUNT(*) AS tickets,
       SUM(Status <> 'Resolved') AS unresolved,
       ROUND(100*SUM(Status <> 'Resolved')/COUNT(*),1) AS unresolved_pct
FROM tickets GROUP BY IssueType ORDER BY unresolved_pct DESC;
 
SELECT Status, COUNT(*) AS tickets FROM tickets GROUP BY Status;



WITH base AS (
  SELECT DriverID, Duration_min / Distance_km AS mpk
  FROM rides
  WHERE Status = 'Completed' AND Distance_km > 0 AND Start_Location = End_Location
)
SELECT DriverID, COUNT(*) AS rides,
       ROUND(AVG(mpk), 2) AS driver_min_per_km,
       ROUND((SELECT AVG(mpk) FROM base), 2) AS overall_min_per_km
FROM base GROUP BY DriverID
HAVING COUNT(*) >= 5 AND AVG(mpk) > (SELECT AVG(mpk) FROM base) * 1.2
ORDER BY driver_min_per_km DESC;

Q14. Active drivers with fewer than 10 rides
SELECT d.DriverID, d.Name, d.City, d.VehicleType, COUNT(r.RideID) AS rides_last_30
FROM drivers d
LEFT JOIN rides r ON r.DriverID = d.DriverID AND r.Status = 'Completed'
     AND r.RideDate > (SELECT MAX(RideDate) FROM rides) - INTERVAL 30 DAY
WHERE UPPER(d.IsActive) IN ('TRUE','YES','1')
GROUP BY d.DriverID, d.Name, d.City, d.VehicleType
HAVING COUNT(r.RideID) < 10
ORDER BY rides_last_30;

Q15. Referral vs non-referral users
SELECT u.ReferralUsed, COUNT(DISTINCT u.UserID) AS users, COUNT(r.RideID) AS rides,
       ROUND(COUNT(r.RideID)/COUNT(DISTINCT u.UserID),2) AS rides_per_user,
       ROUND(SUM(CASE WHEN r.Status='Completed' THEN r.Fare+r.Tip END)/COUNT(DISTINCT u.UserID),0) AS revenue_per_user
FROM users u LEFT JOIN rides r ON r.UserID = u.UserID
GROUP BY u.ReferralUsed;


use rideshare;
SELECT COUNT(*) AS drivers_with_5_plus_same_city_rides
FROM (
  SELECT DriverID
  FROM rides
  WHERE Status = 'Completed' AND Distance_km > 0 AND Start_Location = End_Location
  GROUP BY DriverID
  HAVING COUNT(*) >= 5
) x;
WITH base AS (
  SELECT DriverID, Duration_min / Distance_km AS mpk
  FROM rides
  WHERE Status = 'Completed' AND Distance_km > 0 AND Start_Location = End_Location
)
SELECT DriverID, COUNT(*) AS rides,
       ROUND(AVG(mpk), 2) AS driver_min_per_km,
       ROUND((SELECT AVG(mpk) FROM base), 2) AS overall_min_per_km
FROM base
GROUP BY DriverID
HAVING COUNT(*) >= 5 AND AVG(mpk) > (SELECT AVG(mpk) FROM base) * 1.2
ORDER BY driver_min_per_km DESC;