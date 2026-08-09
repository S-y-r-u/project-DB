SELECT *
FROM Spaces 
WHERE current_status = 'Available';

SELECT *
FROM MaintenanceRecords
WHERE space_code = 'CL-10'
   OR space_code = 'CL-10'
   OR space_code = 'CS-101'
   OR space_code = 'MR-08'

DROP INDEX IF EXISTS IX_Bookings_SpaceCode_TimeRange ON Bookings;
DROP INDEX IF EXISTS IX_Bookings_Requester ON Bookings;
DROP INDEX IF EXISTS IX_MaintenanceRecords_Active ON MaintenanceRecords;
DROP INDEX IF EXISTS IX_Facilities_SpaceCode ON Facilities;
DROP INDEX IF EXISTS IX_MIL_MaintenanceId ON MaintenanceImpactLog;
DROP INDEX IF EXISTS IX_BAA_BookingId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_BAA_MaintenanceId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_MaintenanceRecords_ImpactLevel ON MaintenanceRecords;

CREATE INDEX IX_Bookings_ConflictCheck
    ON Bookings (space_code, requested_start_time, requested_end_time)
    INCLUDE (booking_id)
    WHERE status IN ('Approved', 'Checked In');

DROP INDEX IF EXISTS IX_Bookings_ConflictCheck ON Bookings;

USE SpaceBookingDB;
GO
SET NOCOUNT ON;

IF OBJECT_ID('tempdb..#BenchmarkResults') IS NOT NULL 
    DROP TABLE #BenchmarkResults;

CREATE TABLE #BenchmarkResults (
    RunNumber            INT,
    ProcName             NVARCHAR(100),
    DurationMS           DECIMAL(18, 3),
    ResultStatus         NVARCHAR(20),
    RequesterID          INT,
    SpaceCode            NVARCHAR(20),
    StartTime            DATETIME2(7),
    EndTime              DATETIME2(7),
    Participants         INT,
    BookingType          NVARCHAR(25),
    ResultMessage        NVARCHAR(500)
);

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(7), @t1 DATETIME2(7);
DECLARE @duration DECIMAL(18, 3);
DECLARE @requester_id          INT;
DECLARE @space_code            NVARCHAR(20);
DECLARE @start_time            DATETIME2;
DECLARE @end_time              DATETIME2;
DECLARE @purpose               NVARCHAR(MAX);
DECLARE @expected_participants INT;
DECLARE @booking_type          NVARCHAR(25);
DECLARE @booking_id            INT;
DECLARE @status                NVARCHAR(20);
DECLARE @msg                   NVARCHAR(500);
DECLARE @max_capacity          INT;

