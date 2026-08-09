# Requirement Change Analysis — Phase 2 — Group G01

## 1. Summary of Changes

Phase 2 introduces three categories of changes to the Phase 1 system:

| # | Change Category | Source Section | Impact Level |
|---|---|---|---|
| C1 | Maintenance impact levels (Out-of-Service vs. Advisory) | §1.1 | High — modifies core booking-blocking logic |
| C2 | Concurrent booking and approval with conflict prevention | §1.2 | High — requires new concurrency controls |
| C3 | New analytical reporting queries | §1.3 | Medium — requires new queries and indexes |

---

## 2. Change C1: Maintenance Impact Levels

### 2.1 Phase 1 Behavior

In Phase 1, **any** space with an active maintenance record (status = `Reported` or `In Progress`) was blocked from booking entirely. The trigger `trg_Maintenance_SyncSpaceStatus` set `Spaces.current_status` to `Under Maintenance`, and the booking logic rejected requests for non-available spaces.

### 2.2 Phase 2 Requirement

Phase 2 introduces two impact levels for maintenance:

| Impact Level | Meaning | Booking Behavior |
|---|---|---|
| **Out-of-Service** | Space is unusable (e.g., electrical repair, floor replacement) | Bookings **blocked** for overlapping periods — same as Phase 1 |
| **Advisory** | Space is usable but partially affected (e.g., broken projector, one faulty AC) | Bookings **allowed**, but the requester must be **notified** of active advisories and their **acknowledgement** must be recorded |

### 2.3 Affected Entities

| Entity | Change | Details |
|---|---|---|
| **MaintenanceRecords** | MODIFY | Add `impact_level` column — `NVARCHAR(15)`, CHECK IN (`'Out-of-Service'`, `'Advisory'`), NOT NULL |
| **Spaces** | MODIFY | Add `auto_approve_eligible` column — `BIT`, NOT NULL, DEFAULT 0 (per §1.2) |
| **MaintenanceImpactLog** (NEW) | CREATE | Tracks escalation/downgrade history for maintenance impact levels |
| **BookingAdvisoryAcknowledgement** (NEW) | CREATE | Junction table recording that a requester was informed of an advisory at booking time |

### 2.4 New Entity: MaintenanceImpactLog

Tracks changes to the `impact_level` of a maintenance record (escalation: Advisory → Out-of-Service, or downgrade: Out-of-Service → Advisory).

| Column | Domain | Constraints | Description |
|---|---|---|---|
| log_id | INT | PK, IDENTITY | System-generated unique identifier |
| maintenance_id | INT | FK → MaintenanceRecords(maintenance_id), NOT NULL | The maintenance record whose impact level changed |
| old_level | NVARCHAR(15) | NOT NULL, CHECK IN ('Out-of-Service', 'Advisory') | Previous impact level |
| new_level | NVARCHAR(15) | NOT NULL, CHECK IN ('Out-of-Service', 'Advisory') | New impact level |
| changed_at | DATETIME2 | NOT NULL, DEFAULT SYSDATETIME() | Timestamp of the change |
| changed_by | INT | FK → Users(user_id), NOT NULL | Staff member who made the change |

**Rationale**: The requirement states that when an advisory is escalated to out-of-service, the system must support finding affected bookings. A log table provides an audit trail of all impact level changes, enabling traceability and reporting.

### 2.5 New Entity: BookingAdvisoryAcknowledgement

Records that a requester was notified of active advisory-level maintenance at the time of booking and acknowledged it.

| Column | Domain | Constraints | Description |
|---|---|---|---|
| acknowledgement_id | INT | PK, IDENTITY | System-generated unique identifier |
| booking_id | INT | FK → Bookings(booking_id), NOT NULL | The booking that was made despite the advisory |
| maintenance_id | INT | FK → MaintenanceRecords(maintenance_id), NOT NULL | The advisory maintenance the requester was informed about |
| acknowledged_at | DATETIME2 | NOT NULL, DEFAULT SYSDATETIME() | When the requester acknowledged the advisory |
| acknowledged_by | INT | FK → Users(user_id), NOT NULL | The user who acknowledged (typically the requester) |

