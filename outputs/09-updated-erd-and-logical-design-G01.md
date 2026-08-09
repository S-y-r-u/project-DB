# Updated ERD and Logical Design — Phase 2 — Group G01

## 1. Updated Entity-Relationship Diagram

The following ERD extends the Phase 1 design with Phase 2 changes. **New** entities and relationships are marked. **Modified** entities have updated attributes.

```mermaid
erDiagram
    USER {
        int user_id PK
        string full_name
        string email
        string phone_number
        string role
        string department
        string account_status
    }

    SPACE {
        string space_code PK
        string space_name
        string space_type
        string building
        int floor
        string room_number
        int capacity
        string current_status
        string usage_policy
        bit auto_approve_eligible "NEW Phase 2"
    }

    FACILITY {
        int facility_id PK
        string facility_name
        string condition
    }

    BOOKING {
        int booking_id PK
        datetime requested_start_time
        datetime requested_end_time
        string purpose_of_use
        int expected_participants
        string booking_type
        string status
        datetime decision_time
        string decision_note
        string rejection_reason
        datetime actual_start_time
        datetime actual_end_time
        string initial_condition
        string final_condition
        string usage_notes
    }

    MAINTENANCE {
        int maintenance_id PK
        string problem_description
        string problem_type
        datetime start_time
        datetime completion_time
        string status
        string result_note
        string impact_level "NEW Phase 2"
    }

    MAINTENANCE_IMPACT_LOG {
        int log_id PK
        string old_level
        string new_level
        datetime changed_at
    }

    BOOKING_ADVISORY_ACK {
        int acknowledgement_id PK
        datetime acknowledged_at
    }

    USER ||--o{ BOOKING : "submits"
    USER |o--o{ BOOKING : "approves"
    USER |o--o{ BOOKING : "checks in"
    USER ||--o{ MAINTENANCE : "reports"
    USER |o--o{ MAINTENANCE : "assigned"
    SPACE ||--o{ BOOKING : "books"
    SPACE ||--o{ FACILITY : "contains"
    SPACE ||--o{ MAINTENANCE : "undergoes"
    MAINTENANCE ||--o{ MAINTENANCE_IMPACT_LOG : "logs change"
    USER ||--o{ MAINTENANCE_IMPACT_LOG : "changed by"
    BOOKING ||--o{ BOOKING_ADVISORY_ACK : "acknowledges"
    MAINTENANCE ||--o{ BOOKING_ADVISORY_ACK : "acknowledged for"
    USER ||--o{ BOOKING_ADVISORY_ACK : "acknowledged by"
```

---

## 2. Change Summary from Phase 1 ERD

| Change Type | Entity | Details |
|---|---|---|
| MODIFIED | SPACE | Added `auto_approve_eligible` attribute |
| MODIFIED | MAINTENANCE | Added `impact_level` attribute |
| NEW | MAINTENANCE_IMPACT_LOG | Tracks escalation/downgrade of maintenance impact levels |
| NEW | BOOKING_ADVISORY_ACK | Junction table: booking acknowledges advisory maintenance |
| NEW relationship | MAINTENANCE → MAINTENANCE_IMPACT_LOG | 1:N — one maintenance record has many impact log entries |
| NEW relationship | USER → MAINTENANCE_IMPACT_LOG | 1:N — one user creates many impact log entries |
| NEW relationship | BOOKING → BOOKING_ADVISORY_ACK | 1:N — one booking has many acknowledgements |
| NEW relationship | MAINTENANCE → BOOKING_ADVISORY_ACK | 1:N — one maintenance record is acknowledged by many bookings |
| NEW relationship | USER → BOOKING_ADVISORY_ACK | 1:N — one user creates many acknowledgements |

---

## 3. Updated Entity Descriptions and Attributes

### 3.1 User (Unchanged)

