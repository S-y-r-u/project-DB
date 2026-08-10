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

CREATE INDEX IX_MaintenanceRecords_ActiveOOS
    ON MaintenanceRecords (space_code, impact_level, status)
    INCLUDE (start_time, completion_time)
    WHERE status IN ('Reported', 'In Progress') AND impact_level = 'Out-of-Service';

DROP INDEX IF EXISTS IX_MaintenanceRecords_ActiveOOS ON MaintenanceRecords;

USE SpaceBookingDB;
GO
SET NOCOUNT ON;

-- 1. Khởi tạo bảng tạm lưu kết quả benchmark
IF OBJECT_ID('tempdb..#Q2BenchmarkResults') IS NOT NULL 
    DROP TABLE #Q2BenchmarkResults;

CREATE TABLE #Q2BenchmarkResults (
    RunNumber      INT,
    QueryName      NVARCHAR(100),
    DurationMS     DECIMAL(18, 3),
    RowsReturned   INT
);

-- 2. Khai báo tham số truy vấn
DECLARE @q2_start   DATETIME2 = '2025-10-15 09:00:00';
DECLARE @q2_end     DATETIME2 = '2025-10-15 12:00:00';
DECLARE @q2_min_cap INT = 20;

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
        s.space_code,
        s.space_name,
        s.space_type,
        s.capacity,
        s.building,
        s.floor,
        s.room_number
    INTO #QueryResult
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

    SET @rows_returned = @@ROWCOUNT;

    SET @t1 = SYSDATETIME();
    SET @duration = DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0;

    INSERT INTO #Q2BenchmarkResults (RunNumber, QueryName, DurationMS, RowsReturned)
    VALUES (@i, 'Q2_Select_AvailableSpaces', @duration, @rows_returned);

    SET @i = @i + 1;
END;

----------------------------------------------------------------------------------
-- HIỂN THỊ KẾT QUẢ BENCHMARK
----------------------------------------------------------------------------------
-- Chi tiết từng lượt chạy
SELECT 
    RunNumber,
    DurationMS,
    RowsReturned
FROM #Q2BenchmarkResults
ORDER BY RunNumber;

-- Bảng tổng hợp chỉ số hiệu năng
SELECT 
    COUNT(*)                                AS TotalExecutions,
    CAST(SUM(DurationMS) AS DECIMAL(10,3))  AS SumDuration_MS,
    CAST(AVG(DurationMS) AS DECIMAL(10,3))  AS AvgDuration_MS,
    CAST(MIN(DurationMS) AS DECIMAL(10,3))  AS MinDuration_MS,
    CAST(MAX(DurationMS) AS DECIMAL(10,3))  AS MaxDuration_MS
FROM #Q2BenchmarkResults;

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