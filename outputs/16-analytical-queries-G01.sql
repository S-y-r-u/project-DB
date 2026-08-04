-- ============================================================================
-- Analytical Queries — Phase 2 — Group G01
-- DBMS: Microsoft SQL Server
-- Description: All reports from Phase 2 requirement Section 1.3, plus
--              the booking conflict check and room finder queries
--              required for index tuning.
-- Prerequisite: Run all Phase 1 + Phase 2 scripts including data generator.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- REPORT R1: Total Approved Booking Hours per Space per Semester
-- ============================================================================
-- Business question:
--   How many total hours has each space been booked (approved) in a given
--   semester?
-- Target user(s):
--   Facility Manager — for utilization analysis and capacity planning.
-- Explanation:
--   Sums the duration (in hours) of all approved/completed/checked-in bookings
--   for each space within a semester. A "semester" is defined as:
--     Semester 1: August – December
--     Semester 2: January – May
--     Summer:     June – July
-- ----------------------------------------------------------------------------

-- Parameterized version (set semester boundaries):
DECLARE @r1_sem_start DATETIME2 = '2025-08-01';
DECLARE @r1_sem_end   DATETIME2 = '2025-12-31';
DECLARE @r1_sem_label NVARCHAR(30) = 'Semester 1/2025';

SELECT
    @r1_sem_label AS semester,
    b.space_code,
    s.space_name,
    s.space_type,
    COUNT(*) AS total_approved_bookings,
    CAST(SUM(DATEDIFF(MINUTE, b.requested_start_time, b.requested_end_time)) / 60.0 AS DECIMAL(10,2))
        AS total_booking_hours
FROM Bookings b
INNER JOIN Spaces s ON b.space_code = s.space_code
WHERE b.status IN ('Approved', 'Checked In', 'Completed')
  AND b.requested_start_time >= @r1_sem_start
  AND b.requested_start_time < @r1_sem_end
GROUP BY b.space_code, s.space_name, s.space_type
ORDER BY total_booking_hours DESC;
GO

-- All-semesters summary version:
SELECT
    CASE
        WHEN MONTH(b.requested_start_time) BETWEEN 8 AND 12
            THEN 'Sem1/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
        WHEN MONTH(b.requested_start_time) BETWEEN 1 AND 5
            THEN 'Sem2/' + CAST(YEAR(b.requested_start_time) - 1 AS NVARCHAR(4))
        ELSE 'Summer/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
    END AS semester,
    b.space_code,
    s.space_name,
    COUNT(*) AS total_approved_bookings,
    CAST(SUM(DATEDIFF(MINUTE, b.requested_start_time, b.requested_end_time)) / 60.0 AS DECIMAL(10,2))
        AS total_booking_hours
FROM Bookings b
INNER JOIN Spaces s ON b.space_code = s.space_code
WHERE b.status IN ('Approved', 'Checked In', 'Completed')
GROUP BY
    CASE
        WHEN MONTH(b.requested_start_time) BETWEEN 8 AND 12
            THEN 'Sem1/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
        WHEN MONTH(b.requested_start_time) BETWEEN 1 AND 5
            THEN 'Sem2/' + CAST(YEAR(b.requested_start_time) - 1 AS NVARCHAR(4))
        ELSE 'Summer/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
    END,
    b.space_code, s.space_name
ORDER BY semester, total_booking_hours DESC;
GO

-- ============================================================================
-- REPORT R2: Number of Approved Bookings by Weekday and Hour per Semester
-- ============================================================================
-- Business question:
--   What are the peak booking times? Which weekdays and hours are busiest?
-- Target user(s):
--   Facility Manager — for scheduling optimization and staffing decisions.
-- Explanation:
--   Cross-tabulates the number of approved bookings by the day of the week
--   and the starting hour, for a given semester.
-- ----------------------------------------------------------------------------

DECLARE @r2_sem_start DATETIME2 = '2025-08-01';
DECLARE @r2_sem_end   DATETIME2 = '2025-12-31';
DECLARE @r2_sem_label NVARCHAR(30) = 'Semester 1/2025';

SELECT
    @r2_sem_label AS semester,
    DATENAME(WEEKDAY, b.requested_start_time) AS weekday_name,
    DATEPART(WEEKDAY, b.requested_start_time) AS weekday_number,
    DATEPART(HOUR, b.requested_start_time) AS start_hour,
    COUNT(*) AS booking_count
FROM Bookings b
WHERE b.status IN ('Approved', 'Checked In', 'Completed')
  AND b.requested_start_time >= @r2_sem_start
  AND b.requested_start_time < @r2_sem_end
GROUP BY
    DATENAME(WEEKDAY, b.requested_start_time),
    DATEPART(WEEKDAY, b.requested_start_time),
    DATEPART(HOUR, b.requested_start_time)
ORDER BY weekday_number, start_hour;
GO

