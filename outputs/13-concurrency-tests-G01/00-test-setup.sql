-- ============================================================================
-- Concurrency Test Setup — Group G01
-- Description: Creates test data for concurrency conflict demonstrations.
-- Run this BEFORE each test scenario.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- 1. Create test users (if they don't already exist)
-- ============================================================================

-- Check if test users exist; if not, insert them.
IF NOT EXISTS (SELECT 1 FROM Users WHERE email = N'test_staff_a@university.edu')
BEGIN
    INSERT INTO Users (full_name, email, phone_number, role, department, account_status)
    VALUES (N'Test Staff A', N'test_staff_a@university.edu', N'555-9901',
            N'Facility Staff', N'School Office', N'Active');
END;

IF NOT EXISTS (SELECT 1 FROM Users WHERE email = N'test_staff_b@university.edu')
BEGIN
    INSERT INTO Users (full_name, email, phone_number, role, department, account_status)
    VALUES (N'Test Staff B', N'test_staff_b@university.edu', N'555-9902',
            N'Facility Staff', N'School Office', N'Active');
END;

IF NOT EXISTS (SELECT 1 FROM Users WHERE email = N'test_user_1@university.edu')
BEGIN
    INSERT INTO Users (full_name, email, phone_number, role, department, account_status)
    VALUES (N'Test User 1', N'test_user_1@university.edu', N'555-9903',
            N'Student', N'Computer Science', N'Active');
END;

IF NOT EXISTS (SELECT 1 FROM Users WHERE email = N'test_user_2@university.edu')
BEGIN
    INSERT INTO Users (full_name, email, phone_number, role, department, account_status)
    VALUES (N'Test User 2', N'test_user_2@university.edu', N'555-9904',
            N'Student', N'Computer Science', N'Active');
END;
GO

-- ============================================================================
-- 2. Create a test space (if it doesn't already exist)
-- ============================================================================

IF NOT EXISTS (SELECT 1 FROM Spaces WHERE space_code = N'TEST-CONC-01')
BEGIN
    INSERT INTO Spaces (space_code, space_name, space_type, building, floor,
                        room_number, capacity, current_status, usage_policy,
                        auto_approve_eligible)
    VALUES (N'TEST-CONC-01', N'Concurrency Test Room', N'Meeting Room',
            N'Test Building', 1, N'T-101', 20, N'Available', NULL, 0);
END;

-- Auto-approve test space
IF NOT EXISTS (SELECT 1 FROM Spaces WHERE space_code = N'TEST-CONC-02')
BEGIN
    INSERT INTO Spaces (space_code, space_name, space_type, building, floor,
                        room_number, capacity, current_status, usage_policy,
                        auto_approve_eligible)
    VALUES (N'TEST-CONC-02', N'Auto-Approve Test Room', N'Meeting Room',
            N'Test Building', 1, N'T-102', 20, N'Available', NULL, 1);
END;
GO

-- ============================================================================
-- 3. Clean any previous test bookings for these spaces
-- ============================================================================

DELETE FROM BookingAdvisoryAcknowledgement
WHERE booking_id IN (
    SELECT booking_id FROM Bookings
    WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02')
);

DELETE FROM Bookings
WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02');
GO

-- ============================================================================
-- 4. Store test user IDs for reference
-- ============================================================================

PRINT '=== Test Setup Complete ===';
PRINT '';

SELECT user_id, full_name, role
FROM Users
WHERE email IN (
    N'test_staff_a@university.edu',
    N'test_staff_b@university.edu',
    N'test_user_1@university.edu',
    N'test_user_2@university.edu'
)
ORDER BY email;

PRINT '';
PRINT 'Test spaces:';
SELECT space_code, space_name, auto_approve_eligible, current_status
FROM Spaces
WHERE space_code IN (N'TEST-CONC-01', N'TEST-CONC-02');

PRINT '';
PRINT 'NOTE: Record the user_id values above. You will need them for the test scripts.';
PRINT 'Replace @staff_a_id, @staff_b_id, @user1_id, @user2_id in the test scripts.';
GO