WHILE @i <= 100
BEGIN
    -- 1. Reset variables
    SET @requester_id = NULL;
    SET @space_code = NULL;
    SET @status = NULL;
    SET @msg = NULL;
    SET @booking_id = NULL;
    SET @max_capacity = NULL;

    -- 2. Pick an active requester
    SELECT TOP 1 @requester_id = user_id
    FROM Users
    WHERE account_status = 'Active'
    ORDER BY NEWID();

    -- 3. Generate non-overlapping future time slot (offsetting by iteration to avoid collision)
    --    Calculates start time during business hours (between 8:00 AM and 4:00 PM)
    SET @start_time = DATEADD(
        HOUR, 
        8 + (ABS(CHECKSUM(NEWID())) % 8), 
        CAST(DATEADD(DAY, @i, CAST(SYSDATETIME() AS DATE)) AS DATETIME2)
    );

    -- Ensure booking date falls on a weekday (Monday–Friday)
    IF DATEPART(WEEKDAY, @start_time) = 7 -- Saturday
        SET @start_time = DATEADD(DAY, 2, @start_time);
    ELSE IF DATEPART(WEEKDAY, @start_time) = 1 -- Sunday
        SET @start_time = DATEADD(DAY, 1, @start_time);

    -- Set duration (1 to 2 hours to avoid pushing past end-of-day)
    SET @end_time = DATEADD(HOUR, (ABS(CHECKSUM(NEWID())) % 2) + 1, @start_time);

    -- 4. Select a space that is available, active, has no maintenance, AND has no overlapping bookings
    SELECT TOP 1 
        @space_code = s.space_code,
        @max_capacity = s.capacity
    FROM Spaces s
    WHERE s.current_status = 'Available'
      AND NOT EXISTS (
          SELECT 1 
          FROM MaintenanceRecords m
          WHERE m.space_code = s.space_code
            AND m.status IN ('Reported', 'In Progress')
      )
      AND NOT EXISTS (
          SELECT 1
          FROM Bookings b
          WHERE b.space_code = s.space_code
            AND b.status NOT IN ('Cancelled', 'Rejected')
            AND b.requested_start_time < @end_time
            AND b.requested_end_time > @start_time
      )
    ORDER BY NEWID();

    SET @start_time = DATEADD(DAY, -100000 + @i, @start_time);
    SET @end_time = DATEADD(HOUR, 2, @start_time);

    -- Fallback: If no space is free at this specific slot, push the slot further into the future
    IF @space_code IS NULL
    BEGIN
        SET @start_time = DATEADD(DAY, 100 + @i, @start_time);
        SET @end_time = DATEADD(HOUR, 2, @start_time);

        SELECT TOP 1 
            @space_code = s.space_code,
            @max_capacity = s.capacity
        FROM Spaces s
        WHERE s.current_status = 'Available'
        ORDER BY NEWID();
    END;

    -- 5. Cap participant count to the selected space's actual capacity
    SET @max_capacity = ISNULL(@max_capacity, 10);
    SET @expected_participants = (ABS(CHECKSUM(NEWID())) % @max_capacity) + 1;

    -- 6. Pick booking type
    SELECT TOP 1 @booking_type = TypeName
    FROM (VALUES (N'Lecture'), (N'Examination'), (N'Seminar'), ('Workshop'), ('Meeting'), ('Student Activity'), ('Administrative Event')) AS T(TypeName)
    ORDER BY NEWID();

    SET @purpose = N'Randomized Benchmark Test Run #' + CAST(@i AS NVARCHAR(10));

    -- Execute procedure and measure duration
    SET @t0 = SYSDATETIME();

    EXEC sp_CreateBooking
        @requester_id          = @requester_id,
        @space_code            = @space_code,
        @start_time            = @start_time,
        @end_time              = @end_time,
        @purpose               = @purpose,
        @expected_participants = @expected_participants,
        @booking_type          = @booking_type,
        @booking_id            = @booking_id OUTPUT,
        @result_status         = @status OUTPUT,
        @result_message        = @msg OUTPUT;

    SET @t1 = SYSDATETIME();
    SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;

    -- Record results
    INSERT INTO #BenchmarkResults (
        RunNumber, ProcName, DurationMS, ResultStatus, 
        RequesterID, SpaceCode, StartTime, EndTime, 
        Participants, BookingType, ResultMessage
    )
    VALUES (
        @i, 'sp_CreateBooking', @duration, ISNULL(@status, 'Error'), 
        @requester_id, @space_code, @start_time, @end_time, 
        @expected_participants, @booking_type, @msg
    );

    SET @i = @i + 1;
END;

--------------------------------------------------------------------------------
-- DISPLAY RESULTS
--------------------------------------------------------------------------------
SELECT 
    RunNumber,
    DurationMS,
    ResultStatus,
    RequesterID,
    SpaceCode,
    StartTime,
    EndTime,
    Participants,
    BookingType,
    ResultMessage
FROM #BenchmarkResults
ORDER BY RunNumber;

