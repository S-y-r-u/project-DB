USE SpaceBookingDB;
GO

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

-- [WINDOW A] Step 3: Approve Booking X directly
-- Replace <booking_x_id> and <staff_a_id> with actual values.
UPDATE Bookings
SET status = 'Approved',
    approver_id = 12,
    decision_time = SYSDATETIME(),
    decision_note = 'Approved by Staff A (no concurrency control)'
WHERE booking_id = 12;

SELECT 'Window A approved Booking X' AS step;
-- DO NOT COMMIT YET.

-- [WINDOW A] Step 5: Commit
COMMIT;
SELECT 'Window A committed' AS step;

-- ================================================================================

USE SpaceBookingDB;

-- [WINDOW A] Approve Booking X via sp_ApproveBooking
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <booking_x_id> and <staff_a_id> with actual values
EXEC sp_ApproveBooking
    @booking_id = 14,
    @approver_id = 12,
    @decision_note = N'Approved by Staff A (with concurrency control)',
    @result_status = @result_status OUTPUT,
    @result_message = @result_message OUTPUT;

SELECT
    'Window A' AS window,
    @result_status AS result_status,
    @result_message AS result_message;

-- Expected: result_status = 'Approved'
-- The stored procedure acquires the lock, checks for overlaps, and approves.

-- ================================================================================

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

-- Insert with auto-approval (direct INSERT, no stored procedure)
-- Replace <user1_id> with actual value
INSERT INTO Bookings (requester_id, space_code, requested_start_time, requested_end_time,
                      purpose_of_use, expected_participants, booking_type, status,
                      approver_id, decision_time, decision_note)
VALUES (14, N'TEST-CONC-02', '2026-09-16 10:00:00', '2026-09-16 12:00:00',
        N'Auto-approve race - User 1', 5, N'Meeting', N'Approved',
        14, SYSDATETIME(), N'Auto-approved (no concurrency control)');

SELECT 'Window A inserted auto-approved booking' AS step;
-- DO NOT COMMIT YET.

COMMIT;
SELECT 'Window A committed' AS step;

-- ================================================================================

USE SpaceBookingDB;

-- [WINDOW A] Create booking via sp_CreateBooking
DECLARE @booking_id INT;
DECLARE @result_status NVARCHAR(20);
DECLARE @result_message NVARCHAR(500);

-- Replace <user1_id> with actual value
EXEC sp_CreateBooking
    @requester_id = 14,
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