| Attribute | Description | Type | Constraints |
|---|---|---|---|
| user_id | Unique system-generated identifier | Integer | PK |
| full_name | Full name of the user | String | Not null |
| email | University email address | String | Unique, not null |
| phone_number | Contact phone number | String | Optional |
| role | User's role in the system | String (enum) | Not null |
| department | Academic or administrative department | String | Not null |
| account_status | Whether the account is active, suspended, or inactive | String (enum) | Not null |

### 3.2 Space (MODIFIED)

| Attribute | Description | Type | Constraints | Phase 2 Change |
|---|---|---|---|---|
| space_code | Unique code for the space | String | PK | — |
| space_name | Human-readable name | String | Not null | — |
| space_type | Category of the space | String (enum) | Not null | — |
| building | Building where the space is located | String | Not null | — |
| floor | Floor number | Integer | Not null | — |
| room_number | Room number on the floor | String | Not null | — |
| capacity | Maximum number of people | Integer | Not null, > 0 | — |
| current_status | Operational status | String (enum) | Not null | — |
| usage_policy | Rules governing space use | Text | Optional | — |
| **auto_approve_eligible** | **Whether bookings can be auto-approved** | **BIT** | **Not null, DEFAULT 0** | **NEW** |

### 3.3 Facility (Unchanged)

| Attribute | Description | Type | Constraints |
|---|---|---|---|
| facility_id | Unique identifier | Integer | PK |
| facility_name | Name of the facility | String | Not null |
| condition | Current working condition | String | Optional |

### 3.4 Booking (Unchanged)

| Attribute | Description | Type | Constraints |
|---|---|---|---|
| booking_id | Unique identifier | Integer | PK |
| requested_start_time | Desired start date and time | DateTime | Not null |
| requested_end_time | Desired end date and time | DateTime | Not null |
| purpose_of_use | Description of the intended use | Text | Not null |
| expected_participants | Number of people expected | Integer | Not null, > 0 |
| booking_type | Category of the booking | String (enum) | Not null |
| status | Current state of the booking | String (enum) | Not null |
| decision_time | When the approval/rejection was made | DateTime | Optional |
| decision_note | Notes accompanying the decision | Text | Optional |
| rejection_reason | Reason if rejected | Text | Optional |
| actual_start_time | When the booking was checked in | DateTime | Optional |
| actual_end_time | When the booking was completed | DateTime | Optional |
| initial_condition | Space condition at check-in | Text | Optional |
| final_condition | Space condition at check-out | Text | Optional |
| usage_notes | Notes about the session | Text | Optional |

### 3.5 Maintenance (MODIFIED)

| Attribute | Description | Type | Constraints | Phase 2 Change |
|---|---|---|---|---|
| maintenance_id | Unique identifier | Integer | PK | — |
| problem_description | Description of the problem | Text | Not null | — |
| problem_type | Category of the problem | String (enum) | Not null | — |
| start_time | When maintenance began | DateTime | Optional | — |
| completion_time | When maintenance was completed | DateTime | Optional | — |
| status | Current state of the maintenance | String (enum) | Not null | — |
| result_note | Notes about the outcome | Text | Optional | — |
| **impact_level** | **Severity of the maintenance impact** | **String (enum)** | **Not null, DEFAULT 'Out-of-Service'** | **NEW** |

### 3.6 MaintenanceImpactLog (NEW)

Tracks changes to the `impact_level` of a maintenance record. Created when an escalation (Advisory → Out-of-Service) or downgrade (Out-of-Service → Advisory) occurs.

| Attribute | Description | Type | Constraints |
|---|---|---|---|
| log_id | Unique system-generated identifier | Integer | PK |
| maintenance_id | The maintenance record whose level changed | Integer | FK → Maintenance, Not null |
| old_level | Previous impact level | String (enum) | Not null |
| new_level | New impact level | String (enum) | Not null |
| changed_at | Timestamp of the change | DateTime | Not null, DEFAULT SYSDATETIME() |
| changed_by | Staff member who made the change | Integer | FK → User, Not null |

