-- ============================================================================
-- FIX DEMONSTRATION: Auto-Approval Race Prevented by sp_CreateBooking
-- Group G01
--
-- This script demonstrates that using the concurrency-safe stored procedure
-- sp_CreateBooking prevents the auto-approval race condition.
--
-- SETUP: Run 00-test-setup.sql first (clean state required).
--
-- INSTRUCTIONS:
--   Open TWO SSMS query windows (Window A and Window B).
--   Execute the steps SIMULTANEOUSLY (or as close together as possible).
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- PREPARATION (Run in any window)
-- ============================================================================

DECLARE @user1_id INT, @user2_id INT;

SELECT @user1_id = user_id FROM Users WHERE email = N'test_user_1@university.edu';
SELECT @user2_id = user_id FROM Users WHERE email = N'test_user_2@university.edu';

PRINT 'User 1 ID: ' + CAST(@user1_id AS NVARCHAR(10));
PRINT 'User 2 ID: ' + CAST(@user2_id AS NVARCHAR(10));
PRINT '';
PRINT '=== Run the following in TWO windows simultaneously. ===';
PRINT 'Replace <user1_id> and <user2_id> with actual IDs.';
GO

-- ============================================================================
-- STEP 1 [WINDOW A]: Create booking using sp_CreateBooking
-- ============================================================================
-- Copy and paste into Window A:
/*

USE SpaceBookingDB;

-- [WINDOW A] Create booking via sp_CreateBooking
DECLARE @booking_id INT;
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <user1_id> with actual value
EXEC sp_CreateBooking
    @requester_id = <user1_id>,
    @space_code = N'TEST-CONC-02',
    @start_time = '2026-09-16 10:00:00',
    @end_time = '2026-09-16 12:00:00',
    @purpose = N'Auto-approve fix test - User 1',
    @expected_participants = 5,
    @booking_type = N'Meeting',
    @booking_id = @booking_id OUTPUT,
    @result_status = @result_status OUTPUT,
    @result_message = @result_message OUTPUT;

SELECT
    'Window A' AS window,
    @booking_id AS booking_id,
    @result_status AS result_status,
    @result_message AS result_message;

-- Expected: result_status = 'Approved' (auto-approved)

*/

-- ============================================================================
-- STEP 2 [WINDOW B]: Create booking using sp_CreateBooking (simultaneously)
-- ============================================================================
-- Copy and paste into Window B (execute at the same time as Window A):
/*

USE SpaceBookingDB;

-- [WINDOW B] Create booking via sp_CreateBooking
DECLARE @booking_id INT;
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <user2_id> with actual value
EXEC sp_CreateBooking
    @requester_id = <user2_id>,
    @space_code = N'TEST-CONC-02',
    @start_time = '2026-09-16 10:00:00',
    @end_time = '2026-09-16 12:00:00',
    @purpose = N'Auto-approve fix test - User 2',
    @expected_participants = 5,
    @booking_type = N'Meeting',
    @booking_id = @booking_id OUTPUT,
    @result_status = @result_status OUTPUT,
    @result_message = @result_message OUTPUT;

SELECT
    'Window B' AS window,
    @booking_id AS booking_id,
    @result_status AS result_status,
    @result_message AS result_message;

-- Expected: result_status = 'Error'
-- result_message contains: 'Time conflict: another approved booking overlaps' or concurrency conflict
-- Under SERIALIZABLE isolation, Window B detects the overlap and the transaction rolls back cleanly.

*/

-- ============================================================================
-- VERIFICATION (Run in any window)
-- ============================================================================
/*

-- Check: Only ONE booking should be Approved.
SELECT
    booking_id,
    space_code,
    requested_start_time,
    requested_end_time,
    status,
    requester_id,
    decision_note
FROM Bookings
WHERE space_code = N'TEST-CONC-02'
ORDER BY booking_id;

-- Expected:
--   One booking with status = 'Approved' (the transaction that serialized first)
--   The other booking was NOT created (the stored procedure rolled back)

PRINT '';
PRINT '*** FIX CONFIRMED: Only one auto-approved booking exists.    ***';
PRINT '*** The concurrent booking was correctly rejected.           ***';

*/
