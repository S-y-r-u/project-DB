-- ============================================================================
-- Run Sample Data Generator — Group G01
-- Description: Executes sp_GenerateSampleData and verifies results.
-- Prerequisite: Run sp_GenerateSampleData.sql to create the stored procedure.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- 1. Execute the generator
-- ============================================================================

-- Generate 120,000 bookings (exceeds the 100K minimum requirement).
-- Change @target_bookings to 500000 if needed to demonstrate indexing effects.
-- Change @seed for different random datasets.
EXEC sp_GenerateSampleData
    @target_bookings = 120000,
    @seed = 42;
GO

-- ============================================================================
-- 2. Verification queries
-- ============================================================================

PRINT '';
PRINT '=== Verification ===';
PRINT '';

-- Total record counts
PRINT '--- Record Counts ---';
SELECT 'Users' AS [Table], COUNT(*) AS [Count] FROM Users
UNION ALL SELECT 'Spaces', COUNT(*) FROM Spaces
UNION ALL SELECT 'Facilities', COUNT(*) FROM Facilities
UNION ALL SELECT 'Bookings', COUNT(*) FROM Bookings
UNION ALL SELECT 'MaintenanceRecords', COUNT(*) FROM MaintenanceRecords
UNION ALL SELECT 'MaintenanceImpactLog', COUNT(*) FROM MaintenanceImpactLog
UNION ALL SELECT 'BookingAdvisoryAcknowledgement', COUNT(*) FROM BookingAdvisoryAcknowledgement
ORDER BY [Table];

-- Verify ≥100,000 bookings
DECLARE @booking_count INT = (SELECT COUNT(*) FROM Bookings);
IF @booking_count >= 100000
    PRINT 'PASS: Booking count (' + CAST(@booking_count AS NVARCHAR(20)) + ') >= 100,000';
ELSE
    PRINT 'FAIL: Booking count (' + CAST(@booking_count AS NVARCHAR(20)) + ') < 100,000';

-- Verify 3+ academic years
DECLARE @year_count INT = (
    SELECT COUNT(DISTINCT
        CASE
            WHEN requested_start_time >= '2024-08-01' AND requested_start_time < '2025-08-01' THEN 1
            WHEN requested_start_time >= '2025-08-01' AND requested_start_time < '2026-08-01' THEN 2
            WHEN requested_start_time >= '2026-08-01' AND requested_start_time < '2027-08-01' THEN 3
        END
    )
    FROM Bookings
);
IF @year_count >= 3
    PRINT 'PASS: Academic years covered: ' + CAST(@year_count AS NVARCHAR(10)) + ' (>= 3)';
ELSE
    PRINT 'FAIL: Academic years covered: ' + CAST(@year_count AS NVARCHAR(10)) + ' (< 3)';

-- Verify both maintenance impact levels
DECLARE @impact_levels INT = (SELECT COUNT(DISTINCT impact_level) FROM MaintenanceRecords);
IF @impact_levels = 2
    PRINT 'PASS: Both maintenance impact levels present (Out-of-Service and Advisory)';
ELSE
    PRINT 'FAIL: Expected 2 impact levels, found ' + CAST(@impact_levels AS NVARCHAR(10));

-- Verify advisory acknowledgements exist
DECLARE @ack_count INT = (SELECT COUNT(*) FROM BookingAdvisoryAcknowledgement);
IF @ack_count > 0
    PRINT 'PASS: Advisory acknowledgements present (' + CAST(@ack_count AS NVARCHAR(20)) + ')';
ELSE
    PRINT 'FAIL: No advisory acknowledgements found';

-- Verify all booking statuses are present
PRINT '';
PRINT '--- Status Coverage ---';
SELECT status, COUNT(*) AS [Count]
FROM Bookings
GROUP BY status
ORDER BY COUNT(*) DESC;

PRINT '';
PRINT '=== Data generation and verification complete. ===';
GO