### 3.7 BookingAdvisoryAcknowledgement (NEW)

Junction table recording that a requester was informed of active advisory-level maintenance at booking time and acknowledged it.

| Attribute | Description | Type | Constraints |
|---|---|---|---|
| acknowledgement_id | Unique system-generated identifier | Integer | PK |
| booking_id | The booking made despite the advisory | Integer | FK → Booking, Not null |
| maintenance_id | The advisory maintenance the requester was informed about | Integer | FK → Maintenance, Not null |
| acknowledged_at | When the requester acknowledged | DateTime | Not null, DEFAULT SYSDATETIME() |
| acknowledged_by | The user who acknowledged | Integer | FK → User, Not null |

---

## 4. Updated Relationships, Cardinalities, and Participation Constraints

### 4.1 Phase 1 Relationships (Unchanged)

| Relationship | Left Entity | Left Card. | Right Entity | Right Card. | Description |
|---|---|---|---|---|---|
| submits | USER | `\|\|` (exactly one) | BOOKING | `o{` (zero or more) | One user can submit many bookings; a booking must have exactly one requester. |
| approves | USER | `\|o` (zero or one) | BOOKING | `o{` (zero or more) | One staff member may approve/reject many bookings; a booking may have at most one approver. |
| checks in | USER | `\|o` (zero or one) | BOOKING | `o{` (zero or more) | One staff member may check in many bookings; a booking may be checked in by at most one staff member. |
| reports | USER | `\|\|` (exactly one) | MAINTENANCE | `o{` (zero or more) | One user can report many maintenance issues; a maintenance record must have exactly one reporter. |
| assigned | USER | `\|o` (zero or one) | MAINTENANCE | `o{` (zero or more) | One staff member may be assigned to many maintenance records; a maintenance record may have at most one assignee. |
| books | SPACE | `\|\|` (exactly one) | BOOKING | `o{` (zero or more) | One space may have many bookings; a booking must be for exactly one space. |
| contains | SPACE | `\|\|` (exactly one) | FACILITY | `o{` (zero or more) | One space may contain many facilities; a facility must belong to exactly one space. |
| undergoes | SPACE | `\|\|` (exactly one) | MAINTENANCE | `o{` (zero or more) | One space may have many maintenance records; a maintenance record must be for exactly one space. |

### 4.2 Phase 2 New Relationships

| Relationship | Left Entity | Left Card. | Right Entity | Right Card. | Description |
|---|---|---|---|---|---|
| logs change | MAINTENANCE | `\|\|` (exactly one) | MAINTENANCE_IMPACT_LOG | `o{` (zero or more) | One maintenance record may have many impact log entries; each log entry belongs to exactly one maintenance record. |
| changed by | USER | `\|\|` (exactly one) | MAINTENANCE_IMPACT_LOG | `o{` (zero or more) | One user may create many impact log entries; each log entry has exactly one author. |
| acknowledges | BOOKING | `\|\|` (exactly one) | BOOKING_ADVISORY_ACK | `o{` (zero or more) | One booking may acknowledge many advisories; each acknowledgement belongs to exactly one booking. |
| acknowledged for | MAINTENANCE | `\|\|` (exactly one) | BOOKING_ADVISORY_ACK | `o{` (zero or more) | One maintenance record may be acknowledged by many bookings; each acknowledgement references exactly one maintenance record. |
| acknowledged by | USER | `\|\|` (exactly one) | BOOKING_ADVISORY_ACK | `o{` (zero or more) | One user may create many acknowledgements; each acknowledgement has exactly one acknowledging user. |

---

## 5. Updated Relational Schema

### 5.1 Users (Unchanged)

