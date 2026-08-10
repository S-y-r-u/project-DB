USE SpaceBookingDB;
GO

DROP INDEX IF EXISTS IX_Bookings_SpaceCode_TimeRange ON Bookings;
DROP INDEX IF EXISTS IX_Bookings_Requester ON Bookings;
DROP INDEX IF EXISTS IX_MaintenanceRecords_Active ON MaintenanceRecords;
DROP INDEX IF EXISTS IX_Facilities_SpaceCode ON Facilities;
DROP INDEX IF EXISTS IX_MIL_MaintenanceId ON MaintenanceImpactLog;
DROP INDEX IF EXISTS IX_BAA_BookingId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_BAA_MaintenanceId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_MaintenanceRecords_ImpactLevel ON MaintenanceRecords;

CREATE INDEX IX_Bookings_HoursReport
    ON Bookings (status, requested_start_time)
    INCLUDE (space_code, requested_end_time)
    WHERE status IN ('Approved', 'Checked In', 'Completed');

DROP INDEX IF EXISTS IX_Bookings_HoursReport ON Bookings;

USE SpaceBookingDB;
GO
SET NOCOUNT ON;

-- 1. Khởi tạo bảng tạm lưu kết quả benchmark
IF OBJECT_ID('tempdb..#R2BenchmarkResults') IS NOT NULL 
    DROP TABLE #R2BenchmarkResults;

CREATE TABLE #R2BenchmarkResults (
    RunNumber      INT,
    QueryName      NVARCHAR(100),
    DurationMS     DECIMAL(18, 3),
    RowsReturned   INT
);

-- 2. Khai báo tham số truy vấn
DECLARE @r2_sem_start DATETIME2 = '2025-08-01';
DECLARE @r2_sem_end   DATETIME2 = '2025-12-31';
DECLARE @r2_sem_label NVARCHAR(30) = 'Semester 1/2025';

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(7), @t1 DATETIME2(7);
DECLARE @duration DECIMAL(18, 3);
DECLARE @rows_returned INT;

-- 3. Vòng lặp đo thực thi 100 lần
WHILE @i <= 1000
BEGIN
    IF OBJECT_ID('tempdb..#QueryResult') IS NOT NULL 
        DROP TABLE #QueryResult;

    SET @t0 = SYSDATETIME();

    SELECT
        @r2_sem_label AS semester,
        DATENAME(WEEKDAY, b.requested_start_time) AS weekday_name,
        DATEPART(WEEKDAY, b.requested_start_time) AS weekday_number,
        DATEPART(HOUR, b.requested_start_time) AS start_hour,
        COUNT(*) AS booking_count
    INTO #QueryResult
    FROM Bookings b
    WHERE b.status IN ('Approved', 'Checked In', 'Completed')
      AND b.requested_start_time >= @r2_sem_start
      AND b.requested_start_time < @r2_sem_end
    GROUP BY
        DATENAME(WEEKDAY, b.requested_start_time),
        DATEPART(WEEKDAY, b.requested_start_time),
        DATEPART(HOUR, b.requested_start_time)
    ORDER BY weekday_number, start_hour;

    SET @rows_returned = @@ROWCOUNT;

    SET @t1 = SYSDATETIME();
    SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;

    INSERT INTO #R2BenchmarkResults (RunNumber, QueryName, DurationMS, RowsReturned)
    VALUES (@i, 'R2_PeakHoursReport', @duration, @rows_returned);

    SET @i = @i + 1;
END;

----------------------------------------------------------------------------------
-- HIỂN THỊ KẾT QUẢ BENCHMARK
----------------------------------------------------------------------------------
-- Chi tiết từng lượt chạy (ms)
SELECT 
    RunNumber,
    DurationMS,
    RowsReturned
FROM #R2BenchmarkResults
ORDER BY RunNumber;

-- Bảng tổng hợp chỉ số hiệu năng
SELECT 
    COUNT(*)                                AS TotalExecutions,
    CAST(SUM(DurationMS) AS DECIMAL(10,3))  AS SumDuration_MS,
    CAST(AVG(DurationMS) AS DECIMAL(10,3))  AS AvgDuration_MS,
    CAST(MIN(DurationMS) AS DECIMAL(10,3))  AS MinDuration_MS,
    CAST(MAX(DurationMS) AS DECIMAL(10,3))  AS MaxDuration_MS
FROM #R2BenchmarkResults;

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

SELECT *
FROM Spaces