**Relationship**: Many-to-Many between Bookings and MaintenanceRecords (one booking may acknowledge multiple advisories; one advisory may be acknowledged by multiple bookings).

### 2.6 Affected Relationships

| Relationship | Type | Left Entity | Right Entity | Cardinality | Description |
|---|---|---|---|---|---|
| logs_change_for | NEW | MaintenanceImpactLog | MaintenanceRecords | N:1 | Many log entries can exist per maintenance record |
| changed_by | NEW | MaintenanceImpactLog | Users | N:1 | Each log entry records who made the change |
| acknowledges (via junction) | NEW | Bookings | MaintenanceRecords | M:N | A booking acknowledges zero or more advisories; an advisory may be acknowledged by zero or more bookings |
| acknowledged_by | NEW | BookingAdvisoryAcknowledgement | Users | N:1 | Each acknowledgement records who acknowledged |

### 2.7 Affected Business Rules

| BR | Phase 1 Rule | Phase 2 Change |
|---|---|---|
| BR2 | Any active maintenance blocks booking | **Modified**: Only `Out-of-Service` maintenance blocks booking. `Advisory` maintenance allows booking with acknowledgement. |
| BR7 | Maintenance auto-sets Space status to "Under Maintenance" | **Modified**: Trigger `trg_Maintenance_SyncSpaceStatus` must check `impact_level`. Only `Out-of-Service` maintenance sets status to "Under Maintenance". `Advisory` maintenance does NOT change space status to "Under Maintenance". |
| BR11 (NEW) | — | Advisory acknowledgement required: when a booking is created for a space with active `Advisory` maintenance, the system must record an acknowledgement for each active advisory. |
| BR12 (NEW) | — | Escalation impact tracking: when `impact_level` changes on a maintenance record, the change must be logged in `MaintenanceImpactLog`. |
| BR13 (NEW) | — | Affected booking identification: when an advisory is escalated to out-of-service, the system must support finding all approved bookings that overlap the maintenance period. |

### 2.8 Impact on Existing Schema

| Object | Type | Impact |
|---|---|---|
| `MaintenanceRecords` table | ALTER TABLE | Add `impact_level` column with CHECK constraint |
| `Spaces` table | ALTER TABLE | Add `auto_approve_eligible` column |
| `trg_Maintenance_SyncSpaceStatus` trigger | DROP + CREATE | Must check `impact_level` before setting space status |
| `trg_Booking_PreventOverlap` trigger | No change | Overlap prevention logic remains the same |
| Existing sample data | UPDATE | Set default `impact_level` for existing maintenance records |

---

## 3. Change C2: Concurrent Booking and Approval

### 3.1 Phase 1 Behavior

Phase 1 uses a trigger (`trg_Booking_PreventOverlap`) to prevent overlapping approved bookings. However, this trigger operates within the default isolation level (`READ COMMITTED`), which is vulnerable to race conditions when multiple transactions check availability and insert/approve bookings simultaneously.

### 3.2 Phase 2 Requirement

The system must ensure that **two approved bookings cannot use the same space during overlapping time periods**, regardless of:
- Whether bookings are created through **instant booking** (auto-approval) or **staff approval**.
- Whether multiple users or staff members perform booking and approval operations **simultaneously**.

### 3.3 Identified Concurrency Conflicts

#### Conflict 1: Double-Booking via Concurrent Approval (Lost Update / Write Skew)

| Aspect | Details |
|---|---|
| **Scenario** | Staff A approves Booking X for Room CS-101 (10:00–12:00). At the same time, Staff B approves Booking Y for Room CS-101 (11:00–13:00). Both check for overlaps *before* either commits. Both find no conflict. Both approve. Result: two overlapping approved bookings. |
| **Root Cause** | Under `READ COMMITTED`, each transaction reads the current state (no approved overlap exists) and commits independently. The trigger fires within each transaction but cannot see the uncommitted changes of the other transaction. |
| **Phase 1 Vulnerability** | The trigger `trg_Booking_PreventOverlap` fires after INSERT/UPDATE, but under `READ COMMITTED`, concurrent transactions do not see each other's uncommitted rows, so both may pass the overlap check. |