| Column | Domain | Constraints | Description |
|---|---|---|---|
| user_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier |
| full_name | NVARCHAR(100) | NOT NULL | Full name of the user |
| email | NVARCHAR(255) | NOT NULL, **UNIQUE** | University email address |
| phone_number | NVARCHAR(20) | NULL | Contact phone number |
| role | NVARCHAR(30) | NOT NULL, CHECK(role IN ('Student', 'Lecturer', 'Teaching Assistant', 'Facility Staff', 'Department Administrator', 'Facility Manager')) | User role |
| department | NVARCHAR(100) | NOT NULL | Academic or administrative department |
| account_status | NVARCHAR(15) | NOT NULL, CHECK(account_status IN ('Active', 'Suspended', 'Inactive')) | Account operational status |

**Candidate keys**: `user_id` (PK), `email` (UNIQUE)

---

### 5.2 Spaces (MODIFIED)

| Column | Domain | Constraints | Description | Phase 2 |
|---|---|---|---|---|
| space_code | NVARCHAR(20) | **PK**, NOT NULL | Unique space identifier | — |
| space_name | NVARCHAR(100) | NOT NULL | Human-readable name | — |
| space_type | NVARCHAR(30) | NOT NULL, CHECK(space_type IN ('Auditorium', 'Classroom', 'Computer Laboratory', 'Project Laboratory', 'Meeting Room', 'Student Workspace')) | Category | — |
| building | NVARCHAR(100) | NOT NULL | Building location | — |
| floor | INT | NOT NULL | Floor number | — |
| room_number | NVARCHAR(20) | NOT NULL | Room number on the floor | — |
| capacity | INT | NOT NULL, CHECK(capacity > 0) | Maximum occupancy | — |
| current_status | NVARCHAR(20) | NOT NULL, CHECK(current_status IN ('Available', 'In Use', 'Under Maintenance', 'Temporarily Closed', 'Retired')) | Operational status | — |
| usage_policy | NVARCHAR(MAX) | NULL | Rules governing space use | — |
| **auto_approve_eligible** | **BIT** | **NOT NULL, DEFAULT 0** | **Whether bookings can be auto-approved for this space** | **NEW** |

**Candidate keys**: `space_code` (PK), `(building, floor, room_number)` (UNIQUE)

---

### 5.3 Facilities (Unchanged)

| Column | Domain | Constraints | Description |
|---|---|---|---|
| facility_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier |
| space_code | NVARCHAR(20) | NOT NULL, **FK → Spaces(space_code)** | The space this facility belongs to |
| facility_name | NVARCHAR(100) | NOT NULL | Name (e.g., Projector, Whiteboard) |
| condition | NVARCHAR(100) | NULL | Current working condition |

**Candidate keys**: `facility_id` (PK)

**Referential integrity**: CASCADE delete on `space_code`.

---

### 5.4 Bookings (Unchanged)

| Column | Domain | Constraints | Description |
|---|---|---|---|
| booking_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier |
| requester_id | INT | NOT NULL, **FK → Users(user_id)** | User who submitted the request |
| space_code | NVARCHAR(20) | NOT NULL, **FK → Spaces(space_code)** | The requested space |
| requested_start_time | DATETIME2 | NOT NULL | Desired start date and time |
| requested_end_time | DATETIME2 | NOT NULL, CHECK(requested_end_time > requested_start_time) | Desired end date and time |
| purpose_of_use | NVARCHAR(MAX) | NOT NULL | Description of intended use |
| expected_participants | INT | NOT NULL, CHECK(expected_participants > 0) | Number of people expected |
| booking_type | NVARCHAR(25) | NOT NULL, CHECK(booking_type IN ('Lecture', 'Examination', 'Seminar', 'Workshop', 'Meeting', 'Student Activity', 'Administrative Event')) | Category of booking |
| status | NVARCHAR(15) | NOT NULL, CHECK(status IN ('Pending', 'Approved', 'Rejected', 'Cancelled', 'Checked In', 'Completed', 'No-Show')) | Current lifecycle state |
| approver_id | INT | NULL, **FK → Users(user_id)** | Staff who approved/rejected |
| decision_time | DATETIME2 | NULL | When the decision was made |
| decision_note | NVARCHAR(MAX) | NULL | Notes accompanying the decision |
| rejection_reason | NVARCHAR(MAX) | NULL | Reason if rejected |
| actual_start_time | DATETIME2 | NULL | Actual check-in time |
| check_in_person_id | INT | NULL, **FK → Users(user_id)** | Staff who performed check-in |
| initial_condition | NVARCHAR(MAX) | NULL | Space condition at check-in |
| actual_end_time | DATETIME2 | NULL | Actual completion time |
| final_condition | NVARCHAR(MAX) | NULL | Space condition at check-out |
| usage_notes | NVARCHAR(MAX) | NULL | Notes about the session |

