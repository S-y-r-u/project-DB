-- ============================================================================
-- BUG DEMONSTRATION: Double-Approval via Concurrent Transactions
-- Group G01
--
-- This script demonstrates the concurrency bug when two staff members
-- approve overlapping bookings simultaneously WITHOUT using the
-- concurrency-safe stored procedures.
--
-- SETUP: Run 00-test-setup.sql first.
--
-- INSTRUCTIONS:
--   Open TWO SSMS query windows (Window A and Window B).
--   Execute the steps IN ORDER across both windows.
--   Each step is labeled [WINDOW A] or [WINDOW B].
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- PREPARATION (Run in any window)
-- ============================================================================

-- Get test user IDs. Replace the values below with actual IDs from setup.
-- These are declared as variables for documentation; you'll use literal values.
DECLARE @staff_a_id INT, @staff_b_id INT, @user1_id INT;

SELECT @staff_a_id = user_id FROM Users WHERE email = N'test_staff_a@university.edu';
SELECT @staff_b_id = user_id FROM Users WHERE email = N'test_staff_b@university.edu';
SELECT @user1_id   = user_id FROM Users WHERE email = N'test_user_1@university.edu';

PRINT 'Staff A ID: ' + CAST(@staff_a_id AS NVARCHAR(10));
PRINT 'Staff B ID: ' + CAST(@staff_b_id AS NVARCHAR(10));
PRINT 'User 1 ID:  ' + CAST(@user1_id AS NVARCHAR(10));

-- Create two overlapping Pending bookings (bypassing stored procedure).
-- Booking X: 10:00 - 12:00
-- Booking Y: 11:00 - 13:00 (overlaps with X)
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status)
VALUES (@user1_id, N'TEST-CONC-01', '2026-09-15 10:00:00', '2026-09-15 12:00:00',
        N'Concurrency Test - Booking X', 5, N'Meeting', N'Pending');

DECLARE @booking_x INT = SCOPE_IDENTITY();

INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status)
VALUES (@user1_id, N'TEST-CONC-01', '2026-09-15 11:00:00', '2026-09-15 13:00:00',
        N'Concurrency Test - Booking Y', 5, N'Meeting', N'Pending');

DECLARE @booking_y INT = SCOPE_IDENTITY();

PRINT 'Booking X ID: ' + CAST(@booking_x AS NVARCHAR(10));
PRINT 'Booking Y ID: ' + CAST(@booking_y AS NVARCHAR(10));
PRINT '';
PRINT '=== Both bookings created as Pending. Now simulate concurrent approval. ===';
PRINT '';
PRINT 'NOTE: Replace @booking_x and @booking_y with the actual IDs in the steps below.';
PRINT 'NOTE: Replace @staff_a_id and @staff_b_id with the actual user IDs.';
GO

-- ============================================================================
-- STEP 1 [WINDOW A]: Begin transaction and check for overlaps
-- ============================================================================
-- Copy and paste into Window A:
/*

-- [WINDOW A] Step 1: Begin transaction
BEGIN TRANSACTION;

-- Check for overlapping approved bookings (simulating what a naive approval would do)
SELECT 'Window A checking overlaps...' AS step;
SELECT booking_id, status, requested_start_time, requested_end_time
FROM Bookings
WHERE space_code = N'TEST-CONC-01'
  AND status IN ('Approved', 'Checked In')
  AND requested_start_time < '2026-09-15 12:00:00'
  AND '2026-09-15 10:00:00' < requested_end_time;

-- Result: No rows returned (no approved overlaps yet)
-- DO NOT COMMIT YET. Wait for Window B to also check.

*/

-- ============================================================================
-- STEP 2 [WINDOW B]: Begin transaction and check for overlaps
-- ============================================================================
-- Copy and paste into Window B:
/*

-- [WINDOW B] Step 2: Begin transaction
BEGIN TRANSACTION;

-- Check for overlapping approved bookings
SELECT 'Window B checking overlaps...' AS step;
SELECT booking_id, status, requested_start_time, requested_end_time
FROM Bookings
WHERE space_code = N'TEST-CONC-01'
  AND status IN ('Approved', 'Checked In')
  AND requested_start_time < '2026-09-15 13:00:00'
  AND '2026-09-15 11:00:00' < requested_end_time;

-- Result: No rows returned (Window A hasn't committed yet!)
-- Both transactions think the space is free.

*/

-- ============================================================================
-- STEP 3 [WINDOW A]: Approve Booking X (direct UPDATE, no stored procedure)
-- ============================================================================
-- Copy and paste into Window A:
/*

-- [WINDOW A] Step 3: Approve Booking X directly
-- Replace <booking_x_id> and <staff_a_id> with actual values.
UPDATE Bookings
SET status = 'Approved',
    approver_id = <staff_a_id>,
    decision_time = SYSDATETIME(),
    decision_note = 'Approved by Staff A (no concurrency control)'
WHERE booking_id = <booking_x_id>;

SELECT 'Window A approved Booking X' AS step;
-- DO NOT COMMIT YET.

*/

-- ============================================================================
-- STEP 4 [WINDOW B]: Approve Booking Y (direct UPDATE, no stored procedure)
-- ============================================================================
-- Copy and paste into Window B:
/*

-- [WINDOW B] Step 4: Approve Booking Y directly
-- Replace <booking_y_id> and <staff_b_id> with actual values.

-- NOTE: This may block briefly if the trigger tries to read rows locked by
-- Window A. If it blocks, proceed to Step 5 (commit Window A) and it will
-- unblock. In READ COMMITTED, the trigger may or may not catch the conflict
-- depending on timing — this is the bug.

UPDATE Bookings
SET status = 'Approved',
    approver_id = <staff_b_id>,
    decision_time = SYSDATETIME(),
    decision_note = 'Approved by Staff B (no concurrency control)'
WHERE booking_id = <booking_y_id>;

SELECT 'Window B approved Booking Y' AS step;

*/

-- ============================================================================
-- STEP 5 [WINDOW A]: Commit
-- ============================================================================
-- Copy and paste into Window A:
/*

-- [WINDOW A] Step 5: Commit
COMMIT;
SELECT 'Window A committed' AS step;

*/

-- ============================================================================
-- STEP 6 [WINDOW B]: Commit
-- ============================================================================
-- Copy and paste into Window B:
/*

-- [WINDOW B] Step 6: Commit
COMMIT;
SELECT 'Window B committed' AS step;

*/

-- ============================================================================
-- VERIFICATION (Run in any window)
-- ============================================================================
-- Copy and paste to verify:
/*

-- Check the result: Both bookings should be Approved (this is the BUG!)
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
  AND status = 'Approved'
ORDER BY requested_start_time;

-- If TWO rows appear, the bug is demonstrated:
-- Booking X (10:00-12:00) and Booking Y (11:00-13:00) BOTH approved
-- for the same room with overlapping times!

PRINT '';
PRINT '*** BUG CONFIRMED: Two overlapping bookings are both Approved! ***';
PRINT '*** This should never happen in a correct system.              ***';

*/