-- All-semesters version:
SELECT
    CASE
        WHEN MONTH(b.requested_start_time) BETWEEN 8 AND 12
            THEN 'Sem1/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
        WHEN MONTH(b.requested_start_time) BETWEEN 1 AND 5
            THEN 'Sem2/' + CAST(YEAR(b.requested_start_time) - 1 AS NVARCHAR(4))
        ELSE 'Summer/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
    END AS semester,
    DATENAME(WEEKDAY, b.requested_start_time) AS weekday_name,
    DATEPART(WEEKDAY, b.requested_start_time) AS weekday_number,
    DATEPART(HOUR, b.requested_start_time) AS start_hour,
    COUNT(*) AS booking_count
FROM Bookings b
WHERE b.status IN ('Approved', 'Checked In', 'Completed')
GROUP BY
    CASE
        WHEN MONTH(b.requested_start_time) BETWEEN 8 AND 12
            THEN 'Sem1/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
        WHEN MONTH(b.requested_start_time) BETWEEN 1 AND 5
            THEN 'Sem2/' + CAST(YEAR(b.requested_start_time) - 1 AS NVARCHAR(4))
        ELSE 'Summer/' + CAST(YEAR(b.requested_start_time) AS NVARCHAR(4))
    END,
    DATENAME(WEEKDAY, b.requested_start_time),
    DATEPART(WEEKDAY, b.requested_start_time),
    DATEPART(HOUR, b.requested_start_time)
ORDER BY semester, weekday_number, start_hour;
GO

-- ============================================================================
-- REPORT R3: Available Spaces by Capacity and Facility List within a Time Period
-- ============================================================================
-- Business question:
--   Which spaces are available during a given time period, have at least
--   the required capacity, and contain all specified facilities?
-- Target user(s):
--   All users — for finding a suitable room to book.
-- Explanation:
--   This is the "room finder" query. It filters by:
--   1. Space is not Under Maintenance, Temporarily Closed, or Retired.
--   2. No overlapping approved/checked-in bookings during the requested period.
--   3. No active Out-of-Service maintenance overlapping the period.
--   4. Capacity >= required capacity.
--   5. Space contains ALL required facilities (uses relational division).
-- ----------------------------------------------------------------------------

-- Parameters: time period, minimum capacity, required facilities
DECLARE @r3_start    DATETIME2 = '2025-10-15 09:00:00';
DECLARE @r3_end      DATETIME2 = '2025-10-15 12:00:00';
DECLARE @r3_min_cap  INT = 30;

-- Required facilities (put desired facility names here)
DECLARE @RequiredFacilities TABLE (facility_name NVARCHAR(100));
INSERT INTO @RequiredFacilities VALUES (N'Projector'), (N'Whiteboard');

DECLARE @required_count INT = (SELECT COUNT(*) FROM @RequiredFacilities);

SELECT
    s.space_code,
    s.space_name,
    s.space_type,
    s.building,
    s.floor,
    s.room_number,
    s.capacity,
    s.auto_approve_eligible,
    -- List facilities as comma-separated string
    STUFF((
        SELECT ', ' + f2.facility_name
        FROM Facilities f2
        WHERE f2.space_code = s.space_code
        ORDER BY f2.facility_name
        FOR XML PATH(''), TYPE
    ).value('.', 'NVARCHAR(MAX)'), 1, 2, '') AS available_facilities
FROM Spaces s
WHERE s.current_status IN ('Available', 'In Use')
  AND s.capacity >= @r3_min_cap
  -- No overlapping approved/checked-in bookings
  AND NOT EXISTS (
      SELECT 1
      FROM Bookings b
      WHERE b.space_code = s.space_code
        AND b.status IN ('Approved', 'Checked In')
        AND b.requested_start_time < @r3_end
        AND @r3_start < b.requested_end_time
  )
  -- No active Out-of-Service maintenance overlapping
  AND NOT EXISTS (
      SELECT 1
      FROM MaintenanceRecords m
      WHERE m.space_code = s.space_code
        AND m.status IN ('Reported', 'In Progress')
        AND m.impact_level = 'Out-of-Service'
        AND (m.start_time IS NULL OR m.start_time < @r3_end)
        AND (m.completion_time IS NULL OR @r3_start < m.completion_time)
  )
  -- Has ALL required facilities (relational division)
  AND (
      SELECT COUNT(DISTINCT f.facility_name)
      FROM Facilities f
      INNER JOIN @RequiredFacilities rf ON f.facility_name = rf.facility_name
      WHERE f.space_code = s.space_code
  ) = @required_count
ORDER BY s.capacity, s.space_type;
GO

-- ============================================================================
-- REPORT R4: Affected Bookings When Maintenance Escalated to Out-of-Service
-- ============================================================================
-- Business question:
--   Which approved bookings are affected when a maintenance record is
--   escalated from Advisory to Out-of-Service?
-- Target user(s):
--   Facility Staff / Facility Manager — to contact affected requesters.
-- Explanation:
--   Given a maintenance record ID, finds all approved/checked-in bookings
--   for the same space that overlap the maintenance period. This query is
--   used after an escalation event to identify bookings that need follow-up.
-- ----------------------------------------------------------------------------