**Candidate keys**: `booking_id` (PK)

**Referential integrity**:
- `requester_id` → Users: ON DELETE NO ACTION
- `space_code` → Spaces: ON DELETE NO ACTION, ON UPDATE CASCADE
- `approver_id` → Users: ON DELETE NO ACTION
- `check_in_person_id` → Users: ON DELETE NO ACTION

---

### 5.5 MaintenanceRecords (MODIFIED)

| Column | Domain | Constraints | Description | Phase 2 |
|---|---|---|---|---|
| maintenance_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier | — |
| space_code | NVARCHAR(20) | NOT NULL, **FK → Spaces(space_code)** | The space being maintained | — |
| reporter_id | INT | NOT NULL, **FK → Users(user_id)** | User who reported the problem | — |
| assigned_staff_id | INT | NULL, **FK → Users(user_id)** | Staff assigned to fix the issue | — |
| problem_description | NVARCHAR(MAX) | NOT NULL | Description of the problem | — |
| problem_type | NVARCHAR(30) | NOT NULL, CHECK(problem_type IN ('Broken Projector', 'Air-Conditioning Failure', 'Damaged Furniture', 'Cleaning Issue', 'Network Problem', 'Other')) | Category of the problem | — |
| start_time | DATETIME2 | NULL | When maintenance work began | — |
| completion_time | DATETIME2 | NULL | When maintenance was completed | — |
| status | NVARCHAR(15) | NOT NULL, CHECK(status IN ('Reported', 'In Progress', 'Completed', 'Cancelled')) | Current maintenance state | — |
| result_note | NVARCHAR(MAX) | NULL | Notes about the outcome | — |
| **impact_level** | **NVARCHAR(15)** | **NOT NULL, DEFAULT 'Out-of-Service', CHECK(impact_level IN ('Out-of-Service', 'Advisory'))** | **Severity of impact on space usability** | **NEW** |

**Candidate keys**: `maintenance_id` (PK)

**Referential integrity**:
- `space_code` → Spaces: ON DELETE NO ACTION, ON UPDATE CASCADE
- `reporter_id` → Users: ON DELETE NO ACTION
- `assigned_staff_id` → Users: ON DELETE SET NULL

---

### 5.6 MaintenanceImpactLog (NEW)

| Column | Domain | Constraints | Description |
|---|---|---|---|
| log_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier |
| maintenance_id | INT | NOT NULL, **FK → MaintenanceRecords(maintenance_id)** | The maintenance record whose level changed |
| old_level | NVARCHAR(15) | NOT NULL, CHECK(old_level IN ('Out-of-Service', 'Advisory')) | Previous impact level |
| new_level | NVARCHAR(15) | NOT NULL, CHECK(new_level IN ('Out-of-Service', 'Advisory')) | New impact level |
| changed_at | DATETIME2 | NOT NULL, DEFAULT SYSDATETIME() | Timestamp of the change |
| changed_by | INT | NOT NULL, **FK → Users(user_id)** | Staff member who made the change |

**Candidate keys**: `log_id` (PK)

**Referential integrity**:
- `maintenance_id` → MaintenanceRecords: ON DELETE CASCADE (log entries are meaningless without the parent record)
- `changed_by` → Users: ON DELETE NO ACTION (preserve audit trail)

