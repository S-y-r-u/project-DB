-- ============================================================================
-- Schema Migration Script — Phase 2 — Group G01
-- DBMS: Microsoft SQL Server
-- Description: Incremental migration on top of Phase 1 database.
--              DO NOT recreate Phase 1 tables. This script uses ALTER TABLE
--              for modifications and CREATE TABLE for new entities.
-- Prerequisite: Run 05-db-definition-G01.sql (Phase 1) first.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- 1. ALTER EXISTING TABLES
-- ============================================================================

-- --------------------------------------------------------------------------
-- 1.1 MaintenanceRecords: Add impact_level column
--     Requirement: §1.1 — maintenance impact levels (Out-of-Service, Advisory)
--     Default: 'Out-of-Service' preserves Phase 1 behavior (all maintenance
--     blocked booking). Existing rows will receive this default.
-- --------------------------------------------------------------------------
ALTER TABLE MaintenanceRecords
    ADD impact_level NVARCHAR(15) NOT NULL
        CONSTRAINT DF_MaintenanceRecords_ImpactLevel DEFAULT 'Out-of-Service';
GO

ALTER TABLE MaintenanceRecords
    ADD CONSTRAINT CK_MaintenanceRecords_ImpactLevel
        CHECK (impact_level IN ('Out-of-Service', 'Advisory'));
GO

-- --------------------------------------------------------------------------
-- 1.2 Spaces: Add auto_approve_eligible column
--     Requirement: §1.2 — selected space types support instant booking
--     Default: 0 (off) — no spaces are auto-approvable until explicitly set.
-- --------------------------------------------------------------------------
ALTER TABLE Spaces
    ADD auto_approve_eligible BIT NOT NULL
        CONSTRAINT DF_Spaces_AutoApproveEligible DEFAULT 0;
GO

-- ============================================================================
-- 2. CREATE NEW TABLES
-- ============================================================================

-- --------------------------------------------------------------------------
-- 2.1 MaintenanceImpactLog
--     Requirement: §1.1 — track escalation/downgrade of impact levels
--     Traceability: 08-requirement-change-analysis §2.4,
--                   09-updated-erd-and-logical-design §5.6
-- --------------------------------------------------------------------------
CREATE TABLE MaintenanceImpactLog (
    log_id          INT         NOT NULL IDENTITY(1,1),
    maintenance_id  INT         NOT NULL,
    old_level       NVARCHAR(15) NOT NULL,
    new_level       NVARCHAR(15) NOT NULL,
    changed_at      DATETIME2   NOT NULL CONSTRAINT DF_MIL_ChangedAt DEFAULT SYSDATETIME(),
    changed_by      INT         NOT NULL,

    CONSTRAINT PK_MaintenanceImpactLog PRIMARY KEY (log_id),

    CONSTRAINT FK_MIL_MaintenanceId
        FOREIGN KEY (maintenance_id) REFERENCES MaintenanceRecords (maintenance_id)
        ON DELETE CASCADE
        ON UPDATE NO ACTION,

    CONSTRAINT FK_MIL_ChangedBy
        FOREIGN KEY (changed_by) REFERENCES Users (user_id)
        ON DELETE NO ACTION
        ON UPDATE NO ACTION,

    CONSTRAINT CK_MIL_OldLevel
        CHECK (old_level IN ('Out-of-Service', 'Advisory')),

    CONSTRAINT CK_MIL_NewLevel
        CHECK (new_level IN ('Out-of-Service', 'Advisory')),

    -- A log entry is only meaningful when the level actually changes.
    CONSTRAINT CK_MIL_LevelChanged
        CHECK (old_level <> new_level)
);
GO