SELECT 
    COUNT(*)                                             AS TotalCalls,
    CAST(AVG(DurationMS) AS DECIMAL(10,3))               AS AvgDuration_MS,
    CAST(MIN(DurationMS) AS DECIMAL(10,3))               AS MinDuration_MS,
    CAST(MAX(DurationMS) AS DECIMAL(10,3))               AS MaxDuration_MS,
    COUNT(CASE WHEN ResultStatus = 'Approved' THEN 1 END) AS AutoApprovedCount,
    COUNT(CASE WHEN ResultStatus = 'Pending'  THEN 1 END) AS PendingCount,
    COUNT(CASE WHEN ResultStatus = 'Error'    THEN 1 END) AS ErrorCount
FROM #BenchmarkResults;

-- =========================================================
-- =========================================================
-- =========================================================

USE SpaceBookingDB;
GO
SET NOCOUNT ON;

-- 1. Khởi tạo bảng tạm chứa kết quả Benchmark
IF OBJECT_ID('tempdb..#ApproveBenchmarkResults') IS NOT NULL 
    DROP TABLE #ApproveBenchmarkResults;

CREATE TABLE #ApproveBenchmarkResults (
    RunNumber            INT,
    ProcName             NVARCHAR(100),
    DurationMS           DECIMAL(18, 3),
    ResultStatus         NVARCHAR(20),
    BookingID            INT,
    ApproverID           INT,
    ResultMessage        NVARCHAR(500)
);

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(7), @t1 DATETIME2(7);
DECLARE @duration DECIMAL(18, 3);

DECLARE @approver_id  INT;
DECLARE @booking_id   INT;
DECLARE @status       NVARCHAR(20);
DECLARE @msg          NVARCHAR(500);

-- Khai báo bổ sung các biến phục vụ tạo dữ liệu mồi (nếu thiếu Pending)
DECLARE @dummy_user_id INT, @dummy_space NVARCHAR(20), @dummy_start DATETIME2, @dummy_end DATETIME2;

WHILE @i <= 100
BEGIN
    -- Reset biến
    SET @approver_id = NULL;
    SET @booking_id  = NULL;
    SET @status      = NULL;
    SET @msg         = NULL;

    -- 2. Chọn một người duyệt (Approver/Admin) có trạng thái Active
    SELECT TOP 1 @approver_id = user_id
    FROM Users
    WHERE account_status = 'Active'
      AND role = 'Facility Staff'
    ORDER BY NEWID();

    -- 3. Tìm một Booking đang ở trạng thái 'Pending' chưa được duyệt
    SELECT TOP 1 @booking_id = booking_id
    FROM Bookings
    WHERE status = 'Pending'
      AND requested_end_time < '2000-01-01'
    ORDER BY booking_id ASC;

    -- Dự phòng (Fallback): Nếu không còn đơn Pending nào, tự động tạo mới 1 đơn Pending
    IF @booking_id IS NULL
    BEGIN
        SELECT TOP 1 @dummy_user_id = user_id FROM Users WHERE account_status = 'Active' ORDER BY NEWID();
        SELECT TOP 1 @dummy_space = space_code FROM Spaces WHERE current_status = 'Available' ORDER BY NEWID();
        
        SET @dummy_start = DATEADD(DAY, -10000 + @i, SYSDATETIME());
        SET @dummy_end   = DATEADD(HOUR, 2, @dummy_start);

        -- Tạo đơn Pending để có dữ liệu cho sp_ApproveBooking chạy
        EXEC sp_CreateBooking 
            @requester_id          = @dummy_user_id,
            @space_code            = @dummy_space,
            @start_time            = @dummy_start,
            @end_time              = @dummy_end,
            @purpose               = N'Auto-generated Pending for Approve Benchmark',
            @expected_participants = 5,
            @booking_type          = N'Meeting',
            @booking_id            = @booking_id OUTPUT,
            @result_status         = @status OUTPUT,
            @result_message        = @msg OUTPUT;
            
        SET @status = NULL;
        SET @msg = NULL;
    END;

    -- 4. Thực thi sp_ApproveBooking và đo thời gian
    IF @booking_id IS NOT NULL
    BEGIN
        SET @t0 = SYSDATETIME();

        EXEC sp_ApproveBooking
            @booking_id     = @booking_id,
            @approver_id    = @approver_id,
            @decision_note  = N'Eligible for approval',
            @result_status  = @status OUTPUT,
            @result_message = @msg OUTPUT;

        SET @t1 = SYSDATETIME();
        SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;
    END
    ELSE
    BEGIN
        SET @duration = 0;
        SET @status = 'Skipped';
        SET @msg = N'Không tìm thấy hoặc không tạo được đơn Pending để duyệt';
    END;

    -- 5. Ghi nhận kết quả
    INSERT INTO #ApproveBenchmarkResults (
        RunNumber, ProcName, DurationMS, ResultStatus, 
        BookingID, ApproverID, ResultMessage
    )
    VALUES (
        @i, 'sp_ApproveBooking', @duration, ISNULL(@status, 'Error'), 
        @booking_id, @approver_id, @msg
    );

    SET @i = @i + 1;