**Business rule**: `old_level <> new_level` — a log entry is only created when the impact level actually changes.

---

### 5.7 BookingAdvisoryAcknowledgement (NEW)

| Column | Domain | Constraints | Description |
|---|---|---|---|
| acknowledgement_id | INT | **PK**, NOT NULL, IDENTITY(1,1) | System-generated unique identifier |
| booking_id | INT | NOT NULL, **FK → Bookings(booking_id)** | The booking made despite the advisory |
| maintenance_id | INT | NOT NULL, **FK → MaintenanceRecords(maintenance_id)** | The advisory maintenance the requester was informed about |
| acknowledged_at | DATETIME2 | NOT NULL, DEFAULT SYSDATETIME() | When the requester acknowledged the advisory |
| acknowledged_by | INT | NOT NULL, **FK → Users(user_id)** | The user who acknowledged (typically the requester) |

**Candidate keys**: `acknowledgement_id` (PK)

**Alternate key**: `(booking_id, maintenance_id)` — UNIQUE — a booking should only acknowledge a specific advisory once.

**Referential integrity**:
- `booking_id` → Bookings: ON DELETE CASCADE (if a booking is removed, its acknowledgements are meaningless)
- `maintenance_id` → MaintenanceRecords: ON DELETE NO ACTION (preserve acknowledgement records even if referenced from elsewhere)
- `acknowledged_by` → Users: ON DELETE NO ACTION (preserve audit trail)

---

## 6. Updated Foreign Key Summary

### 6.1 Phase 1 Foreign Keys (Unchanged)

| FK Column | Parent Table | Parent Column | Nullable | Delete Rule | Update Rule |
|---|---|---|---|---|---|
| Facilities.space_code | Spaces | space_code | NO | CASCADE | CASCADE |
| Bookings.requester_id | Users | user_id | NO | NO ACTION | NO ACTION |
| Bookings.space_code | Spaces | space_code | NO | NO ACTION | CASCADE |
| Bookings.approver_id | Users | user_id | YES | NO ACTION | NO ACTION |
| Bookings.check_in_person_id | Users | user_id | YES | NO ACTION | NO ACTION |
| MaintenanceRecords.space_code | Spaces | space_code | NO | NO ACTION | CASCADE |
| MaintenanceRecords.reporter_id | Users | user_id | NO | NO ACTION | NO ACTION |
| MaintenanceRecords.assigned_staff_id | Users | user_id | YES | SET NULL | NO ACTION |

### 6.2 Phase 2 New Foreign Keys

| FK Column | Parent Table | Parent Column | Nullable | Delete Rule | Update Rule |
|---|---|---|---|---|---|
| MaintenanceImpactLog.maintenance_id | MaintenanceRecords | maintenance_id | NO | CASCADE | NO ACTION |
| MaintenanceImpactLog.changed_by | Users | user_id | NO | NO ACTION | NO ACTION |
| BookingAdvisoryAcknowledgement.booking_id | Bookings | booking_id | NO | CASCADE | NO ACTION |
| BookingAdvisoryAcknowledgement.maintenance_id | MaintenanceRecords | maintenance_id | NO | NO ACTION | NO ACTION |
| BookingAdvisoryAcknowledgement.acknowledged_by | Users | user_id | NO | NO ACTION | NO ACTION |

---

## 7. Updated Candidate Keys Summary

| Relation | Primary Key | Alternate Key | Phase 2 |
|---|---|---|---|
| Users | user_id | email | — |
| Spaces | space_code | (building, floor, room_number) | — |
| Facilities | facility_id | — | — |
| Bookings | booking_id | — | — |
| MaintenanceRecords | maintenance_id | — | — |
| **MaintenanceImpactLog** | **log_id** | **—** | **NEW** |
| **BookingAdvisoryAcknowledgement** | **acknowledgement_id** | **(booking_id, maintenance_id)** | **NEW** |

---

