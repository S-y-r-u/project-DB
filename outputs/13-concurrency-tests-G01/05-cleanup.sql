-- ============================================================================
-- Concurrency Test Cleanup — Group G01
-- Description: Removes all test data created by the concurrency tests.
-- Run this AFTER each test scenario to reset to a clean state.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- 1. Remove test bookings and related data
-- ============================================================================

-- Remove advisory acknowledgements for test bookings.
DELETE FROM BookingAdvisoryAcknowledgement
WHERE booking_id IN (
    SELECT booking_id FROM Bookings
    WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02')
);

-- Remove test bookings.
DELETE FROM Bookings
WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02');

PRINT 'Test bookings and acknowledgements removed.';
GO

-- ============================================================================
-- 2. Optionally remove test spaces and users
--    Uncomment to fully clean up after all tests are done.
-- ============================================================================

/*
-- Remove test maintenance data.
DELETE FROM MaintenanceImpactLog
WHERE maintenance_id IN (
    SELECT maintenance_id FROM MaintenanceRecords
    WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02')
);

DELETE FROM MaintenanceRecords
WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02');

-- Remove test spaces.
DELETE FROM Spaces WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02');

-- Remove test users.
DELETE FROM Users WHERE email IN (
    N'test_staff_a@university.edu',
    N'test_staff_b@university.edu',
    N'test_user_1@university.edu',
    N'test_user_2@university.edu'
);

PRINT 'All test data fully removed (spaces and users included).';
*/

PRINT 'Cleanup complete. Run 00-test-setup.sql to set up for the next test.';
GO
