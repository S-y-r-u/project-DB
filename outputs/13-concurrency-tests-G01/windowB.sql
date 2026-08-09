USE SpaceBookingDB;
GO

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

-- [WINDOW B] Step 4: Approve Booking Y directly
-- Replace <booking_y_id> and <staff_b_id> with actual values.

-- NOTE: This may block briefly if the trigger tries to read rows locked by
-- Window A. If it blocks, proceed to Step 5 (commit Window A) and it will
-- unblock. In READ COMMITTED, the trigger may or may not catch the conflict
-- depending on timing — this is the bug.

UPDATE Bookings
SET status = 'Approved',
    approver_id = 13,
    decision_time = SYSDATETIME(),
    decision_note = 'Approved by Staff B (no concurrency control)'
WHERE booking_id = 13;

SELECT 'Window B approved Booking Y' AS step;

-- [WINDOW B] Step 6: Commit
COMMIT;
SELECT 'Window B committed' AS step;

-- ================================================================================

USE SpaceBookingDB;

-- [WINDOW B] Approve Booking Y via sp_ApproveBooking
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <booking_y_id> and <staff_b_id> with actual values
EXEC sp_ApproveBooking
    @booking_id = 15,
    @approver_id = 13,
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

-- ================================================================================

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

-- Insert with auto-approval (direct INSERT, no stored procedure)
-- Replace <user2_id> with actual value
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status,
                      approver_id, decision_time, decision_note)
VALUES (15, N'TEST-CONC-02', '2026-09-16 10:00:00', '2026-09-16 12:00:00',
        N'Auto-approve race - User 2', 5, N'Meeting', N'Approved',
        15, SYSDATETIME(), N'Auto-approved (no concurrency control)');

-- NOTE: This INSERT may block because the trigger trg_Booking_PreventOverlap
-- tries to read rows locked by Window A. If it blocks, proceed to Step 3
-- (commit Window A) and it will unblock. The trigger may or may not catch
-- the conflict depending on exact timing — demonstrating the unreliability.

SELECT 'Window B inserted auto-approved booking' AS step;
-- DO NOT COMMIT YET (or if blocked, go to Step 3).

-- If the trigger caught the conflict, this will have already rolled back
-- with an error. If not, commit will succeed (demonstrating the bug).
COMMIT;
SELECT 'Window B committed' AS step;

-- ================================================================================

USE SpaceBookingDB;

-- [WINDOW B] Create booking via sp_CreateBooking
DECLARE @booking_id INT;
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <user2_id> with actual value
EXEC sp_CreateBooking
    @requester_id = 15,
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
-- result_message contains: 'Time conflict: another approved booking overlaps'
-- Window B blocked on Window A's SERIALIZABLE range locks, then detected
-- the overlap after Window A committed.