#### Conflict 2: Concurrent Auto-Approval Race (Insert Skew)

| Aspect | Details |
|---|---|
| **Scenario** | Two users simultaneously submit bookings for the same space and overlapping time. If the space has `auto_approve_eligible = 1`, both bookings are instantly approved. Both insert operations check for conflicts, find none, and insert with status `Approved`. |
| **Root Cause** | Same as Conflict 1 — `READ COMMITTED` isolation does not prevent phantom reads of not-yet-committed rows. |

#### Conflict 3: Approval During Maintenance Escalation

| Aspect | Details |
|---|---|
| **Scenario** | A staff member escalates a maintenance record from `Advisory` to `Out-of-Service` while another staff member is simultaneously approving a booking for the same space during the maintenance period. The approval transaction reads the maintenance level as `Advisory` (allowed) before the escalation commits. |
| **Root Cause** | Without proper locking, the maintenance escalation and booking approval can interleave. |

### 3.4 Proposed Solution

| Component | Approach |
|---|---|
| **Isolation Level** | `SERIALIZABLE` within booking stored procedures (`sp_CreateBooking`, `sp_ApproveBooking`) |
| **Transaction Boundaries** | Atomic transaction encapsulation with structured exception handling (`TRY/CATCH`) |
| **Implementation** | Stored procedures for booking creation and approval that execute under `SERIALIZABLE` isolation to evaluate availability, prevent phantom reads, and serialize overlapping booking commits |

### 3.5 Affected Entities

| Entity | Change | Details |
|---|---|---|
| **Spaces** | MODIFY | Add `auto_approve_eligible` BIT column — determines if a space supports instant booking |

### 3.6 New Schema Objects Required

| Object | Type | Purpose |
|---|---|---|
| `sp_CreateBooking` | Stored Procedure | Create a booking with concurrency control; auto-approve if eligible |
| `sp_ApproveBooking` | Stored Procedure | Approve a pending booking with concurrency control |

---

## 4. Change C3: New Analytical Reporting

### 4.1 Required Reports

| # | Report | Source | Affected Tables |
|---|---|---|---|
| R1 | Total approved booking hours per space per semester | §1.3 | Bookings, Spaces |
| R2 | Number of approved bookings by weekday and hour per semester | §1.3 | Bookings |
| R3 | Available spaces by capacity and facility list within a time period | §1.3 | Spaces, Facilities, Bookings, MaintenanceRecords |
| R4 | Affected bookings when maintenance escalated to out-of-service | §1.3 | Bookings, MaintenanceRecords, MaintenanceImpactLog |

### 4.2 Index Tuning Targets

The following queries must be tuned with indexes, comparing execution plans before and after:

| # | Query | Rationale |
|---|---|---|
| I1 | Booking conflict check | Core operational query — used in every booking creation/approval |
| I2 | Room finder (available spaces by capacity and facility) | Core operational query — used frequently by all users |
| I3 | Total approved booking hours per space per semester | Analytical query — scanning large booking datasets |
| I4 | Booking count by weekday and hour per semester | Analytical query — aggregation over large datasets |

### 4.3 Impact on Existing Schema

No structural changes required for reporting queries. Indexes will be added after sample data generation to demonstrate performance differences.

---

## 5. Normalization Validation (Phase 2 Addition)

The Phase 2 requirement (§2) also requires:

> Normalization Validation: Identify the functional dependencies of the database and ensure that all relations satisfy at least Third Normal Form (3NF).

This will be validated after the schema migration in Step 4.

---

## 6. Complete Change Impact Summary

### 6.1 Modified Tables

| Table | Modification | Column(s) Added |
|---|---|---|
| MaintenanceRecords | ALTER TABLE ADD | `impact_level NVARCHAR(15) NOT NULL DEFAULT 'Out-of-Service'` |
| Spaces | ALTER TABLE ADD | `auto_approve_eligible BIT NOT NULL DEFAULT 0` |

### 6.2 New Tables