-- --------------------------------------------------------------------------
-- 2.2 BookingAdvisoryAcknowledgement
--     Requirement: §1.1 — record that a requester was informed of advisory
--                  maintenance at booking time
--     Traceability: 08-requirement-change-analysis §2.5,
--                   09-updated-erd-and-logical-design §5.7
-- --------------------------------------------------------------------------
CREATE TABLE BookingAdvisoryAcknowledgement (
    acknowledgement_id  INT         NOT NULL IDENTITY(1,1),
    booking_id          INT         NOT NULL,
    maintenance_id      INT         NOT NULL,
    acknowledged_at     DATETIME2   NOT NULL CONSTRAINT DF_BAA_AcknowledgedAt DEFAULT SYSDATETIME(),
    acknowledged_by     INT         NOT NULL,

    CONSTRAINT PK_BookingAdvisoryAck PRIMARY KEY (acknowledgement_id),

    -- A booking should only acknowledge a specific advisory once.
    CONSTRAINT UQ_BAA_BookingMaintenance UNIQUE (booking_id, maintenance_id),

    CONSTRAINT FK_BAA_BookingId
        FOREIGN KEY (booking_id) REFERENCES Bookings (booking_id)
        ON DELETE CASCADE
        ON UPDATE NO ACTION,

    CONSTRAINT FK_BAA_MaintenanceId
        FOREIGN KEY (maintenance_id) REFERENCES MaintenanceRecords (maintenance_id)
        ON DELETE NO ACTION
        ON UPDATE NO ACTION,

    CONSTRAINT FK_BAA_AcknowledgedBy
        FOREIGN KEY (acknowledged_by) REFERENCES Users (user_id)
        ON DELETE NO ACTION
        ON UPDATE NO ACTION
);
GO

-- ============================================================================
-- 3. NEW INDEXES FOR PHASE 2 TABLES
-- ============================================================================

-- Look up impact log entries by maintenance record.
CREATE INDEX IX_MIL_MaintenanceId
    ON MaintenanceImpactLog (maintenance_id);

-- Look up acknowledgements by booking.
CREATE INDEX IX_BAA_BookingId
    ON BookingAdvisoryAcknowledgement (booking_id);

-- Look up acknowledgements by maintenance record.
CREATE INDEX IX_BAA_MaintenanceId
    ON BookingAdvisoryAcknowledgement (maintenance_id);

-- Support queries that filter MaintenanceRecords by impact_level and status.
CREATE INDEX IX_MaintenanceRecords_ImpactLevel
    ON MaintenanceRecords (space_code, impact_level, status)
    WHERE status IN ('Reported', 'In Progress');
GO

-- ============================================================================
-- 4. UPDATED TRIGGERS
-- ============================================================================

-- --------------------------------------------------------------------------
-- 4.1 Drop and recreate trg_Maintenance_SyncSpaceStatus
--
-- Phase 2 change: Only 'Out-of-Service' maintenance sets the space to
-- 'Under Maintenance'. Advisory-only maintenance does NOT change space status.
--
-- Logic:
--   ON INSERT/UPDATE of MaintenanceRecords:
--   1. If any active record (Reported/In Progress) with impact_level =
--      'Out-of-Service' exists for the space → set 'Under Maintenance'.
--   2. If no active Out-of-Service records exist AND the space is currently
--      'Under Maintenance' → revert to 'Available'.
--   3. Advisory-only records do not affect space status.
-- --------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_Maintenance_SyncSpaceStatus;
GO

CREATE TRIGGER trg_Maintenance_SyncSpaceStatus
    ON MaintenanceRecords
    AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Step 1: Set 'Under Maintenance' for spaces with active Out-of-Service records.
    UPDATE s
    SET current_status = 'Under Maintenance'
    FROM Spaces s
    INNER JOIN inserted i ON s.space_code = i.space_code
    WHERE i.status IN ('Reported', 'In Progress')
      AND i.impact_level = 'Out-of-Service'
      AND s.current_status NOT IN ('Temporarily Closed', 'Retired');

    -- Step 2: Revert to 'Available' for spaces where the maintenance record
    -- was completed/cancelled AND no other active Out-of-Service maintenance
    -- exists for that space.
    UPDATE s
    SET current_status = 'Available'
    FROM Spaces s
    INNER JOIN inserted i ON s.space_code = i.space_code
    WHERE i.status IN ('Completed', 'Cancelled')
      AND s.current_status = 'Under Maintenance'
      AND NOT EXISTS (
          SELECT 1
          FROM MaintenanceRecords m
          WHERE m.space_code = s.space_code
            AND m.status IN ('Reported', 'In Progress')
            AND m.impact_level = 'Out-of-Service'
      );

    -- Step 3: Also revert spaces where impact_level was downgraded from
    -- 'Out-of-Service' to 'Advisory' and no other Out-of-Service records remain.
    UPDATE s
    SET current_status = 'Available'
    FROM Spaces s
    INNER JOIN inserted i ON s.space_code = i.space_code
    INNER JOIN deleted d ON i.maintenance_id = d.maintenance_id
    WHERE d.impact_level = 'Out-of-Service'
      AND i.impact_level = 'Advisory'
      AND s.current_status = 'Under Maintenance'
      AND NOT EXISTS (
          SELECT 1
          FROM MaintenanceRecords m
          WHERE m.space_code = s.space_code
            AND m.status IN ('Reported', 'In Progress')
            AND m.impact_level = 'Out-of-Service'
            AND m.maintenance_id <> i.maintenance_id
      );
