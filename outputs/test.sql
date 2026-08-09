USE SpaceBookingDB;
GO

INSERT INTO Facilities (space_code, facility_name, condition)
VALUES
    (N'CS-102', N'Projector',            N'Good');
GO

SELECT * FROM Bookings;
GO

UPDATE Bookings
SET status = 'Approved'
WHERE booking_id = 5
GO

INSERT INTO Bookings (requester_id, space_code,
    requested_start_time, requested_end_time,
    purpose_of_use, expected_participants, booking_type, status,
    approver_id, decision_time, decision_note, rejection_reason,
    actual_start_time, check_in_person_id, initial_condition,
    actual_end_time, final_condition, usage_notes)
VALUES
    (1,        
     N'CS-101',
     '2026-06-23 12:00:00', '2026-06-23 11:00:00',
     N'CS301 — Introduction to Database Systems lecture',
     180, N'Lecture', N'Completed',
     4,        
     '2026-06-16 10:00:00',
     N'Approved — standard lecture slot.',
     NULL,
     '2026-06-23 08:55:00', 3,  
     N'All equipment functional. Room clean and ready.',
     '2026-06-23 11:10:00', 
     N'Projector off. Whiteboard cleaned. Room tidy.',
     N'180 students attended. Finished on time.');
GO

-- 11:50:30 PM
-- Started executing query at  Line 1
-- Commands completed successfully.
-- 11:50:30 PM
-- Started executing query at  Line 3
-- Msg 547, Level 16, State 0, Line 4
-- The INSERT statement conflicted with the FOREIGN KEY constraint "FK_Facilities_SpaceCode". The conflict occurred in database "SpaceBookingDB", table "dbo.Spaces", column 'space_code'.
-- The statement has been terminated.
-- 11:50:30 PM
-- Started executing query at  Line 8
-- (11 rows affected)
-- 11:50:30 PM
-- Started executing query at  Line 11
-- Msg 547, Level 16, State 0, Line 12
-- The UPDATE statement conflicted with the CHECK constraint "CK_Bookings_Decision". The conflict occurred in database "SpaceBookingDB", table "dbo.Bookings".
-- The statement has been terminated.
-- 11:50:30 PM
-- Started executing query at  Line 16
-- Msg 547, Level 16, State 0, Line 17
-- The INSERT statement conflicted with the CHECK constraint "CK_Bookings_TimeRange". The conflict occurred in database "SpaceBookingDB", table "dbo.Bookings".
-- The statement has been terminated.
-- Total execution time: 00:00:00.039

-- ===============================================================================================

-- Drop the Phase 1 index and create the enhanced version.
DROP INDEX IF EXISTS IX_Bookings_SpaceCode_TimeRange ON Bookings;

SELECT * FROM Users;

CHECKPOINT;
DBCC DROPCLEANBUFFERS;

USE SpaceBookingDB;
GO

SET NOCOUNT ON;

-- 1. Create a temporary table to log individual execution metrics
IF OBJECT_ID('tempdb..#BenchmarkResults') IS NOT NULL 
    DROP TABLE #BenchmarkResults;

CREATE TABLE #BenchmarkResults (
    BenchmarkRunId INT IDENTITY(1,1),
    ProcName        NVARCHAR(100),
    RunNumber       INT,
    DurationMS      DECIMAL(18, 3),
    ResultStatus    NVARCHAR(20),
    ResultMessage   NVARCHAR(500)
);

-- Adjust these test parameters to match valid active users/spaces in your DB
DECLARE @requester_id INT = 1;            -- Must be an Active user
DECLARE @approver_id  INT = 3;            -- Must be an Active Facility Staff / Manager
DECLARE @space_code   NVARCHAR(20) = N'TEST-CONC-01';

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2, @t1 DATETIME2;
DECLARE @duration DECIMAL(18, 3);

DECLARE @booking_id INT;
DECLARE @status     NVARCHAR(20);
DECLARE @msg        NVARCHAR(500);
DECLARE @start      DATETIME2, @end DATETIME2;

--------------------------------------------------------------------------------
-- BENCHMARK 1: sp_CreateBooking (100 Runs)
--------------------------------------------------------------------------------
SET @i = 1;
WHILE @i <= 100
BEGIN
    -- Generate non-overlapping time slots for each run so conflict validation runs cleanly
    SET @start = DATEADD(DAY, @i, '2028-01-01 08:00:00');
    SET @end   = DATEADD(HOUR, 2, @start);

    SET @t0 = SYSDATETIME();

    EXEC sp_CreateBooking
        @requester_id          = @requester_id,
        @space_code            = @space_code,
        @start_time            = @start,
        @end_time              = @end,
        @purpose               = N'Performance Benchmark Run',
        @expected_participants = 10,
        @booking_type          = N'Meeting',
        @booking_id            = @booking_id OUTPUT,
        @result_status         = @status OUTPUT,
        @result_message        = @msg OUTPUT;

    SET @t1 = SYSDATETIME();
    SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;

    INSERT INTO #BenchmarkResults (ProcName, RunNumber, DurationMS, ResultStatus, ResultMessage)
    VALUES ('sp_CreateBooking', @i, @duration, @status, @msg);

    SET @i = @i + 1;
END;

--------------------------------------------------------------------------------
-- BENCHMARK 2: sp_ApproveBooking (100 Runs)
--------------------------------------------------------------------------------
-- Fetch the pending booking IDs created in Benchmark 1 to perform approvals
DECLARE @PendingBookings TABLE (RowNumber INT IDENTITY(1,1), BookingID INT);

INSERT INTO @PendingBookings (BookingID)
SELECT TOP (100) booking_id 
FROM Bookings 
WHERE space_code = @space_code AND status = 'Pending'
ORDER BY booking_id DESC;

SET @i = 1;
WHILE @i <= 100 AND @i <= (SELECT COUNT(*) FROM @PendingBookings)
BEGIN
    SELECT @booking_id = BookingID FROM @PendingBookings WHERE RowNumber = @i;

    SET @t0 = SYSDATETIME();

    EXEC sp_ApproveBooking
        @booking_id     = @booking_id,
        @approver_id    = @approver_id,
        @decision_note  = N'Benchmark Approval Execution',
        @result_status  = @status OUTPUT,
        @result_message = @msg OUTPUT;

    SET @t1 = SYSDATETIME();
    SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;

    INSERT INTO #BenchmarkResults (ProcName, RunNumber, DurationMS, ResultStatus, ResultMessage)
    VALUES ('sp_ApproveBooking', @i, @duration, @status, @msg);

    SET @i = @i + 1;
END;

--------------------------------------------------------------------------------
-- SUMMARY REPORT: Aggregated Execution Stats (ms)
--------------------------------------------------------------------------------
SELECT 
    ProcName,
    COUNT(*)                                AS TotalRuns,
    CAST(AVG(DurationMS) AS DECIMAL(10,3))  AS AvgDuration_MS,
    CAST(MIN(DurationMS) AS DECIMAL(10,3))  AS MinDuration_MS,
    CAST(MAX(DurationMS) AS DECIMAL(10,3))  AS MaxDuration_MS,
    CAST(SUM(DurationMS) AS DECIMAL(10,3))  AS TotalTime_MS
FROM #BenchmarkResults
GROUP BY ProcName;

-- Detailed execution log output (optional: uncomment to see row-by-row timing)
-- SELECT * FROM #BenchmarkResults ORDER BY BenchmarkRunId;