| Table | Purpose | Key Columns |
|---|---|---|
| MaintenanceImpactLog | Audit trail for impact level changes | log_id (PK), maintenance_id (FK), old_level, new_level, changed_at, changed_by (FK) |
| BookingAdvisoryAcknowledgement | Junction: booking acknowledges advisory | acknowledgement_id (PK), booking_id (FK), maintenance_id (FK), acknowledged_at, acknowledged_by (FK) |

### 6.3 Modified Triggers

| Trigger | Change |
|---|---|
| `trg_Maintenance_SyncSpaceStatus` | Must check `impact_level`. Only `Out-of-Service` sets status to `Under Maintenance`. Advisory-only spaces remain `Available`. |

### 6.4 New Stored Procedures

| Procedure | Purpose |
|---|---|
| `sp_CreateBooking` | Create booking with SERIALIZABLE isolation for concurrency control |
| `sp_ApproveBooking` | Approve booking with SERIALIZABLE isolation for concurrency control |

### 6.5 New Indexes (to be designed in Step 7)

Indexes for analytical queries will be designed after data generation.

---

## 7. Traceability Matrix

| Phase 2 Requirement | → Entity/Object | → Output File |
|---|---|---|
| §1.1 Maintenance impact levels | MaintenanceRecords.impact_level | 09, 10 |
| §1.1 Escalation tracking | MaintenanceImpactLog (new table) | 09, 10 |
| §1.1 Advisory acknowledgement | BookingAdvisoryAcknowledgement (new table) | 09, 10 |
| §1.1 Modified trigger logic | trg_Maintenance_SyncSpaceStatus (modified) | 10 |
| §1.2 Auto-approval | Spaces.auto_approve_eligible | 09, 10 |
| §1.2 Concurrency control | sp_CreateBooking, sp_ApproveBooking | 11, 12 |
| §1.3 Report: booking hours | Query R1 | 16 |
| §1.3 Report: bookings by weekday/hour | Query R2 | 16 |
| §1.3 Report: available spaces | Query R3 | 16 |
| §1.3 Report: affected bookings on escalation | Query R4 | 16 |
| §2 Normalization validation | All tables | 09 |

---

## 8. Assumptions

| # | Assumption |
|---|---|
| A8 | When `impact_level` is not specified during maintenance creation, it defaults to `Out-of-Service` (preserving Phase 1 behavior where all maintenance blocks booking). |
| A9 | The `changed_by` FK in MaintenanceImpactLog always references a staff user (Facility Staff or Facility Manager). Enforcement is at the application level. |
| A10 | A booking's advisory acknowledgements are created at the time the booking is submitted/approved. Acknowledgements are not retroactively added if new advisories appear after booking. |
| A11 | Auto-approval (`auto_approve_eligible`) is a per-space setting managed by the Facility Manager. It does not vary by booking type or user role. |
| A12 | Existing Phase 1 maintenance records will be assigned `impact_level = 'Out-of-Service'` as the default, preserving backward compatibility. |
| A13 | Concurrency control is applied via stored procedures. Direct INSERT/UPDATE on the Bookings table bypasses the concurrency controls — application code must use the stored procedures. |

---

## 9. Open Questions

| # | Question | Suggested Resolution |
|---|---|---|
| Q9 | Should the system automatically cancel affected bookings when an advisory is escalated to out-of-service, or only identify them for staff follow-up? | Per the requirement ("must be identified so that staff can contact the requesters"), the system identifies but does **not** auto-cancel. Staff must handle each case manually. |
| Q10 | Can a maintenance record's `impact_level` be downgraded from `Out-of-Service` to `Advisory`? | Yes — the requirement states "escalated (advisory → out-of-service) or downgraded." Both directions are supported. |
| Q11 | For auto-approved bookings, who is recorded as the `acknowledged_by` user in `BookingAdvisoryAcknowledgement`? | The requester themselves, since they acknowledge the advisory at submission time. |
| Q12 | Should the trigger revert space status to `Available` when the only remaining active maintenance records are all `Advisory`-level? | Yes — only `Out-of-Service` maintenance should cause `Under Maintenance` status. If all remaining active records are `Advisory`, the space should be `Available`. |