END;
GO

-- --------------------------------------------------------------------------
-- 4.2 Drop and recreate trg_Booking_PreventOverlap
--
-- Phase 2 change: Added HOLDLOCK hint to the overlap check so the trigger
-- provides SERIALIZABLE-level protection even when callers bypass the
-- stored procedures and issue direct DML.
-- --------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_Booking_PreventOverlap;
GO

CREATE TRIGGER trg_Booking_PreventOverlap
    ON Bookings
    AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM Bookings b1 WITH (HOLDLOCK)
        INNER JOIN inserted i
            ON  b1.space_code = i.space_code
            AND b1.booking_id <> i.booking_id
            AND b1.requested_start_time < i.requested_end_time
            AND i.requested_start_time < b1.requested_end_time
        WHERE i.status IN ('Approved', 'Checked In')
          AND b1.status IN ('Approved', 'Checked In')
    )
    BEGIN
        RAISERROR ('Booking conflict: the requested time period overlaps with an existing approved booking for this space.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

-- ============================================================================
-- 5. STORED PROCEDURES FOR CONCURRENCY CONTROL
-- ============================================================================

-- --------------------------------------------------------------------------
-- 5.1 sp_CreateBooking
--
-- Creates a new booking with concurrency control.
-- Uses SERIALIZABLE isolation + sp_getapplock to prevent race conditions.
--
-- If the space has auto_approve_eligible = 1, the booking is automatically
-- approved (status = 'Approved'). Otherwise, status = 'Pending'.
--
-- For spaces with active Advisory maintenance, creates acknowledgement
-- records in BookingAdvisoryAcknowledgement.
--
-- Parameters:
--   @requester_id, @space_code, @start_time, @end_time, @purpose,
--   @expected_participants, @booking_type
-- Output:
--   @booking_id (the newly created booking ID)
--   @result_status ('Approved', 'Pending', or 'Error')
--   @result_message (description of the outcome)
-- --------------------------------------------------------------------------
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

    BEGIN TRY
        BEGIN TRANSACTION;
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

        -- Acquire exclusive application lock on the space.
        -- This serializes all booking operations for the same space.
        EXEC @lock_result = sp_getapplock
            @Resource = @lock_resource,
            @LockMode = 'Exclusive',
            @LockTimeout = 5000;  -- 5-second timeout

        IF @lock_result < 0
        BEGIN
            SET @result_message = 'Could not acquire lock on space. Another booking operation is in progress. Please try again.';
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Validate requester account status.
        IF NOT EXISTS (
            SELECT 1 FROM Users
            WHERE user_id = @requester_id AND account_status = 'Active'
        )
        BEGIN
            SET @result_message = 'Requester account is not active.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check space exists and get its status and auto-approve setting.
        SELECT @space_status = current_status,
               @auto_approve = auto_approve_eligible
        FROM Spaces
        WHERE space_code = @space_code;

        IF @space_status IS NULL
        BEGIN
            SET @result_message = 'Space not found.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Block booking if space is Under Maintenance, Temporarily Closed, or Retired.
        IF @space_status IN ('Under Maintenance', 'Temporarily Closed', 'Retired')
        BEGIN
            SET @result_message = 'Space is not available for booking (status: ' + @space_status + ').';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for overlapping approved/checked-in bookings.
        IF EXISTS (
            SELECT 1
            FROM Bookings
            WHERE space_code = @space_code
              AND status IN ('Approved', 'Checked In')
              AND requested_start_time < @end_time
              AND @start_time < requested_end_time
        )
        BEGIN
            SET @result_message = 'Time conflict: another approved booking overlaps the requested period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for active Out-of-Service maintenance overlapping the booking period.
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
            SET @result_message = 'Space has out-of-service maintenance during the requested period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for active Advisory maintenance overlapping the booking period.
        -- Advisory maintenance does not change space status, but bookings
        -- are restricted to time windows outside the advisory period.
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
            SET @result_message = 'Space has advisory maintenance during the requested period. Please book outside the maintenance window.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Determine booking status.
        DECLARE @new_status NVARCHAR(15);
        DECLARE @approver INT = NULL;
        DECLARE @decision_time DATETIME2 = NULL;
        DECLARE @decision_note NVARCHAR(MAX) = NULL;

        IF @auto_approve = 1
        BEGIN
            SET @new_status = 'Approved';
            -- For auto-approved bookings, the system acts as approver.
            -- Use the requester as approver since there is no staff involved.
            SET @approver = @requester_id;
            SET @decision_time = SYSDATETIME();
            SET @decision_note = 'Auto-approved: space is eligible for instant booking.';
        END
        ELSE
        BEGIN
            SET @new_status = 'Pending';
        END;

        -- Insert the booking.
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

        -- Create advisory acknowledgements for active Advisory maintenance.
        INSERT INTO BookingAdvisoryAcknowledgement (
            booking_id, maintenance_id, acknowledged_at, acknowledged_by
        )
        SELECT @booking_id, m.maintenance_id, SYSDATETIME(), @requester_id
        FROM MaintenanceRecords m
        WHERE m.space_code = @space_code
          AND m.status IN ('Reported', 'In Progress')
          AND m.impact_level = 'Advisory';

        -- Release the lock explicitly (will also release on COMMIT).
        EXEC sp_releaseapplock @Resource = @lock_resource;

        COMMIT TRANSACTION;

        SET @result_status = @new_status;
        IF @new_status = 'Approved'
            SET @result_message = 'Booking created and auto-approved successfully.';
        ELSE
            SET @result_message = 'Booking created successfully. Awaiting staff approval.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_status = 'Error';
        SET @result_message = 'Error: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- --------------------------------------------------------------------------
-- 5.2 sp_ApproveBooking
--
-- Approves a pending booking with concurrency control.
-- Uses SERIALIZABLE isolation + sp_getapplock to prevent two staff members
-- from simultaneously approving overlapping bookings for the same space.
--
-- Parameters:
--   @booking_id, @approver_id, @decision_note
-- Output:
--   @result_status ('Approved' or 'Error')
--   @result_message (description of the outcome)
-- --------------------------------------------------------------------------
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
        -- Quick pre-check outside the transaction (for early exit only;
        -- authoritative read happens inside the lock below).
        IF NOT EXISTS (
            SELECT 1 FROM Bookings
            WHERE booking_id = @booking_id AND status = 'Pending'
        )
        BEGIN
            SET @result_message = 'Booking not found or not in Pending status.';
            RETURN;
        END;

        -- Read space_code to compute lock resource.
        SELECT @space_code = space_code
        FROM Bookings
        WHERE booking_id = @booking_id;

        SET @lock_resource = 'BookingLock_' + @space_code;

        BEGIN TRANSACTION;
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

        -- Acquire exclusive application lock on the space.
        EXEC @lock_result = sp_getapplock
            @Resource = @lock_resource,
            @LockMode = 'Exclusive',
            @LockTimeout = 5000;

        IF @lock_result < 0
        BEGIN
            SET @result_message = 'Could not acquire lock on space. Another booking operation is in progress. Please try again.';
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Authoritative read inside the lock — re-read ALL booking fields
        -- to guard against changes that occurred while waiting for the lock.
        SELECT @space_code = space_code,
               @start_time = requested_start_time,
               @end_time = requested_end_time,
               @current_status = status
        FROM Bookings
        WHERE booking_id = @booking_id;

        IF @current_status <> 'Pending'
        BEGIN
            SET @result_message = 'Booking status changed to ' + @current_status + ' while waiting for lock.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- If space_code changed while we waited, our lock is on the wrong
        -- resource. Abort and let the caller retry.
        IF @lock_resource <> 'BookingLock_' + @space_code
        BEGIN
            SET @result_message = 'Booking was reassigned to a different space while waiting for lock. Please retry.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for overlapping approved/checked-in bookings.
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
            SET @result_message = 'Cannot approve: another approved booking overlaps the requested period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for active Out-of-Service maintenance overlapping the booking period.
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
            SET @result_message = 'Cannot approve: space has out-of-service maintenance during the booking period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Check for active Advisory maintenance overlapping the booking period.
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
            SET @result_message = 'Cannot approve: space has advisory maintenance during the booking period.';
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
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
            EXEC sp_releaseapplock @Resource = @lock_resource;
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Approve the booking.
        UPDATE Bookings
        SET status = 'Approved',
            approver_id = @approver_id,
            decision_time = SYSDATETIME(),
            decision_note = @decision_note
        WHERE booking_id = @booking_id;

        -- Release lock explicitly.
        EXEC sp_releaseapplock @Resource = @lock_resource;

        COMMIT TRANSACTION;

        SET @result_status = 'Approved';
        SET @result_message = 'Booking approved successfully.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_status = 'Error';
        SET @result_message = 'Error: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- --------------------------------------------------------------------------
-- 5.3 sp_UpdateMaintenanceImpactLevel
--
-- Updates the impact_level of a maintenance record and logs the change
-- in MaintenanceImpactLog. If escalating to Out-of-Service, identifies
-- affected approved bookings.
--
-- Parameters:
--   @maintenance_id, @new_level, @changed_by
-- Output:
--   @affected_booking_count (number of approved bookings affected by escalation)
--   @result_message (description of the outcome)
-- --------------------------------------------------------------------------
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
        -- Get current maintenance details.
        SELECT @old_level = impact_level,
               @space_code = space_code,
               @maint_status = status,
               @maint_start = start_time,
               @maint_end = completion_time
        FROM MaintenanceRecords
        WHERE maintenance_id = @maintenance_id;

        IF @old_level IS NULL
        BEGIN
            SET @result_message = 'Maintenance record not found.';
            RETURN;
        END;

        IF @old_level = @new_level
        BEGIN
            SET @result_message = 'Impact level is already ' + @new_level + '. No change needed.';
            RETURN;
        END;

        IF @maint_status NOT IN ('Reported', 'In Progress')
        BEGIN
            SET @result_message = 'Cannot change impact level: maintenance is ' + @maint_status + '.';
            RETURN;
        END;

        BEGIN TRANSACTION;

        -- Log the change.
        INSERT INTO MaintenanceImpactLog (
            maintenance_id, old_level, new_level, changed_at, changed_by
        )
        VALUES (
            @maintenance_id, @old_level, @new_level, SYSDATETIME(), @changed_by
        );

        -- Update the impact level (this will fire the trigger).
        UPDATE MaintenanceRecords
        SET impact_level = @new_level
        WHERE maintenance_id = @maintenance_id;

        -- If escalating to Out-of-Service, count affected approved bookings.
        IF @new_level = 'Out-of-Service'
        BEGIN
            SELECT @affected_booking_count = COUNT(*)
            FROM Bookings b
            WHERE b.space_code = @space_code
              AND b.status IN ('Approved', 'Checked In')
              AND b.requested_start_time < ISNULL(@maint_end, '9999-12-31')
              AND ISNULL(@maint_start, '1900-01-01') < b.requested_end_time;
        END;

        COMMIT TRANSACTION;

        -- Return affected booking details for staff notification.
        -- This result set provides requester contact info so staff can
        -- follow up with affected users.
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

        IF @new_level = 'Out-of-Service' AND @affected_booking_count > 0
            SET @result_message = 'Impact level escalated to Out-of-Service. '
                + CAST(@affected_booking_count AS NVARCHAR(10))
                + ' approved booking(s) are affected and need staff follow-up.';
        ELSE IF @new_level = 'Out-of-Service'
            SET @result_message = 'Impact level escalated to Out-of-Service. No approved bookings are affected.';
        ELSE
            SET @result_message = 'Impact level downgraded to Advisory.';

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @result_message = 'Error: ' + ERROR_MESSAGE();
    END CATCH;
END;
GO

-- ============================================================================
-- 6. UTILITY QUERIES (used by stored procedures and reporting)
-- ============================================================================

-- --------------------------------------------------------------------------
-- 6.1 View: vw_AffectedBookingsOnEscalation
--     Returns approved bookings that overlap a given maintenance record's
--     period. Used when escalating from Advisory to Out-of-Service.
-- --------------------------------------------------------------------------
CREATE OR ALTER VIEW vw_ActiveAdvisories AS
SELECT
    m.maintenance_id,
    m.space_code,
    m.problem_description,
    m.problem_type,
    m.impact_level,
    m.status AS maintenance_status,
    m.start_time AS maintenance_start,
    m.completion_time AS maintenance_end
FROM MaintenanceRecords m
WHERE m.status IN ('Reported', 'In Progress')
  AND m.impact_level = 'Advisory';
GO

-- ============================================================================
-- 7. DEFAULT VALUES FOR EXISTING DATA
-- ============================================================================

-- Existing MaintenanceRecords rows already received the DEFAULT 'Out-of-Service'
-- via the ALTER TABLE ADD ... DEFAULT statement in Section 1.1.
-- No additional UPDATE is needed for existing data.

-- Existing Spaces rows already received the DEFAULT 0 for auto_approve_eligible
-- via the ALTER TABLE ADD ... DEFAULT statement in Section 1.2.
-- No additional UPDATE is needed for existing data.

-- ============================================================================
-- 8. MIGRATION VERIFICATION QUERIES
-- ============================================================================

-- Verify the new columns exist with correct defaults.
PRINT '--- Verification: MaintenanceRecords.impact_level ---';
SELECT maintenance_id, impact_level
FROM MaintenanceRecords;

PRINT '--- Verification: Spaces.auto_approve_eligible ---';
SELECT space_code, auto_approve_eligible
FROM Spaces;

PRINT '--- Verification: New tables created ---';
SELECT TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_NAME IN ('MaintenanceImpactLog', 'BookingAdvisoryAcknowledgement');

PRINT '--- Verification: New constraints ---';
SELECT
    tc.TABLE_NAME,
    tc.CONSTRAINT_NAME,
    tc.CONSTRAINT_TYPE
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS tc
WHERE tc.TABLE_NAME IN (
    'MaintenanceRecords', 'Spaces',
    'MaintenanceImpactLog', 'BookingAdvisoryAcknowledgement'
)
ORDER BY tc.TABLE_NAME, tc.CONSTRAINT_TYPE;

PRINT '--- Verification: Stored procedures ---';
SELECT name, type_desc
FROM sys.objects
WHERE name IN ('sp_CreateBooking', 'sp_ApproveBooking', 'sp_UpdateMaintenanceImpactLevel')
  AND type = 'P';

PRINT '--- Migration complete. ---';
GO

-- ============================================================================
-- 9. COMPLETE PHASE 2 CONSTRAINT INVENTORY
-- ============================================================================
--
-- Phase 1 objects (unchanged):
--   Tables:           5 (Users, Spaces, Facilities, Bookings, MaintenanceRecords)
--   Primary keys:     5
--   Foreign keys:     8
--   UNIQUE:           2 (Users.email, Spaces.location)
--   CHECK (enum):     8
--   CHECK (range):    3
--   CHECK (cond):     3 + 1 = 4
--   Triggers:         2 (trg_Maintenance_SyncSpaceStatus modified, trg_Booking_PreventOverlap unchanged)
--   Indexes:          4
--
-- Phase 2 additions:
--   New tables:       2 (MaintenanceImpactLog, BookingAdvisoryAcknowledgement)
--   New columns:      2 (MaintenanceRecords.impact_level, Spaces.auto_approve_eligible)
--   New PKs:          2 (MaintenanceImpactLog.log_id, BookingAdvisoryAcknowledgement.acknowledgement_id)
--   New FKs:          5 (MIL.maintenance_id, MIL.changed_by, BAA.booking_id, BAA.maintenance_id, BAA.acknowledged_by)
--   New UNIQUE:       1 (BAA.(booking_id, maintenance_id))
--   New CHECK:        4 (impact_level, old_level, new_level, old<>new)
--   New defaults:     4 (impact_level, auto_approve_eligible, changed_at, acknowledged_at)
--   New indexes:      4 (IX_MIL_MaintenanceId, IX_BAA_BookingId, IX_BAA_MaintenanceId, IX_MR_ImpactLevel)
--   New SPs:          3 (sp_CreateBooking, sp_ApproveBooking, sp_UpdateMaintenanceImpactLevel)
--   New views:        1 (vw_ActiveAdvisories)
--   Modified trigger: 1 (trg_Maintenance_SyncSpaceStatus — now checks impact_level)
--
-- Totals:
--   Tables:           7
--   Primary keys:     7
--   Foreign keys:    13
--   UNIQUE:           3
--   CHECK:           16
--   Defaults:         4
--   Indexes:          8
--   Triggers:         2
--   Stored procs:     3
--   Views:            1
-- ============================================================================