-- Parameter: maintenance record that was escalated
DECLARE @r4_maintenance_id INT;

-- Pick a sample maintenance record (first Out-of-Service one that has
-- overlapping bookings)
SELECT TOP 1 @r4_maintenance_id = m.maintenance_id
FROM MaintenanceRecords m
WHERE m.impact_level = 'Out-of-Service'
  AND m.status IN ('Reported', 'In Progress')
  AND EXISTS (
      SELECT 1 FROM Bookings b
      WHERE b.space_code = m.space_code
        AND b.status IN ('Approved', 'Checked In')
        AND b.requested_start_time < ISNULL(m.completion_time, '9999-12-31')
        AND ISNULL(m.start_time, '1900-01-01') < b.requested_end_time
  )
ORDER BY m.maintenance_id;

-- If no suitable maintenance record, pick any Out-of-Service one
IF @r4_maintenance_id IS NULL
    SELECT TOP 1 @r4_maintenance_id = maintenance_id
    FROM MaintenanceRecords
    WHERE impact_level = 'Out-of-Service'
    ORDER BY maintenance_id;

PRINT 'Using maintenance_id = ' + ISNULL(CAST(@r4_maintenance_id AS NVARCHAR(10)), 'NULL');

-- Find affected bookings
SELECT
    m.maintenance_id,
    m.space_code,
    m.problem_description,
    m.impact_level,
    m.start_time AS maintenance_start,
    m.completion_time AS maintenance_end,
    b.booking_id,
    b.requester_id,
    u.full_name AS requester_name,
    u.email AS requester_email,
    u.phone_number AS requester_phone,
    b.requested_start_time AS booking_start,
    b.requested_end_time AS booking_end,
    b.purpose_of_use,
    b.booking_type,
    b.status AS booking_status
FROM MaintenanceRecords m
INNER JOIN Bookings b
    ON b.space_code = m.space_code
    AND b.status IN ('Approved', 'Checked In')
    AND b.requested_start_time < ISNULL(m.completion_time, '9999-12-31')
    AND ISNULL(m.start_time, '1900-01-01') < b.requested_end_time
INNER JOIN Users u ON b.requester_id = u.user_id
WHERE m.maintenance_id = @r4_maintenance_id
ORDER BY b.requested_start_time;
GO

-- ============================================================================
-- QUERY Q1: Booking Conflict Check (for Index Tuning)
-- ============================================================================
-- Business question:
--   Does a proposed booking overlap with any existing approved/checked-in
--   booking for the same space?
-- Target user(s):
--   System (stored procedures sp_CreateBooking, sp_ApproveBooking).
-- Explanation:
--   This is the core operational query used in every booking creation and
--   approval operation. Performance is critical under high concurrency.
-- ----------------------------------------------------------------------------

DECLARE @q1_space NVARCHAR(20) = N'CR-01';
DECLARE @q1_start DATETIME2 = '2025-10-15 10:00:00';
DECLARE @q1_end   DATETIME2 = '2025-10-15 12:00:00';

SELECT
    b.booking_id,
    b.space_code,
    b.requested_start_time,
    b.requested_end_time,
    b.status
FROM Bookings b
WHERE b.space_code = @q1_space
  AND b.status IN ('Approved', 'Checked In')
  AND b.requested_start_time < @q1_end
  AND @q1_start < b.requested_end_time;
GO

-- ============================================================================
-- QUERY Q2: Room Finder (for Index Tuning)
-- ============================================================================
-- Business question:
--   Find available spaces matching capacity and facility requirements
--   within a given time period.
-- Target user(s):
--   All users searching for a room to book.
-- Explanation:
--   Same as Report R3 above but isolated for index tuning analysis.
--   The key performance bottleneck is the NOT EXISTS subquery on Bookings.
-- ----------------------------------------------------------------------------

DECLARE @q2_start   DATETIME2 = '2025-10-15 09:00:00';
DECLARE @q2_end     DATETIME2 = '2025-10-15 12:00:00';
DECLARE @q2_min_cap INT = 20;

SELECT
    s.space_code,
    s.space_name,
    s.space_type,
    s.capacity,
    s.building,
    s.floor,
    s.room_number
FROM Spaces s
WHERE s.current_status IN ('Available', 'In Use')
  AND s.capacity >= @q2_min_cap
  AND NOT EXISTS (
      SELECT 1
      FROM Bookings b
      WHERE b.space_code = s.space_code
        AND b.status IN ('Approved', 'Checked In')
        AND b.requested_start_time < @q2_end
        AND @q2_start < b.requested_end_time
  )
  AND NOT EXISTS (
      SELECT 1
      FROM MaintenanceRecords m
      WHERE m.space_code = s.space_code
        AND m.status IN ('Reported', 'In Progress')
        AND m.impact_level = 'Out-of-Service'
        AND (m.start_time IS NULL OR m.start_time < @q2_end)
        AND (m.completion_time IS NULL OR @q2_start < m.completion_time)
  )
ORDER BY s.capacity;
GO