END;

----------------------------------------------------------------------------------
-- HIỂN THỊ KẾT QUẢ
----------------------------------------------------------------------------------
-- Chi tiết từng lượt chạy
SELECT 
    RunNumber,
    DurationMS,
    ResultStatus,
    BookingID,
    ApproverID,
    ResultMessage
FROM #ApproveBenchmarkResults
ORDER BY RunNumber;

-- Tổng hợp chỉ số hiệu năng
SELECT 
    COUNT(*)                                              AS TotalCalls,
    CAST(AVG(DurationMS) AS DECIMAL(10,3))                AS AvgDuration_MS,
    CAST(MIN(DurationMS) AS DECIMAL(10,3))                AS MinDuration_MS,
    CAST(MAX(DurationMS) AS DECIMAL(10,3))                AS MaxDuration_MS,
    COUNT(CASE WHEN ResultStatus = 'Approved' THEN 1 END) AS ApprovedCount,
    COUNT(CASE WHEN ResultStatus = 'Error'    THEN 1 END) AS ErrorCount,
    COUNT(CASE WHEN ResultStatus = 'Skipped'  THEN 1 END) AS SkippedCount
FROM #ApproveBenchmarkResults;

-- Find the memory of index

USE SpaceBookingDB;
GO

WITH TableDataSize AS (
    -- Tính tổng số trang dữ liệu của bảng gốc (Heap = 0, Clustered Index = 1)
    SELECT 
        p.object_id,
        SUM(a.used_pages) AS BaseDataPages
    FROM sys.indexes i
    INNER JOIN sys.partitions p ON i.object_id = p.object_id AND i.index_id = p.index_id
    INNER JOIN sys.allocation_units a ON p.partition_id = a.container_id
    WHERE i.index_id IN (0, 1)
    GROUP BY p.object_id
)
SELECT 
    OBJECT_NAME(i.object_id) AS TableName,
    i.name AS IndexName,
    i.type_desc AS IndexType,
    -- Dung lượng của Index (MB)
    CAST((SUM(a.used_pages) * 8.0) / 1024 AS DECIMAL(18, 2)) AS IndexSize_MB,
    -- Dung lượng dữ liệu bảng gốc (MB)
    CAST((td.BaseDataPages * 8.0) / 1024 AS DECIMAL(18, 2)) AS BaseTableDataSize_MB,
    -- Tỷ lệ % dung lượng Index so với bảng gốc
    CAST((SUM(a.used_pages) * 100.0) / NULLIF(td.BaseDataPages, 0) AS DECIMAL(18, 2)) AS IndexSize_Percent_Of_Table
FROM sys.indexes i
INNER JOIN sys.partitions p ON i.object_id = p.object_id AND i.index_id = p.index_id
INNER JOIN sys.allocation_units a ON p.partition_id = a.container_id
INNER JOIN TableDataSize td ON i.object_id = td.object_id
WHERE i.index_id > 1 -- Chỉ lấy Non-Clustered Index (Index tạo thêm)
  AND OBJECTPROPERTY(i.object_id, 'IsUserTable') = 1
GROUP BY i.object_id, i.name, i.type_desc, td.BaseDataPages
ORDER BY IndexSize_MB DESC;