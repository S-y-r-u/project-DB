-- ============================================================================
-- FIX DEMONSTRATION: Double-Approval Prevented by sp_ApproveBooking
-- Group G01
--
-- This script demonstrates that using the concurrency-safe stored procedure
-- sp_ApproveBooking prevents the double-booking bug.
--
-- SETUP: Run 00-test-setup.sql first (clean state required).
--
-- INSTRUCTIONS:
--   Open TWO SSMS query windows (Window A and Window B).
--   Execute the steps IN ORDER across both windows.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- PREPARATION (Run in any window)
-- ============================================================================

DECLARE @staff_a_id INT, @staff_b_id INT, @user1_id INT;

SELECT @staff_a_id = user_id FROM Users WHERE email = N'test_staff_a@university.edu';
SELECT @staff_b_id = user_id FROM Users WHERE email = N'test_staff_b@university.edu';
SELECT @user1_id   = user_id FROM Users WHERE email = N'test_user_1@university.edu';

PRINT 'Staff A ID: ' + CAST(@staff_a_id AS NVARCHAR(10));
PRINT 'Staff B ID: ' + CAST(@staff_b_id AS NVARCHAR(10));
PRINT 'User 1 ID:  ' + CAST(@user1_id AS NVARCHAR(10));

-- Create two overlapping Pending bookings.
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status)
VALUES (@user1_id, N'TEST-CONC-01', '2026-09-15 10:00:00', '2026-09-15 12:00:00',
        N'Fix Test - Booking X', 5, N'Meeting', N'Pending');

DECLARE @booking_x INT = SCOPE_IDENTITY();

INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status)
VALUES (@user1_id, N'TEST-CONC-01', '2026-09-15 11:00:00', '2026-09-15 13:00:00',
        N'Fix Test - Booking Y', 5, N'Meeting', N'Pending');

DECLARE @booking_y INT = SCOPE_IDENTITY();

PRINT 'Booking X ID: ' + CAST(@booking_x AS NVARCHAR(10));
PRINT 'Booking Y ID: ' + CAST(@booking_y AS NVARCHAR(10));
PRINT '';
PRINT '=== Now use sp_ApproveBooking in two concurrent windows. ===';
PRINT 'Replace <booking_x_id>, <booking_y_id>, <staff_a_id>, <staff_b_id>';
PRINT 'with the actual IDs shown above.';
GO

-- ============================================================================
-- STEP 1 [WINDOW A]: Approve Booking X using stored procedure
-- ============================================================================
-- Copy and paste into Window A:
/*

USE SpaceBookingDB;

-- [WINDOW A] Approve Booking X via sp_ApproveBooking
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <booking_x_id> and <staff_a_id> with actual values
EXEC sp_ApproveBooking
    @booking_id = <booking_x_id>,
    @approver_id = <staff_a_id>,
    @decision_note = N'Approved by Staff A (with concurrency control)',
    @result_status = @result_status OUTPUT,
    @result_message = @result_message OUTPUT;

SELECT
    'Window A' AS window,
    @result_status AS result_status,
    @result_message AS result_message;

-- Expected: result_status = 'Approved'
-- The stored procedure runs in SERIALIZABLE isolation, whose key-range
-- locks on the overlap check block Window B until Window A commits.

*/

-- ============================================================================
-- STEP 2 [WINDOW B]: Approve Booking Y using stored procedure
--                     (run simultaneously with or right after Step 1)
-- ============================================================================
-- Copy and paste into Window B:
/*

USE SpaceBookingDB;

-- [WINDOW B] Approve Booking Y via sp_ApproveBooking
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <booking_y_id> and <staff_b_id> with actual values
EXEC sp_ApproveBooking
    @booking_id = <booking_y_id>,
    @approver_id = <staff_b_id>,
    @decision_note = N'Approved by Staff B (with concurrency control)',
    @result_status = @result_status OUTPUT,
    @result_message = @result_message OUTPUT;

SELECT
    'Window B' AS window,
    @result_status AS result_status,
    @result_message AS result_message;

-- Expected: result_status = 'Error'
-- result_message contains: 'another approved booking overlaps'
-- The SERIALIZABLE range locks on Window A's overlap check make Window B
-- wait, then it detects the overlap with the now-approved Booking X and rejects.

*/

-- ============================================================================
-- VERIFICATION (Run in any window)
-- ============================================================================
/*

-- Check the result: Only ONE booking should be Approved.
SELECT
    booking_id,
    space_code,
    requested_start_time,
    requested_end_time,
    status,
    approver_id,
    decision_note
FROM Bookings
WHERE space_code = N'TEST-CONC-01'
ORDER BY requested_start_time;

-- Expected:
--   Booking X: status = 'Approved'  (Staff A approved it)
--   Booking Y: status = 'Pending'   (Staff B's approval was rejected)
--
-- The concurrency control correctly prevented the double-booking!

PRINT '';
PRINT '*** FIX CONFIRMED: Only one booking is Approved. ***';
PRINT '*** The overlapping booking remains Pending.      ***';

*/
