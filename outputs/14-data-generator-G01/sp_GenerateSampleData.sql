-- ============================================================================
-- Sample Data Generator — Phase 2 — Group G01
-- DBMS: Microsoft SQL Server
-- Description: T-SQL stored procedure that generates ≥100,000 booking records
--              across 3+ academic years with realistic distributions.
-- Prerequisite: Run 05-db-definition-G01.sql and 10-schema-migration-G01.sql.
-- ============================================================================

USE SpaceBookingDB;
GO

-- ============================================================================
-- sp_GenerateSampleData
--
-- Generates realistic large-scale sample data:
--   - ~200 users (students, lecturers, TAs, staff)
--   - ~50 spaces with facilities
--   - ≥100,000 bookings across 3 academic years (AY 2024-2027)
--   - ~500 maintenance records with both impact levels
--   - ~50 escalation/downgrade log entries
--   - ~2,000 advisory acknowledgements
--
-- Parameters:
--   @target_bookings INT — target number of bookings (default 120,000)
--   @seed            INT — random seed for reproducibility (default 42)
-- ============================================================================
CREATE OR ALTER PROCEDURE sp_GenerateSampleData
    @target_bookings INT = 120000,
    @seed            INT = 42
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @start_time DATETIME2 = SYSDATETIME();
    DECLARE @msg NVARCHAR(500);

    PRINT '=== Sample Data Generator — Phase 2 — Group G01 ===';
    PRINT 'Target bookings: ' + CAST(@target_bookings AS NVARCHAR(20));
    PRINT 'Random seed: ' + CAST(@seed AS NVARCHAR(20));
    PRINT 'Started at: ' + CONVERT(NVARCHAR(30), @start_time, 120);
    PRINT '';

    -- ====================================================================
    -- 0. DISABLE TRIGGERS for bulk insert performance
    -- ====================================================================
    PRINT 'Disabling triggers for bulk insert...';
    DISABLE TRIGGER trg_Maintenance_SyncSpaceStatus ON MaintenanceRecords;
    --DISABLE TRIGGER trg_Booking_PreventOverlap ON Bookings;

    -- ====================================================================
    -- 1. GENERATE USERS (~200)
    -- ====================================================================
    PRINT 'Generating users...';

    -- Temp table for first/last names
    DECLARE @FirstNames TABLE (id INT IDENTITY(1,1), name NVARCHAR(50));
    DECLARE @LastNames TABLE (id INT IDENTITY(1,1), name NVARCHAR(50));

    INSERT INTO @FirstNames (name) VALUES
        (N'James'),(N'Mary'),(N'Robert'),(N'Patricia'),(N'John'),(N'Jennifer'),
        (N'Michael'),(N'Linda'),(N'David'),(N'Elizabeth'),(N'William'),(N'Barbara'),
        (N'Richard'),(N'Susan'),(N'Joseph'),(N'Jessica'),(N'Thomas'),(N'Sarah'),
        (N'Christopher'),(N'Karen'),(N'Daniel'),(N'Lisa'),(N'Matthew'),(N'Nancy'),
        (N'Anthony'),(N'Betty'),(N'Mark'),(N'Margaret'),(N'Steven'),(N'Sandra'),
        (N'Andrew'),(N'Ashley'),(N'Paul'),(N'Dorothy'),(N'Joshua'),(N'Kimberly'),
        (N'Kenneth'),(N'Emily'),(N'Kevin'),(N'Donna');

    INSERT INTO @LastNames (name) VALUES
        (N'Smith'),(N'Johnson'),(N'Williams'),(N'Brown'),(N'Jones'),(N'Garcia'),
        (N'Miller'),(N'Davis'),(N'Rodriguez'),(N'Martinez'),(N'Hernandez'),(N'Lopez'),
        (N'Gonzalez'),(N'Wilson'),(N'Anderson'),(N'Thomas'),(N'Taylor'),(N'Moore'),
        (N'Jackson'),(N'Martin'),(N'Lee'),(N'Perez'),(N'Thompson'),(N'White'),
        (N'Harris'),(N'Sanchez'),(N'Clark'),(N'Ramirez'),(N'Lewis'),(N'Robinson'),
        (N'Walker'),(N'Young'),(N'Allen'),(N'King'),(N'Wright'),(N'Scott'),
        (N'Torres'),(N'Nguyen'),(N'Hill'),(N'Flores');

    DECLARE @fn_count INT = (SELECT COUNT(*) FROM @FirstNames);
    DECLARE @ln_count INT = (SELECT COUNT(*) FROM @LastNames);

    -- Role distribution: 120 students, 30 lecturers, 20 TAs, 15 staff, 10 admins, 5 managers
    DECLARE @Roles TABLE (id INT IDENTITY(1,1), role_name NVARCHAR(30), target_count INT);
    INSERT INTO @Roles VALUES
        (N'Student', 120),
        (N'Lecturer', 30),
        (N'Teaching Assistant', 20),
        (N'Facility Staff', 15),
        (N'Department Administrator', 10),
        (N'Facility Manager', 5);

    DECLARE @Departments TABLE (id INT IDENTITY(1,1), dept NVARCHAR(100));
    INSERT INTO @Departments VALUES
        (N'Computer Science'),(N'Electrical Engineering'),(N'Mathematics'),
        (N'Physics'),(N'School Office'),(N'Information Technology'),
        (N'Mechanical Engineering'),(N'Civil Engineering');

    DECLARE @dept_count INT = (SELECT COUNT(*) FROM @Departments);
    DECLARE @user_counter INT = 0;
    DECLARE @role_idx INT = 1;
    DECLARE @role_count INT = (SELECT COUNT(*) FROM @Roles);

    -- Get max existing user_id to avoid conflicts
    DECLARE @max_user_id INT = ISNULL((SELECT MAX(user_id) FROM Users), 0);

    WHILE @role_idx <= @role_count
    BEGIN
        DECLARE @curr_role NVARCHAR(30);
        DECLARE @curr_target INT;
        SELECT @curr_role = role_name, @curr_target = target_count
        FROM @Roles WHERE id = @role_idx;

        DECLARE @i INT = 0;
        WHILE @i < @curr_target
        BEGIN
            DECLARE @fn NVARCHAR(50), @ln NVARCHAR(50);
            SET @fn = (SELECT name FROM @FirstNames WHERE id = ((@user_counter * 7 + @seed) % @fn_count) + 1);
            SET @ln = (SELECT name FROM @LastNames WHERE id = ((@user_counter * 13 + @seed) % @ln_count) + 1);

            DECLARE @gen_email NVARCHAR(255) = LOWER(@fn) + '.' + LOWER(@ln) + CAST(@user_counter AS NVARCHAR(10)) + N'@university.edu';
            DECLARE @gen_phone NVARCHAR(20) = N'555-' + RIGHT('0000' + CAST(1000 + @user_counter AS NVARCHAR(10)), 4);
            DECLARE @gen_dept NVARCHAR(100);

            -- Staff and managers go to School Office; others distributed
            IF @curr_role IN (N'Facility Staff', N'Facility Manager')
                SET @gen_dept = N'School Office';
            ELSE
                SET @gen_dept = (SELECT dept FROM @Departments WHERE id = (@user_counter % @dept_count) + 1);

            -- 95% active, 3% suspended, 2% inactive
            DECLARE @gen_status NVARCHAR(15);
            DECLARE @status_rand INT = (@user_counter * 31 + @seed) % 100;
            IF @status_rand < 95 SET @gen_status = N'Active';
            ELSE IF @status_rand < 98 SET @gen_status = N'Suspended';
            ELSE SET @gen_status = N'Inactive';

            -- Skip if email already exists
            IF NOT EXISTS (SELECT 1 FROM Users WHERE email = @gen_email)
            BEGIN
                INSERT INTO Users (full_name, email, phone_number, role, department, account_status)
                VALUES (@fn + N' ' + @ln, @gen_email, @gen_phone, @curr_role, @gen_dept, @gen_status);
            END;

            SET @user_counter = @user_counter + 1;
            SET @i = @i + 1;
        END;

        SET @role_idx = @role_idx + 1;
    END;

    DECLARE @total_users INT = (SELECT COUNT(*) FROM Users);
    PRINT 'Users: ' + CAST(@total_users AS NVARCHAR(20));

    -- ====================================================================
    -- 2. GENERATE SPACES (~50) with FACILITIES
    -- ====================================================================
    PRINT 'Generating spaces and facilities...';

    DECLARE @SpaceTypes TABLE (
        id INT IDENTITY(1,1),
        type_name NVARCHAR(30),
        prefix NVARCHAR(5),
        min_cap INT,
        max_cap INT,
        target_count INT
    );
    INSERT INTO @SpaceTypes VALUES
        (N'Auditorium',          N'AUD',  100, 500, 4),
        (N'Classroom',           N'CR',    30, 100, 15),
        (N'Computer Laboratory', N'CL',    20,  60, 10),
        (N'Project Laboratory',  N'PL',    10,  30, 6),
        (N'Meeting Room',        N'MR',     5,  20, 10),
        (N'Student Workspace',   N'SW',    10,  50, 5);

    DECLARE @Buildings TABLE (id INT IDENTITY(1,1), bldg NVARCHAR(100));
    INSERT INTO @Buildings VALUES
        (N'Engineering Building'),(N'Science Building'),(N'IT Center'),
        (N'Main Building'),(N'Library Annex');
    DECLARE @bldg_count INT = (SELECT COUNT(*) FROM @Buildings);

    DECLARE @space_counter INT = 0;
    DECLARE @type_idx INT = 1;
    DECLARE @type_count INT = (SELECT COUNT(*) FROM @SpaceTypes);

    WHILE @type_idx <= @type_count
    BEGIN
        DECLARE @st_name NVARCHAR(30), @st_prefix NVARCHAR(5);
        DECLARE @st_min INT, @st_max INT, @st_target INT;

        SELECT @st_name = type_name, @st_prefix = prefix,
               @st_min = min_cap, @st_max = max_cap, @st_target = target_count
        FROM @SpaceTypes WHERE id = @type_idx;

        DECLARE @si INT = 0;
        WHILE @si < @st_target
        BEGIN
            DECLARE @sp_code NVARCHAR(20) = @st_prefix + N'-' + RIGHT('00' + CAST(@si + 1 AS NVARCHAR(3)), 2);
            DECLARE @sp_bldg NVARCHAR(100) = (SELECT bldg FROM @Buildings WHERE id = ((@space_counter) % @bldg_count) + 1);
            DECLARE @sp_floor INT = (@space_counter % 5) + 1;
            DECLARE @sp_room NVARCHAR(20) = CAST(@sp_floor AS NVARCHAR(2)) + RIGHT('00' + CAST(@space_counter + 1 AS NVARCHAR(3)), 2);
            DECLARE @sp_cap INT = @st_min + ((@space_counter * 17 + @seed) % (@st_max - @st_min + 1));
            -- ~20% of meeting rooms and student workspaces are auto-approve eligible
            DECLARE @sp_auto BIT = 0;
            IF @st_name IN (N'Meeting Room', N'Student Workspace') AND (@space_counter % 5 = 0)
                SET @sp_auto = 1;

            IF NOT EXISTS (
                SELECT 1 FROM Spaces
                WHERE space_code = @sp_code
                   OR (building = @sp_bldg AND floor = @sp_floor AND room_number = @sp_room)
            )
            BEGIN
                INSERT INTO Spaces (space_code, space_name, space_type, building, floor,
                                    room_number, capacity, current_status, usage_policy,
                                    auto_approve_eligible)
                VALUES (@sp_code,
                        @st_name + N' ' + @sp_code,
                        @st_name,
                        @sp_bldg,
                        @sp_floor,
                        @sp_room,
                        @sp_cap,
                        N'Available',
                        NULL,
                        @sp_auto);

                -- Add 3-6 facilities per space
                DECLARE @FacilityNames TABLE (fname NVARCHAR(100));
                DELETE FROM @FacilityNames;
                INSERT INTO @FacilityNames VALUES
                    (N'Projector'),(N'Whiteboard'),(N'Air Conditioner'),
                    (N'Computer'),(N'Microphone'),(N'Livestreaming Equipment');

                DECLARE @fac_count INT = 3 + ((@space_counter * 7 + @seed) % 4); -- 3 to 6
                DECLARE @fi INT = 0;
                WHILE @fi < @fac_count
                BEGIN
                    DECLARE @fac_name NVARCHAR(100);
                    SELECT TOP 1 @fac_name = fname
                    FROM @FacilityNames
                    ORDER BY NEWID();

                    DELETE TOP (1) FROM @FacilityNames WHERE fname = @fac_name;

                    IF @fac_name IS NOT NULL
                    BEGIN
                        INSERT INTO Facilities (space_code, facility_name, condition)
                        VALUES (@sp_code, @fac_name, N'Good');
                    END;

                    SET @fi = @fi + 1;
                END;
            END;

            SET @space_counter = @space_counter + 1;
            SET @si = @si + 1;
        END;

        SET @type_idx = @type_idx + 1;
    END;

    DECLARE @total_spaces INT = (SELECT COUNT(*) FROM Spaces);
    DECLARE @total_facilities INT = (SELECT COUNT(*) FROM Facilities);
    PRINT 'Spaces: ' + CAST(@total_spaces AS NVARCHAR(20));
    PRINT 'Facilities: ' + CAST(@total_facilities AS NVARCHAR(20));

    -- ====================================================================
    -- 3. GENERATE MAINTENANCE RECORDS (~500)
    -- ====================================================================
    PRINT 'Generating maintenance records...';

    DECLARE @maint_target INT = 500;
    DECLARE @mi INT = 0;

    -- Collect space codes and staff IDs
    DECLARE @SpaceCodes TABLE (id INT IDENTITY(1,1), code NVARCHAR(20));
    INSERT INTO @SpaceCodes (code) SELECT space_code FROM Spaces;
    DECLARE @sp_total INT = (SELECT COUNT(*) FROM @SpaceCodes);

    DECLARE @StaffIds TABLE (id INT IDENTITY(1,1), uid INT);
    INSERT INTO @StaffIds (uid)
    SELECT user_id FROM Users WHERE role IN (N'Facility Staff', N'Facility Manager') AND account_status = N'Active';
    DECLARE @staff_total INT = (SELECT COUNT(*) FROM @StaffIds);

    DECLARE @AllUserIds TABLE (id INT IDENTITY(1,1), uid INT);
    INSERT INTO @AllUserIds (uid) SELECT user_id FROM Users WHERE account_status = N'Active';
    DECLARE @all_user_total INT = (SELECT COUNT(*) FROM @AllUserIds);

    DECLARE @ProblemTypes TABLE (id INT IDENTITY(1,1), ptype NVARCHAR(30));
    INSERT INTO @ProblemTypes VALUES
        (N'Broken Projector'),(N'Air-Conditioning Failure'),(N'Damaged Furniture'),
        (N'Cleaning Issue'),(N'Network Problem'),(N'Other');

    -- Academic year date ranges (AY starts Aug, ends May)
    -- AY 2024: Aug 2024 - May 2025
    -- AY 2025: Aug 2025 - May 2026
    -- AY 2026: Aug 2026 - May 2027
    DECLARE @ay_start_1 DATE = '2024-08-01';
    DECLARE @ay_end_3   DATE = '2027-05-31';
    DECLARE @total_days INT = DATEDIFF(DAY, @ay_start_1, @ay_end_3);

    WHILE @mi < @maint_target
    BEGIN
        DECLARE @m_space NVARCHAR(20) = (SELECT code FROM @SpaceCodes WHERE id = (@mi % @sp_total) + 1);
        DECLARE @m_reporter INT = (SELECT uid FROM @AllUserIds WHERE id = ((@mi * 11 + @seed) % @all_user_total) + 1);
        DECLARE @m_staff INT = (SELECT uid FROM @StaffIds WHERE id = ((@mi * 7 + @seed) % @staff_total) + 1);
        DECLARE @m_ptype NVARCHAR(30) = (SELECT ptype FROM @ProblemTypes WHERE id = (@mi % 6) + 1);

        -- Random start date within the 3 academic years
        DECLARE @m_day_offset INT = ((@mi * 37 + @seed) % @total_days);
        DECLARE @m_start DATETIME2 = DATEADD(DAY, @m_day_offset, @ay_start_1);
        SET @m_start = DATEADD(HOUR, 8 + ((@mi * 3 + @seed) % 10), @m_start); -- 8:00-17:00

        -- Duration: 1-14 days
        DECLARE @m_duration INT = 1 + ((@mi * 13 + @seed) % 14);
        DECLARE @m_end DATETIME2 = DATEADD(DAY, @m_duration, @m_start);

        -- Status: 70% Completed, 15% In Progress, 10% Reported, 5% Cancelled
        DECLARE @m_status NVARCHAR(15);
        DECLARE @m_srand INT = ((@mi * 23 + @seed) % 100);
        IF @m_srand < 70 SET @m_status = N'Completed';
        ELSE IF @m_srand < 85 SET @m_status = N'In Progress';
        ELSE IF @m_srand < 95 SET @m_status = N'Reported';
        ELSE SET @m_status = N'Cancelled';

        -- Impact level: 60% Out-of-Service, 40% Advisory
        DECLARE @m_impact NVARCHAR(15);
        IF ((@mi * 19 + @seed) % 100) < 60
            SET @m_impact = N'Out-of-Service';
        ELSE
            SET @m_impact = N'Advisory';

        DECLARE @m_comp DATETIME2 = NULL;
        IF @m_status IN (N'Completed', N'Cancelled')
            SET @m_comp = @m_end;

        INSERT INTO MaintenanceRecords (
            space_code, reporter_id, assigned_staff_id, problem_description,
            problem_type, start_time, completion_time, status, result_note,
            impact_level
        )
        VALUES (
            @m_space, @m_reporter, @m_staff,
            N'Maintenance issue #' + CAST(@mi + 1 AS NVARCHAR(10)) + N': ' + @m_ptype + N' in ' + @m_space,
            @m_ptype, @m_start, @m_comp, @m_status,
            CASE WHEN @m_status = N'Completed' THEN N'Issue resolved successfully.'
                 WHEN @m_status = N'Cancelled' THEN N'Maintenance cancelled — issue resolved itself.'
                 ELSE NULL END,
            @m_impact
        );

        SET @mi = @mi + 1;
    END;

    DECLARE @total_maint INT = (SELECT COUNT(*) FROM MaintenanceRecords);
    PRINT 'MaintenanceRecords: ' + CAST(@total_maint AS NVARCHAR(20));

    -- ====================================================================
    -- 4. GENERATE MAINTENANCE IMPACT LOG (~50 escalations/downgrades)
    -- ====================================================================
    PRINT 'Generating maintenance impact log entries...';

    -- Select ~50 active/completed maintenance records for escalation history
    DECLARE @log_target INT = 50;
    DECLARE @li INT = 0;

    DECLARE @MaintIds TABLE (id INT IDENTITY(1,1), mid INT, curr_level NVARCHAR(15));
    INSERT INTO @MaintIds (mid, curr_level)
    SELECT TOP (@log_target) maintenance_id, impact_level
    FROM MaintenanceRecords
    ORDER BY maintenance_id;

    DECLARE @maint_id_count INT = (SELECT COUNT(*) FROM @MaintIds);

    WHILE @li < @maint_id_count
    BEGIN
        DECLARE @log_mid INT, @log_curr NVARCHAR(15);
        SELECT @log_mid = mid, @log_curr = curr_level FROM @MaintIds WHERE id = @li + 1;

        -- Opposite level for the log entry (showing a change happened)
        DECLARE @log_old NVARCHAR(15), @log_new NVARCHAR(15);
        IF @log_curr = N'Out-of-Service'
        BEGIN
            SET @log_old = N'Advisory';
            SET @log_new = N'Out-of-Service';  -- was escalated
        END
        ELSE
        BEGIN
            SET @log_old = N'Out-of-Service';
            SET @log_new = N'Advisory';  -- was downgraded
        END;

        DECLARE @log_staff INT = (SELECT uid FROM @StaffIds WHERE id = ((@li * 3 + @seed) % @staff_total) + 1);
        DECLARE @log_date DATETIME2;
        SELECT @log_date = DATEADD(HOUR, 2, start_time) FROM MaintenanceRecords WHERE maintenance_id = @log_mid;

        IF @log_date IS NOT NULL
        BEGIN
            INSERT INTO MaintenanceImpactLog (maintenance_id, old_level, new_level, changed_at, changed_by)
            VALUES (@log_mid, @log_old, @log_new, @log_date, @log_staff);
        END;

        SET @li = @li + 1;
    END;

    DECLARE @total_log INT = (SELECT COUNT(*) FROM MaintenanceImpactLog);
    PRINT 'MaintenanceImpactLog: ' + CAST(@total_log AS NVARCHAR(20));

    -- ====================================================================
    -- 5. GENERATE BOOKINGS (≥100,000)
    -- ====================================================================
    PRINT 'Generating bookings... (this may take several minutes)';

    DECLARE @BookingTypes TABLE (id INT IDENTITY(1,1), btype NVARCHAR(25));
    INSERT INTO @BookingTypes VALUES
        (N'Lecture'),(N'Examination'),(N'Seminar'),(N'Workshop'),
        (N'Meeting'),(N'Student Activity'),(N'Administrative Event');

    DECLARE @Purposes TABLE (id INT IDENTITY(1,1), purpose NVARCHAR(200));
    INSERT INTO @Purposes VALUES
        (N'Regular class session'),(N'Midterm examination'),
        (N'Final examination'),(N'Department seminar'),
        (N'Research workshop'),(N'Student club meeting'),
        (N'Faculty meeting'),(N'Guest lecture'),
        (N'Lab session'),(N'Project presentation'),
        (N'Thesis defense'),(N'Administrative briefing'),
        (N'Training session'),(N'Open house event'),
        (N'Study group session'),(N'Conference call');

    DECLARE @purpose_count INT = (SELECT COUNT(*) FROM @Purposes);

    -- Requester IDs (active users who can book)
    DECLARE @RequesterIds TABLE (id INT IDENTITY(1,1), uid INT);
    INSERT INTO @RequesterIds (uid)
    SELECT user_id FROM Users
    WHERE account_status = N'Active'
      AND role IN (N'Student', N'Lecturer', N'Teaching Assistant', N'Department Administrator');
    DECLARE @req_total INT = (SELECT COUNT(*) FROM @RequesterIds);

    -- Generate bookings in batches for performance
    DECLARE @batch_size INT = 5000;
    DECLARE @bookings_generated INT = 0;
    DECLARE @bi INT = 0;

    -- Use a staging table for batch insert
    CREATE TABLE #BookingStage (
        requester_id INT,
        space_code NVARCHAR(20),
        requested_start_time DATETIME2,
        requested_end_time DATETIME2,
        purpose_of_use NVARCHAR(MAX),
        expected_participants INT,
        booking_type NVARCHAR(25),
        status NVARCHAR(15),
        approver_id INT,
        decision_time DATETIME2,
        decision_note NVARCHAR(MAX),
        rejection_reason NVARCHAR(MAX),
        actual_start_time DATETIME2,
        check_in_person_id INT,
        initial_condition NVARCHAR(MAX),
        actual_end_time DATETIME2,
        final_condition NVARCHAR(MAX),
        usage_notes NVARCHAR(MAX)
    );

    WHILE @bookings_generated < @target_bookings
    BEGIN
        DELETE FROM #BookingStage;

        DECLARE @batch_end INT = @bi + @batch_size;
        IF @batch_end > @target_bookings SET @batch_end = @target_bookings;

        WHILE @bi < @batch_end
        BEGIN
            -- Pick a random requester
            DECLARE @b_req INT = (SELECT uid FROM @RequesterIds WHERE id = ((@bi * 7 + @seed) % @req_total) + 1);

            -- Pick a random space
            DECLARE @b_space NVARCHAR(20) = (SELECT code FROM @SpaceCodes WHERE id = ((@bi * 13 + @seed) % @sp_total) + 1);

            -- Random date within 3 academic years
            DECLARE @b_day_offset2 INT = ((@bi * 37 + @seed * 3) % @total_days);
            DECLARE @b_date DATE = DATEADD(DAY, @b_day_offset2, @ay_start_1);

            -- Skip weekends (Sat=7, Sun=1 in DATEPART with datefirst=7)
            DECLARE @dow INT = DATEPART(WEEKDAY, @b_date);
            IF @dow = 1 SET @b_date = DATEADD(DAY, 1, @b_date);  -- Sun → Mon
            IF @dow = 7 SET @b_date = DATEADD(DAY, 2, @b_date);  -- Sat → Mon

            -- Time slot: 8:00 - 20:00, in 1-hour increments
            DECLARE @b_hour INT = 8 + ((@bi * 11 + @seed) % 12);  -- 8 to 19
            DECLARE @b_duration INT = 1 + ((@bi * 5 + @seed) % 3); -- 1 to 3 hours

            DECLARE @b_start DATETIME2 = DATEADD(HOUR, @b_hour, CAST(@b_date AS DATETIME2));
            DECLARE @b_end DATETIME2 = DATEADD(HOUR, @b_duration, @b_start);

            -- Booking type
            DECLARE @b_type NVARCHAR(25) = (SELECT btype FROM @BookingTypes WHERE id = ((@bi * 3 + @seed) % 7) + 1);

            -- Purpose
            DECLARE @b_purpose NVARCHAR(200) = (SELECT purpose FROM @Purposes WHERE id = ((@bi * 9 + @seed) % @purpose_count) + 1);

            -- Expected participants (5-50 depending on space type)
            DECLARE @b_part INT = 5 + ((@bi * 17 + @seed) % 46);

            -- Status distribution: Completed 45%, Approved 15%, Cancelled 12%,
            --                      Rejected 10%, No-Show 8%, Checked In 5%, Pending 5%
            DECLARE @b_srand INT = ((@bi * 41 + @seed) % 100);
            DECLARE @b_status NVARCHAR(15);
            IF @b_srand < 45 SET @b_status = N'Completed';
            ELSE IF @b_srand < 60 SET @b_status = N'Approved';
            ELSE IF @b_srand < 72 SET @b_status = N'Cancelled';
            ELSE IF @b_srand < 82 SET @b_status = N'Rejected';
            ELSE IF @b_srand < 90 SET @b_status = N'No-Show';
            ELSE IF @b_srand < 95 SET @b_status = N'Checked In';
            ELSE SET @b_status = N'Pending';

            -- Approval details (for non-Pending bookings)
            DECLARE @b_approver INT = NULL;
            DECLARE @b_dec_time DATETIME2 = NULL;
            DECLARE @b_dec_note NVARCHAR(MAX) = NULL;
            DECLARE @b_rej_reason NVARCHAR(MAX) = NULL;

            IF @b_status NOT IN (N'Pending')
            BEGIN
                SET @b_approver = (SELECT uid FROM @StaffIds WHERE id = ((@bi * 9 + @seed) % @staff_total) + 1);
                SET @b_dec_time = DATEADD(HOUR, -24, @b_start);  -- Decided 1 day before
                SET @b_dec_note = N'Reviewed and processed.';

                IF @b_status = N'Rejected'
                    SET @b_rej_reason = N'Space not suitable for the requested activity.';
            END;

            -- Check-in/out details (for Checked In, Completed, No-Show)
            DECLARE @b_act_start DATETIME2 = NULL;
            DECLARE @b_checkin_by INT = NULL;
            DECLARE @b_init_cond NVARCHAR(MAX) = NULL;
            DECLARE @b_act_end DATETIME2 = NULL;
            DECLARE @b_final_cond NVARCHAR(MAX) = NULL;
            DECLARE @b_usage_notes NVARCHAR(MAX) = NULL;

            IF @b_status IN (N'Checked In', N'Completed')
            BEGIN
                SET @b_act_start = @b_start;
                SET @b_checkin_by = (SELECT uid FROM @StaffIds WHERE id = ((@bi * 5 + @seed) % @staff_total) + 1);
                SET @b_init_cond = N'Good condition.';
            END;

            IF @b_status = N'Completed'
            BEGIN
                SET @b_act_end = @b_end;
                SET @b_final_cond = N'Good condition. Room left clean.';
                SET @b_usage_notes = N'Session completed normally.';
            END;

            IF @b_status = N'No-Show'
            BEGIN
                SET @b_approver = (SELECT uid FROM @StaffIds WHERE id = ((@bi * 9 + @seed) % @staff_total) + 1);
                SET @b_dec_time = DATEADD(HOUR, -24, @b_start);
                SET @b_dec_note = N'Approved but requester did not show up.';
            END;

            INSERT INTO #BookingStage (
                requester_id, space_code, requested_start_time, requested_end_time,
                purpose_of_use, expected_participants, booking_type, status,
                approver_id, decision_time, decision_note, rejection_reason,
                actual_start_time, check_in_person_id, initial_condition,
                actual_end_time, final_condition, usage_notes
            )
            VALUES (
                @b_req, @b_space, @b_start, @b_end,
                @b_purpose, @b_part, @b_type, @b_status,
                @b_approver, @b_dec_time, @b_dec_note, @b_rej_reason,
                @b_act_start, @b_checkin_by, @b_init_cond,
                @b_act_end, @b_final_cond, @b_usage_notes
            );

            SET @bi = @bi + 1;
        END;

        -- Bulk insert from staging table
        INSERT INTO Bookings (
            requester_id, space_code, requested_start_time, requested_end_time,
            purpose_of_use, expected_participants, booking_type, status,
            approver_id, decision_time, decision_note, rejection_reason,
            actual_start_time, check_in_person_id, initial_condition,
            actual_end_time, final_condition, usage_notes
        )
        SELECT
            requester_id, space_code, requested_start_time, requested_end_time,
            purpose_of_use, expected_participants, booking_type, status,
            approver_id, decision_time, decision_note, rejection_reason,
            actual_start_time, check_in_person_id, initial_condition,
            actual_end_time, final_condition, usage_notes
        FROM #BookingStage;

        SET @bookings_generated = @bookings_generated + @@ROWCOUNT;

        IF @bookings_generated % 10000 = 0 OR @bookings_generated >= @target_bookings
            PRINT '  Bookings generated so far: ' + CAST(@bookings_generated AS NVARCHAR(20));
    END;

    DROP TABLE #BookingStage;

    DECLARE @total_bookings INT = (SELECT COUNT(*) FROM Bookings);
    PRINT 'Total Bookings: ' + CAST(@total_bookings AS NVARCHAR(20));

    -- ====================================================================
    -- 6. GENERATE ADVISORY ACKNOWLEDGEMENTS
    -- ====================================================================
    PRINT 'Generating advisory acknowledgements...';

    -- For bookings on spaces that had Advisory maintenance, create acknowledgements
    INSERT INTO BookingAdvisoryAcknowledgement (
        booking_id, maintenance_id, acknowledged_at, acknowledged_by
    )
    SELECT DISTINCT TOP 2000
        b.booking_id,
        m.maintenance_id,
        b.requested_start_time,  -- acknowledged at booking time
        b.requester_id
    FROM Bookings b
    INNER JOIN MaintenanceRecords m
        ON b.space_code = m.space_code
        AND m.impact_level = N'Advisory'
        AND m.status IN (N'Reported', N'In Progress', N'Completed')
        AND b.requested_start_time >= m.start_time
        AND b.requested_start_time < ISNULL(m.completion_time, '9999-12-31')
    WHERE b.status IN (N'Approved', N'Checked In', N'Completed')
      AND NOT EXISTS (
          SELECT 1 FROM BookingAdvisoryAcknowledgement a
          WHERE a.booking_id = b.booking_id AND a.maintenance_id = m.maintenance_id
      )
    ORDER BY b.booking_id;

    DECLARE @total_acks INT = (SELECT COUNT(*) FROM BookingAdvisoryAcknowledgement);
    PRINT 'BookingAdvisoryAcknowledgement: ' + CAST(@total_acks AS NVARCHAR(20));

    -- ====================================================================
    -- 7. RE-ENABLE TRIGGERS
    -- ====================================================================
    PRINT 'Re-enabling triggers...';
    ENABLE TRIGGER trg_Maintenance_SyncSpaceStatus ON MaintenanceRecords;
    --ENABLE TRIGGER trg_Booking_PreventOverlap ON Bookings;

    -- ====================================================================
    -- 8. UPDATE SPACE STATUSES based on active maintenance
    -- ====================================================================
    PRINT 'Updating space statuses based on active maintenance...';

    -- Set spaces with active Out-of-Service maintenance to Under Maintenance
    UPDATE Spaces
    SET current_status = N'Under Maintenance'
    WHERE space_code IN (
        SELECT DISTINCT space_code
        FROM MaintenanceRecords
        WHERE status IN (N'Reported', N'In Progress')
          AND impact_level = N'Out-of-Service'
    )
    AND current_status NOT IN (N'Temporarily Closed', N'Retired');

    -- ====================================================================
    -- 9. SUMMARY
    -- ====================================================================
    DECLARE @end_time DATETIME2 = SYSDATETIME();

    PRINT '';
    PRINT '=== Data Generation Complete ===';
    PRINT 'Duration: ' + CAST(DATEDIFF(SECOND, @start_time, @end_time) AS NVARCHAR(20)) + ' seconds';
    PRINT '';
    PRINT '--- Final Counts ---';

    SELECT 'Users' AS [Table], COUNT(*) AS [Count] FROM Users
    UNION ALL
    SELECT 'Spaces', COUNT(*) FROM Spaces
    UNION ALL
    SELECT 'Facilities', COUNT(*) FROM Facilities
    UNION ALL
    SELECT 'Bookings', COUNT(*) FROM Bookings
    UNION ALL
    SELECT 'MaintenanceRecords', COUNT(*) FROM MaintenanceRecords
    UNION ALL
    SELECT 'MaintenanceImpactLog', COUNT(*) FROM MaintenanceImpactLog
    UNION ALL
    SELECT 'BookingAdvisoryAcknowledgement', COUNT(*) FROM BookingAdvisoryAcknowledgement
    ORDER BY [Table];

    PRINT '';
    PRINT '--- Booking Status Distribution ---';
    SELECT status, COUNT(*) AS [Count],
           CAST(ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM Bookings), 1) AS DECIMAL(5,1)) AS [Percentage]
    FROM Bookings
    GROUP BY status
    ORDER BY COUNT(*) DESC;

    PRINT '';
    PRINT '--- Maintenance Impact Level Distribution ---';
    SELECT impact_level, COUNT(*) AS [Count],
           CAST(ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM MaintenanceRecords), 1) AS DECIMAL(5,1)) AS [Percentage]
    FROM MaintenanceRecords
    GROUP BY impact_level;

    PRINT '';
    PRINT '--- Bookings by Academic Year ---';
    SELECT
        CASE
            WHEN requested_start_time >= '2024-08-01' AND requested_start_time < '2025-08-01' THEN 'AY 2024-2025'
            WHEN requested_start_time >= '2025-08-01' AND requested_start_time < '2026-08-01' THEN 'AY 2025-2026'
            WHEN requested_start_time >= '2026-08-01' AND requested_start_time < '2027-08-01' THEN 'AY 2026-2027'
            ELSE 'Other'
        END AS academic_year,
        COUNT(*) AS booking_count
    FROM Bookings
    GROUP BY
        CASE
            WHEN requested_start_time >= '2024-08-01' AND requested_start_time < '2025-08-01' THEN 'AY 2024-2025'
            WHEN requested_start_time >= '2025-08-01' AND requested_start_time < '2026-08-01' THEN 'AY 2025-2026'
            WHEN requested_start_time >= '2026-08-01' AND requested_start_time < '2027-08-01' THEN 'AY 2026-2027'
            ELSE 'Other'
        END
    ORDER BY academic_year;

    PRINT '';
    PRINT '--- Spaces with Auto-Approve ---';
    SELECT space_code, space_name, space_type
    FROM Spaces
    WHERE auto_approve_eligible = 1;
END;
GO
