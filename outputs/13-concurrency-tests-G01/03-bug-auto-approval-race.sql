-- ============================================================================
-- BUG DEMONSTRATION: Auto-Approval Race Condition
-- Group G01
--
-- This script demonstrates the race condition when two users simultaneously
-- book the same auto-approve-eligible space for overlapping times WITHOUT
-- using the concurrency-safe stored procedure.
--
-- SETUP: Run 00-test-setup.sql first.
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

DECLARE @user1_id INT, @user2_id INT;

SELECT @user1_id = user_id FROM Users WHERE email = N'test_user_1@university.edu';
SELECT @user2_id = user_id FROM Users WHERE email = N'test_user_2@university.edu';

PRINT 'User 1 ID: ' + CAST(@user1_id AS NVARCHAR(10));
PRINT 'User 2 ID: ' + CAST(@user2_id AS NVARCHAR(10));

-- Verify TEST-CONC-02 is auto-approve eligible.
SELECT space_code, space_name, auto_approve_eligible
FROM Spaces WHERE space_code = N'TEST-CONC-02';

PRINT '';
PRINT '=== Simulate two users simultaneously booking the same auto-approve room. ===';
PRINT 'Replace <user1_id> and <user2_id> with actual IDs.';
GO

-- ============================================================================
-- STEP 1 [WINDOW A]: Begin transaction, check availability
-- ============================================================================
-- Copy and paste into Window A:
/*

USE SpaceBookingDB;

-- [WINDOW A] Step 1: Begin transaction
BEGIN TRANSACTION;

-- Simulate checking for overlapping bookings (what a naive implementation does)
SELECT 'Window A checking overlaps...' AS step;
SELECT booking_id, status, requested_start_time, requested_end_time
FROM Bookings
WHERE space_code = N'TEST-CONC-02'
  AND status IN ('Approved', 'Checked In')
  AND requested_start_time < '2026-09-16 12:00:00'
  AND '2026-09-16 10:00:00' < requested_end_time;

-- Result: No rows (no approved overlap)
*/

-- ============================================================================
-- STEP 2 [WINDOW B]: Begin transaction, check availability, insert
-- ============================================================================
-- Copy and paste into Window B:
/*

USE SpaceBookingDB;

-- [WINDOW B] Step 2: Begin transaction
BEGIN TRANSACTION;

-- Check for overlaps (Window A's insert is NOT visible yet!)
SELECT 'Window B checking overlaps...' AS step;
SELECT booking_id, status, requested_start_time, requested_end_time
FROM Bookings
WHERE space_code = N'TEST-CONC-02'
  AND status IN ('Approved', 'Checked In')
  AND requested_start_time < '2026-09-16 12:00:00'
  AND '2026-09-16 10:00:00' < requested_end_time;

-- Result: No rows! (Window A's uncommitted insert is invisible under READ COMMITTED)
*/

-- ============================================================================
-- STEP 3 [WINDOW A]: Insert
-- ============================================================================
-- Copy and paste into Window A:
/*

-- Insert with auto-approval (direct INSERT, no stored procedure)
-- Replace <user1_id> with actual value
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status,
                      approver_id, decision_time, decision_note)
VALUES (<user1_id>, N'TEST-CONC-02', '2026-09-16 10:00:00', '2026-09-16 12:00:00',
        N'Auto-approve race - User 1', 5, N'Meeting', N'Approved',
        <user1_id>, SYSDATETIME(), N'Auto-approved (no concurrency control)');

SELECT 'Window A inserted auto-approved booking' AS step;
-- DO NOT COMMIT YET.

*/

-- ============================================================================
-- STEP 4 [WINDOW B]: Insert
-- ============================================================================
-- Copy and paste into Window B:
/*
-- Insert with auto-approval (direct INSERT, no stored procedure)
-- Replace <user2_id> with actual value
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status,
                      approver_id, decision_time, decision_note)
VALUES (<user2_id>, N'TEST-CONC-02', '2026-09-16 10:00:00', '2026-09-16 12:00:00',
        N'Auto-approve race - User 2', 5, N'Meeting', N'Approved',
        <user2_id>, SYSDATETIME(), N'Auto-approved (no concurrency control)');

-- NOTE: This INSERT may block because the trigger trg_Booking_PreventOverlap
-- tries to read rows locked by Window A. If it blocks, proceed to Step 3
-- (commit Window A) and it will unblock. The trigger may or may not catch
-- the conflict depending on exact timing — demonstrating the unreliability.

SELECT 'Window B inserted auto-approved booking' AS step;
-- DO NOT COMMIT YET (or if blocked, go to Step 3).
*/

-- ============================================================================
-- STEP 5 [WINDOW A]: Commit
-- ============================================================================
-- Copy and paste into Window A:
/*

COMMIT;
SELECT 'Window A committed' AS step;

*/

-- ============================================================================
-- STEP 6 [WINDOW B]: Commit
-- ============================================================================
-- Copy and paste into Window B:
/*

-- If the trigger caught the conflict, this will have already rolled back
-- with an error. If not, commit will succeed (demonstrating the bug).
COMMIT;
SELECT 'Window B committed' AS step;

*/

-- ============================================================================
-- VERIFICATION (Run in any window)
-- ============================================================================
/*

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
  AND status = 'Approved'
ORDER BY booking_id;

-- If TWO rows appear with identical time ranges, the bug is demonstrated.
-- The trigger's behavior under concurrent transactions is unreliable.

PRINT '';
PRINT '*** BUG: Two identical auto-approved bookings exist for the same time! ***';
PRINT '*** NOTE: Depending on timing, the trigger MAY catch this sometimes.   ***';
PRINT '*** The point is that it is NOT guaranteed to prevent the conflict.     ***';

*/
