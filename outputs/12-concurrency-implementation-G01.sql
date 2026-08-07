-- ============================================================================
-- Concurrency Implementation — Phase 2 — Group G01
-- DBMS: Microsoft SQL Server
-- Description: Stored procedures with concurrency control for booking
--              creation, approval, and maintenance escalation.
-- Prerequisite: Run 10-schema-migration-G01.sql first.
-- Design doc:   See 11-concurrency-design-G01.md for rationale.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- 1. sp_CreateBooking
--
-- Creates a new booking with concurrency control.
--
-- Concurrency mechanism:
--   1. BEGIN TRANSACTION
--   2. SET TRANSACTION ISOLATION LEVEL SERIALIZABLE
--   3. sp_getapplock('BookingLock_<space_code>', 'Exclusive', 5000)
--   4. Validate: requester active, space bookable, no overlap, no OOS maint
--   5. INSERT booking (auto-approve if eligible)
--   6. INSERT advisory acknowledgements
--   7. sp_releaseapplock + COMMIT
--
-- Parameters:
--   @requester_id           INT          — user creating the booking
--   @space_code             NVARCHAR(20) — target space
--   @start_time             DATETIME2    — requested start
--   @end_time               DATETIME2    — requested end
--   @purpose                NVARCHAR(MAX)— purpose of use
--   @expected_participants  INT          — expected attendees
--   @booking_type           NVARCHAR(25) — booking category
--
-- Output:
--   @booking_id      INT          — newly created booking ID (NULL on error)
--   @result_status   NVARCHAR(20) — 'Approved', 'Pending', or 'Error'
--   @result_message  NVARCHAR(500)— human-readable outcome description
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_CreateBooking
    @requester_id           INT,
    @space_code             NVARCHAR(20),
    @start_time             DATETIME2,
    @end_time               DATETIME2,
    @purpose                NVARCHAR(MAX),
    @expected_participants  INT,
    @booking_type           NVARCHAR(25),
    @booking_id             INT OUTPUT,
    @result_status          NVARCHAR(20) OUTPUT,
    @result_message         NVARCHAR(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @lock_result INT;
    DECLARE @lock_resource NVARCHAR(50) = 'BookingLock_' + @space_code;
    DECLARE @auto_approve BIT;
    DECLARE @space_status NVARCHAR(20);

    SET @booking_id = NULL;
    SET @result_status = 'Error';
    SET @result_message = '';

    -- Basic input validation.
    IF @start_time >= @end_time
    BEGIN
        SET @result_message = 'Invalid time range: start time must be before end time.';
        RETURN;
    END;

    IF @expected_participants <= 0
    BEGIN
        SET @result_message = 'Expected participants must be greater than zero.';
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

        -- ================================================================
        -- STEP 1: Acquire exclusive application lock on the space.
        -- This serializes all booking operations for the same space.
        -- Other spaces are NOT blocked.
        -- ================================================================
        EXEC @lock_result = sp_getapplock
            @Resource = @lock_resource,
            @LockMode = 'Exclusive',
            @LockTimeout = 5000;  -- 5-second timeout

        IF @lock_result < 0
        BEGIN
            SET @result_message = 'Could not acquire lock on space ''' + @space_code
                + '''. Another booking operation is in progress. Please try again. (Lock result: '
                + CAST(@lock_result AS NVARCHAR(10)) + ')';
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 2: Validate requester account status.
        -- BR10: Suspended/inactive users cannot book.
        -- ================================================================
        IF NOT EXISTS (
            SELECT 1 FROM Users
            WHERE user_id = @requester_id AND account_status = 'Active'
        )
        BEGIN
            SET @result_message = 'Requester (user_id=' + CAST(@requester_id AS NVARCHAR(10))
                + ') account is not active. Only active users can create bookings.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 3: Check space exists and get its status + auto-approve flag.
        -- BR2: Space must be in a bookable status.
        -- ================================================================
        SELECT @space_status = current_status,
               @auto_approve = auto_approve_eligible
        FROM Spaces
        WHERE space_code = @space_code;

        IF @space_status IS NULL
        BEGIN
            SET @result_message = 'Space ''' + @space_code + ''' not found.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        IF @space_status IN ('Under Maintenance', 'Temporarily Closed', 'Retired')
        BEGIN
            SET @result_message = 'Space ''' + @space_code + ''' is not available for booking (status: '
                + @space_status + ').';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 4: Check for overlapping approved/checked-in bookings.
        -- BR3: No two approved bookings can overlap for the same space.
        --
        -- Overlap condition: A.start < B.end AND B.start < A.end
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM Bookings
            WHERE space_code = @space_code
              AND status IN ('Approved', 'Checked In')
              AND requested_start_time < @end_time
              AND @start_time < requested_end_time
        )
        BEGIN
            SET @result_message = 'Time conflict: another approved booking overlaps the requested period ('
                + CONVERT(NVARCHAR(30), @start_time, 120) + ' to '
                + CONVERT(NVARCHAR(30), @end_time, 120) + ') for space ''' + @space_code + '''.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 5: Check for active Out-of-Service maintenance overlap.
        -- BR2 (Phase 2): Only Out-of-Service maintenance blocks booking.
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM MaintenanceRecords
            WHERE space_code = @space_code
              AND status IN ('Reported', 'In Progress')
              AND impact_level = 'Out-of-Service'
              AND (start_time IS NULL OR start_time < @end_time)
              AND (completion_time IS NULL OR @start_time < completion_time)
        )
        BEGIN
            SET @result_message = 'Space ''' + @space_code
                + ''' has out-of-service maintenance during the requested period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 5b: Check for active Advisory maintenance overlap.
        -- BR2 (Phase 2): Advisory maintenance restricts booking to time
        -- windows outside the maintenance period.
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM MaintenanceRecords
            WHERE space_code = @space_code
              AND status IN ('Reported', 'In Progress')
              AND impact_level = 'Advisory'
              AND (start_time IS NULL OR start_time < @end_time)
              AND (completion_time IS NULL OR @start_time < completion_time)
        )
        BEGIN
            SET @result_message = 'Space ''' + @space_code
                + ''' has advisory maintenance during the requested period. Please book outside the maintenance window.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 6: Determine booking status.
        -- BR14: Auto-approve if space is eligible.
        -- ================================================================
        DECLARE @new_status NVARCHAR(15);
        DECLARE @approver INT = NULL;
        DECLARE @decision_time DATETIME2 = NULL;
        DECLARE @decision_note NVARCHAR(MAX) = NULL;

        IF @auto_approve = 1
        BEGIN
            SET @new_status = 'Approved';
            SET @approver = @requester_id;
            SET @decision_time = SYSDATETIME();
            SET @decision_note = 'Auto-approved: space is eligible for instant booking.';
        END
        ELSE
        BEGIN
            SET @new_status = 'Pending';
        END;

        -- ================================================================
        -- STEP 7: Insert the booking.
        -- ================================================================
        INSERT INTO Bookings (
            requester_id, space_code, requested_start_time, requested_end_time,
            purpose_of_use, expected_participants, booking_type, status,
            approver_id, decision_time, decision_note
        )
        VALUES (
            @requester_id, @space_code, @start_time, @end_time,
            @purpose, @expected_participants, @booking_type, @new_status,
            @approver, @decision_time, @decision_note
        );

        SET @booking_id = SCOPE_IDENTITY();

        -- ================================================================
        -- STEP 8: Create advisory acknowledgements.
        -- BR11: Record acknowledgement for each active Advisory maintenance.
        -- ================================================================
        INSERT INTO BookingAdvisoryAcknowledgement (
            booking_id, maintenance_id, acknowledged_at, acknowledged_by
        )
        SELECT @booking_id, m.maintenance_id, SYSDATETIME(), @requester_id
        FROM MaintenanceRecords m
        WHERE m.space_code = @space_code
          AND m.status IN ('Reported', 'In Progress')
          AND m.impact_level = 'Advisory';

        -- ================================================================
        -- STEP 9: Release lock and commit.
        -- ================================================================
        EXEC sp_releaseapplock @Resource = @lock_resource;
        COMMIT TRANSACTION;

        SET @result_status = @new_status;
        IF @new_status = 'Approved'
            SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ' created and auto-approved successfully for space ''' + @space_code + '''.';
        ELSE
            SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ' created successfully for space ''' + @space_code + '''. Awaiting staff approval.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_status = 'Error';
        SET @result_message = 'Error creating booking: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- ============================================================================
-- 2. sp_ApproveBooking
--
-- Approves a pending booking with concurrency control.
--
-- Concurrency mechanism:
--   1. Read booking details (before transaction)
--   2. BEGIN TRANSACTION
--   3. SET TRANSACTION ISOLATION LEVEL SERIALIZABLE
--   4. sp_getapplock('BookingLock_<space_code>', 'Exclusive', 5000)
--   5. Re-check booking status (double-check pattern)
--   6. Validate: no overlap, no OOS maintenance, approver role
--   7. UPDATE booking to 'Approved'
--   8. sp_releaseapplock + COMMIT
--
-- Parameters:
--   @booking_id     INT           — booking to approve
--   @approver_id    INT           — staff approving
--   @decision_note  NVARCHAR(MAX) — approval note
--
-- Output:
--   @result_status  NVARCHAR(20)  — 'Approved' or 'Error'
--   @result_message NVARCHAR(500) — human-readable outcome
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_ApproveBooking
    @booking_id     INT,
    @approver_id    INT,
    @decision_note  NVARCHAR(MAX),
    @result_status  NVARCHAR(20) OUTPUT,
    @result_message NVARCHAR(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @lock_result INT;
    DECLARE @space_code NVARCHAR(20);
    DECLARE @start_time DATETIME2;
    DECLARE @end_time DATETIME2;
    DECLARE @current_status NVARCHAR(15);
    DECLARE @lock_resource NVARCHAR(50);

    SET @result_status = 'Error';
    SET @result_message = '';

    BEGIN TRY
        -- ================================================================
        -- STEP 1: Quick pre-check outside transaction (fail fast) and read
        -- space_code to compute lock resource.
        -- ================================================================
        IF NOT EXISTS (
            SELECT 1 FROM Bookings
            WHERE booking_id = @booking_id AND status = 'Pending'
        )
        BEGIN
            SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10)) + ' not found or not in Pending status.';
            RETURN;
        END;

        SELECT @space_code = space_code
        FROM Bookings
        WHERE booking_id = @booking_id;

        SET @lock_resource = 'BookingLock_' + @space_code;

        -- ================================================================
        -- STEP 2: Begin transaction and acquire lock.
        -- ================================================================
        BEGIN TRANSACTION;
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

        EXEC @lock_result = sp_getapplock
            @Resource = @lock_resource,
            @LockMode = 'Exclusive',
            @LockTimeout = 5000;

        IF @lock_result < 0
        BEGIN
            SET @result_message = 'Could not acquire lock on space ''' + @space_code
                + '''. Another booking operation is in progress. Please try again.';
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 3: Authoritative read inside the lock.
        -- Re-read ALL booking fields to guard against changes while
        -- waiting for the lock.
        -- ================================================================
        SELECT @space_code = space_code,
               @start_time = requested_start_time,
               @end_time = requested_end_time,
               @current_status = status
        FROM Bookings
        WHERE booking_id = @booking_id;

        IF @current_status <> 'Pending'
        BEGIN
            SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ' status changed to ''' + @current_status + ''' while waiting for lock.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        IF @lock_resource <> 'BookingLock_' + @space_code
        BEGIN
            SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ' was reassigned to a different space while waiting for lock. Please retry.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 4: Check for overlapping approved/checked-in bookings.
        -- BR3: Prevent double-booking.
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM Bookings
            WHERE space_code = @space_code
              AND booking_id <> @booking_id
              AND status IN ('Approved', 'Checked In')
              AND requested_start_time < @end_time
              AND @start_time < requested_end_time
        )
        BEGIN
            SET @result_message = 'Cannot approve booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ': another approved booking overlaps the requested period for space '''
                + @space_code + '''.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 5: Check for active Out-of-Service maintenance overlap.
        -- BR2 (Phase 2): Only OOS maintenance blocks approval.
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM MaintenanceRecords
            WHERE space_code = @space_code
              AND status IN ('Reported', 'In Progress')
              AND impact_level = 'Out-of-Service'
              AND (start_time IS NULL OR start_time < @end_time)
              AND (completion_time IS NULL OR @start_time < completion_time)
        )
        BEGIN
            SET @result_message = 'Cannot approve booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ': space ''' + @space_code
                + ''' has out-of-service maintenance during the booking period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 5b: Check for active Advisory maintenance overlap.
        -- ================================================================
        IF EXISTS (
            SELECT 1
            FROM MaintenanceRecords
            WHERE space_code = @space_code
              AND status IN ('Reported', 'In Progress')
              AND impact_level = 'Advisory'
              AND (start_time IS NULL OR start_time < @end_time)
              AND (completion_time IS NULL OR @start_time < completion_time)
        )
        BEGIN
            SET @result_message = 'Cannot approve booking #' + CAST(@booking_id AS NVARCHAR(10))
                + ': space ''' + @space_code
                + ''' has advisory maintenance during the booking period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 6: Validate approver role.
        -- BR9: Only Facility Staff and Facility Manager can approve.
        -- ================================================================
        IF NOT EXISTS (
            SELECT 1 FROM Users
            WHERE user_id = @approver_id
              AND role IN ('Facility Staff', 'Facility Manager')
              AND account_status = 'Active'
        )
        BEGIN
            SET @result_message = 'Approver (user_id=' + CAST(@approver_id AS NVARCHAR(10))
                + ') must be an active Facility Staff or Facility Manager.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- ================================================================
        -- STEP 7: Approve the booking.
        -- ================================================================
        UPDATE Bookings
        SET status = 'Approved',
            approver_id = @approver_id,
            decision_time = SYSDATETIME(),
            decision_note = @decision_note
        WHERE booking_id = @booking_id;

        -- ================================================================
        -- STEP 8: Release lock and commit.
        -- ================================================================
        EXEC sp_releaseapplock @Resource = @lock_resource;
        COMMIT TRANSACTION;

        SET @result_status = 'Approved';
        SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
            + ' approved successfully by user_id=' + CAST(@approver_id AS NVARCHAR(10)) + '.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_status = 'Error';
        SET @result_message = 'Error approving booking: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- ============================================================================
-- 3. sp_RejectBooking
--
-- Rejects a pending booking. No concurrency control needed because
-- rejection does not create a time-slot conflict.
--
-- Parameters:
--   @booking_id       INT           — booking to reject
--   @approver_id      INT           — staff rejecting
--   @rejection_reason NVARCHAR(MAX) — reason for rejection
--   @decision_note    NVARCHAR(MAX) — additional note
--
-- Output:
--   @result_status    NVARCHAR(20)  — 'Rejected' or 'Error'
--   @result_message   NVARCHAR(500) — human-readable outcome
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_RejectBooking
    @booking_id       INT,
    @approver_id      INT,
    @rejection_reason NVARCHAR(MAX),
    @decision_note    NVARCHAR(MAX),
    @result_status    NVARCHAR(20) OUTPUT,
    @result_message   NVARCHAR(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @current_status NVARCHAR(15);

    SET @result_status = 'Error';
    SET @result_message = '';

    -- Validate booking exists and is Pending.
    SELECT @current_status = status
    FROM Bookings
    WHERE booking_id = @booking_id;

    IF @current_status IS NULL
    BEGIN
        SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10)) + ' not found.';
        RETURN;
    END;

    IF @current_status <> 'Pending'
    BEGIN
        SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
            + ' is not in Pending status (current: ' + @current_status + ').';
        RETURN;
    END;

    -- Validate approver role.
    IF NOT EXISTS (
        SELECT 1 FROM Users
        WHERE user_id = @approver_id
          AND role IN ('Facility Staff', 'Facility Manager')
          AND account_status = 'Active'
    )
    BEGIN
        SET @result_message = 'Approver must be an active Facility Staff or Facility Manager.';
        RETURN;
    END;

    -- Reject the booking.
    UPDATE Bookings
    SET status = 'Rejected',
        approver_id = @approver_id,
        decision_time = SYSDATETIME(),
        decision_note = @decision_note,
        rejection_reason = @rejection_reason
    WHERE booking_id = @booking_id
      AND status = 'Pending';  -- Optimistic check

    IF @@ROWCOUNT = 0
    BEGIN
        SET @result_message = 'Booking status changed before rejection could be applied.';
        RETURN;
    END;

    SET @result_status = 'Rejected';
    SET @result_message = 'Booking #' + CAST(@booking_id AS NVARCHAR(10))
        + ' rejected successfully.';
END;
GO

-- ============================================================================
-- 4. sp_UpdateMaintenanceImpactLevel
--
-- Updates the impact_level of a maintenance record and logs the change.
-- If escalating to Out-of-Service, returns the count of affected bookings.
--
-- Parameters:
--   @maintenance_id         INT          — maintenance record to update
--   @new_level              NVARCHAR(15) — new impact level
--   @changed_by             INT          — staff making the change
--
-- Output:
--   @affected_booking_count INT          — bookings affected by escalation
--   @result_message         NVARCHAR(500)— human-readable outcome
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_UpdateMaintenanceImpactLevel
    @maintenance_id         INT,
    @new_level              NVARCHAR(15),
    @changed_by             INT,
    @affected_booking_count INT OUTPUT,
    @result_message         NVARCHAR(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @old_level NVARCHAR(15);
    DECLARE @space_code NVARCHAR(20);
    DECLARE @maint_status NVARCHAR(15);
    DECLARE @maint_start DATETIME2;
    DECLARE @maint_end DATETIME2;

    SET @affected_booking_count = 0;
    SET @result_message = '';

    BEGIN TRY
        -- ================================================================
        -- STEP 1: Get current maintenance details.
        -- ================================================================
        SELECT @old_level = impact_level,
               @space_code = space_code,
               @maint_status = status,
               @maint_start = start_time,
               @maint_end = completion_time
        FROM MaintenanceRecords
        WHERE maintenance_id = @maintenance_id;

        IF @old_level IS NULL
        BEGIN
            SET @result_message = 'Maintenance record #' + CAST(@maintenance_id AS NVARCHAR(10))
                + ' not found.';
            RETURN;
        END;

        IF @old_level = @new_level
        BEGIN
            SET @result_message = 'Impact level is already ''' + @new_level + '''. No change needed.';
            RETURN;
        END;

        IF @maint_status NOT IN ('Reported', 'In Progress')
        BEGIN
            SET @result_message = 'Cannot change impact level: maintenance #'
                + CAST(@maintenance_id AS NVARCHAR(10)) + ' is ''' + @maint_status + '''.';
            RETURN;
        END;

        -- Validate the new level value.
        IF @new_level NOT IN ('Out-of-Service', 'Advisory')
        BEGIN
            SET @result_message = 'Invalid impact level: ''' + @new_level
                + '''. Must be ''Out-of-Service'' or ''Advisory''.';
            RETURN;
        END;

        -- ================================================================
        -- STEP 2: Begin transaction, log the change, update the record.
        -- ================================================================
        BEGIN TRANSACTION;

        -- Log the impact level change.
        INSERT INTO MaintenanceImpactLog (
            maintenance_id, old_level, new_level, changed_at, changed_by
        )
        VALUES (
            @maintenance_id, @old_level, @new_level, SYSDATETIME(), @changed_by
        );

        -- Update the impact level.
        -- This will fire trg_Maintenance_SyncSpaceStatus which handles
        -- the space status update based on the new impact level.
        UPDATE MaintenanceRecords
        SET impact_level = @new_level
        WHERE maintenance_id = @maintenance_id;

        -- ================================================================
        -- STEP 3: If escalating to Out-of-Service, identify affected bookings.
        -- BR13: System must support finding affected bookings on escalation.
        -- ================================================================
        IF @new_level = 'Out-of-Service'
        BEGIN
            -- Count affected approved bookings that overlap the maintenance period.
            SELECT @affected_booking_count = COUNT(*)
            FROM Bookings b
            WHERE b.space_code = @space_code
              AND b.status IN ('Approved', 'Checked In')
              AND b.requested_start_time < ISNULL(@maint_end, '9999-12-31')
              AND ISNULL(@maint_start, '1900-01-01') < b.requested_end_time;
        END;

        COMMIT TRANSACTION;

        -- ================================================================
        -- STEP 4: Return affected booking details for staff notification.
        -- ================================================================
        IF @new_level = 'Out-of-Service' AND @affected_booking_count > 0
        BEGIN
            SELECT
                b.booking_id,
                b.requester_id,
                u.full_name       AS requester_name,
                u.email           AS requester_email,
                u.phone_number    AS requester_phone,
                b.requested_start_time AS booking_start,
                b.requested_end_time   AS booking_end,
                b.purpose_of_use,
                b.booking_type,
                b.status          AS booking_status
            FROM Bookings b
            INNER JOIN Users u ON b.requester_id = u.user_id
            WHERE b.space_code = @space_code
              AND b.status IN ('Approved', 'Checked In')
              AND b.requested_start_time < ISNULL(@maint_end, '9999-12-31')
              AND ISNULL(@maint_start, '1900-01-01') < b.requested_end_time
            ORDER BY b.requested_start_time;
        END;

        -- Build result message.
        IF @new_level = 'Out-of-Service' AND @affected_booking_count > 0
            SET @result_message = 'Maintenance #' + CAST(@maintenance_id AS NVARCHAR(10))
                + ' escalated to Out-of-Service. '
                + CAST(@affected_booking_count AS NVARCHAR(10))
                + ' approved booking(s) are affected and need staff follow-up.';
        ELSE IF @new_level = 'Out-of-Service'
            SET @result_message = 'Maintenance #' + CAST(@maintenance_id AS NVARCHAR(10))
                + ' escalated to Out-of-Service. No approved bookings are affected.';
        ELSE
            SET @result_message = 'Maintenance #' + CAST(@maintenance_id AS NVARCHAR(10))
                + ' downgraded to Advisory.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_message = 'Error updating impact level: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- ============================================================================
-- 5. HELPER: sp_FindAffectedBookings
--
-- Finds all approved/checked-in bookings that overlap a maintenance record's
-- period. Used for staff follow-up after escalation.
--
-- Parameters:
--   @maintenance_id INT — maintenance record to check against
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_FindAffectedBookings
    @maintenance_id INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @space_code NVARCHAR(20);
    DECLARE @maint_start DATETIME2;
    DECLARE @maint_end DATETIME2;

    SELECT @space_code = space_code,
           @maint_start = start_time,
           @maint_end = completion_time
    FROM MaintenanceRecords
    WHERE maintenance_id = @maintenance_id;

    IF @space_code IS NULL
    BEGIN
        PRINT 'Maintenance record not found.';
        RETURN;
    END;

    SELECT
        b.booking_id,
        b.space_code,
        b.requester_id,
        u.full_name AS requester_name,
        u.email AS requester_email,
        u.phone_number AS requester_phone,
        b.requested_start_time,
        b.requested_end_time,
        b.purpose_of_use,
        b.booking_type,
        b.status
    FROM Bookings b
    INNER JOIN Users u ON b.requester_id = u.user_id
    WHERE b.space_code = @space_code
      AND b.status IN ('Approved', 'Checked In')
      AND b.requested_start_time < ISNULL(@maint_end, '9999-12-31')
      AND ISNULL(@maint_start, '1900-01-01') < b.requested_end_time
    ORDER BY b.requested_start_time;
END;
GO

-- ============================================================================
-- 6. VERIFICATION
-- ============================================================================

PRINT '--- Stored procedures created/updated ---';
SELECT name, type_desc, modify_date
FROM sys.objects
WHERE name IN (
    'sp_CreateBooking',
    'sp_ApproveBooking',
    'sp_RejectBooking',
    'sp_UpdateMaintenanceImpactLevel',
    'sp_FindAffectedBookings'
)
AND type = 'P'
ORDER BY name;
GO

PRINT '--- Concurrency implementation complete. ---';
PRINT 'All booking operations should use these stored procedures.';
PRINT 'Direct INSERT/UPDATE on Bookings table bypasses concurrency controls.';
GO