## 8. Updated Constraint Checklist

| Constraint Type | Phase 1 Count | Phase 2 Count | Phase 2 Additions |
|---|---|---|---|
| Primary keys | 5 | 7 | MaintenanceImpactLog.log_id, BookingAdvisoryAcknowledgement.acknowledgement_id |
| Foreign keys | 8 | 13 | +5 new FKs (see §6.2) |
| UNIQUE | 2 | 3 | BookingAdvisoryAcknowledgement.(booking_id, maintenance_id) |
| CHECK (enum) | 8 | 11 | impact_level, old_level, new_level |
| CHECK (range) | 3 | 3 | No change |
| CHECK (conditional) | 3 | 3 | No change |
| Defaults | 0 | 4 | impact_level DEFAULT, auto_approve_eligible DEFAULT, changed_at DEFAULT, acknowledged_at DEFAULT |

---

## 9. Updated Business Rule Enforcement

### 9.1 Phase 1 Rules (Updated where applicable)

| BR | Rule | Enforcement | Phase 2 Change |
|---|---|---|---|
| 1 | Unique user identity | PK (user_id) + UNIQUE (email) | — |
| 2 | Space status prevents booking | CHECK on current_status; trigger syncs with MaintenanceRecord | **Modified**: Only `Out-of-Service` maintenance sets status to `Under Maintenance` |
| 3 | No overlapping approved bookings | Trigger + stored procedures with concurrency control | **Enhanced**: SERIALIZABLE isolation in stored procedures |
| 4 | Booking status lifecycle | App logic | — |
| 5 | Approval recording | Columns present; conditional CHECK | — |
| 6 | Check-in/check-out recording | Columns present | — |
| 7 | Maintenance blocks + auto-revert | Trigger on MaintenanceRecord changes | **Modified**: Trigger considers `impact_level` |
| 8 | Historical retention | ON DELETE NO ACTION on history-critical FKs | — |
| 9 | Role-based actions | App logic | — |
| 10 | Suspended/inactive cannot book | App logic | — |

### 9.2 Phase 2 New Rules

| BR | Rule | Enforcement |
|---|---|---|
| 11 | Advisory acknowledgement required | Stored procedure creates BookingAdvisoryAcknowledgement rows when booking a space with active Advisory maintenance |
| 12 | Escalation/downgrade tracking | Stored procedure or trigger inserts MaintenanceImpactLog row on impact_level change |
| 13 | Affected booking identification on escalation | Query against Bookings + MaintenanceRecords for overlapping approved bookings when impact_level changes to Out-of-Service |
| 14 | Auto-approval for eligible spaces | Stored procedure checks Spaces.auto_approve_eligible and approves instantly if eligible |
| 15 | Concurrency control | SERIALIZABLE transaction isolation level in booking stored procedures |

---

## 10. Normalization Verification

### 10.1 Functional Dependencies

#### Users
- user_id → full_name, email, phone_number, role, department, account_status
- email → user_id, full_name, phone_number, role, department, account_status

#### Spaces
- space_code → space_name, space_type, building, floor, room_number, capacity, current_status, usage_policy, auto_approve_eligible
- (building, floor, room_number) → space_code, space_name, space_type, capacity, current_status, usage_policy, auto_approve_eligible

#### Facilities
- facility_id → space_code, facility_name, condition

#### Bookings
- booking_id → requester_id, space_code, requested_start_time, requested_end_time, purpose_of_use, expected_participants, booking_type, status, approver_id, decision_time, decision_note, rejection_reason, actual_start_time, check_in_person_id, initial_condition, actual_end_time, final_condition, usage_notes

#### MaintenanceRecords
- maintenance_id → space_code, reporter_id, assigned_staff_id, problem_description, problem_type, start_time, completion_time, status, result_note, impact_level

#### MaintenanceImpactLog
- log_id → maintenance_id, old_level, new_level, changed_at, changed_by

