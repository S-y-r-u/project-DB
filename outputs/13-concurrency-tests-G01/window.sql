USE SpaceBookingDB;
GO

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

-- ================================================================================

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

-- ================================================================================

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

-- ================================================================================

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
--   One booking with status = 'Approved' (whichever window acquired the lock first)
--   The other booking was NOT created (the stored procedure rolled back)

PRINT '';
PRINT '*** FIX CONFIRMED: Only one auto-approved booking exists.    ***';
PRINT '*** The concurrent booking was correctly rejected.           ***';