#### BookingAdvisoryAcknowledgement
- acknowledgement_id → booking_id, maintenance_id, acknowledged_at, acknowledged_by
- (booking_id, maintenance_id) → acknowledgement_id, acknowledged_at, acknowledged_by

### 10.2 Normal Form Verification

| Relation | 1NF | 2NF | 3NF | BCNF | Notes |
|---|---|---|---|---|---|
| Users | ✓ | ✓ | ✓ | ✓ | All non-key attributes depend solely on PK |
| Spaces | ✓ | ✓ | ✓ | ✓ | auto_approve_eligible depends solely on space_code |
| Facilities | ✓ | ✓ | ✓ | ✓ | All non-key attributes depend solely on PK |
| Bookings | ✓ | ✓ | ✓ | ✓ | All non-key attributes depend solely on PK |
| MaintenanceRecords | ✓ | ✓ | ✓ | ✓ | impact_level depends solely on maintenance_id |
| MaintenanceImpactLog | ✓ | ✓ | ✓ | ✓ | All non-key attributes depend solely on log_id |
| BookingAdvisoryAcknowledgement | ✓ | ✓ | ✓ | ✓ | All non-key attributes depend solely on acknowledgement_id |

**Verdict**: All relations satisfy BCNF. The new Phase 2 attributes (`impact_level`, `auto_approve_eligible`) depend solely on their respective table's primary key. The new tables (`MaintenanceImpactLog`, `BookingAdvisoryAcknowledgement`) have single-column surrogate PKs with no partial or transitive dependencies.

---

## 11. Traceability: ERD to Relational Schema

### 11.1 Phase 1 Entities (Unchanged)

| ERD Entity | Relation | FK Added | Relationship |
|---|---|---|---|
| USER | Users | — | — |
| SPACE | Spaces | — | — |
| FACILITY | Facilities | space_code → Spaces | contains |
| BOOKING | Bookings | requester_id → Users | submits |
| BOOKING | Bookings | space_code → Spaces | books |
| BOOKING | Bookings | approver_id → Users | approves |
| BOOKING | Bookings | check_in_person_id → Users | checks in |
| MAINTENANCE | MaintenanceRecords | space_code → Spaces | undergoes |
| MAINTENANCE | MaintenanceRecords | reporter_id → Users | reports |
| MAINTENANCE | MaintenanceRecords | assigned_staff_id → Users | assigned |

### 11.2 Phase 2 Additions

| ERD Entity | Relation | FK Added | Relationship |
|---|---|---|---|
| MAINTENANCE_IMPACT_LOG | MaintenanceImpactLog | maintenance_id → MaintenanceRecords | logs change |
| MAINTENANCE_IMPACT_LOG | MaintenanceImpactLog | changed_by → Users | changed by |
| BOOKING_ADVISORY_ACK | BookingAdvisoryAcknowledgement | booking_id → Bookings | acknowledges |
| BOOKING_ADVISORY_ACK | BookingAdvisoryAcknowledgement | maintenance_id → MaintenanceRecords | acknowledged for |
| BOOKING_ADVISORY_ACK | BookingAdvisoryAcknowledgement | acknowledged_by → Users | acknowledged by |

---

## 12. Traceability: Requirement → Entity → Column

| Phase 2 Requirement | Entity | Column(s) / Object |
|---|---|---|
| §1.1 Impact levels | MaintenanceRecords | impact_level |
| §1.1 Escalation tracking | MaintenanceImpactLog | log_id, maintenance_id, old_level, new_level, changed_at, changed_by |
| §1.1 Advisory acknowledgement | BookingAdvisoryAcknowledgement | acknowledgement_id, booking_id, maintenance_id, acknowledged_at, acknowledged_by |
| §1.2 Auto-approval | Spaces | auto_approve_eligible |
| §1.2 Concurrency | — | Stored procedures (sp_CreateBooking, sp_ApproveBooking) |
| §1.3 Reporting | — | Analytical queries (output 16) |
