# Concurrency Design Document — Phase 2 — Group G01

## 1. Problem Statement

At the beginning of each semester, many users submit booking requests simultaneously. Popular spaces may receive several requests for overlapping time periods within a short interval. The Phase 1 system uses a trigger (`trg_Booking_PreventOverlap`) to detect conflicts, but this mechanism is insufficient under concurrent execution because SQL Server's default isolation level (`READ COMMITTED`) allows race conditions.

The Phase 2 requirement (§1.2) states:

> The system must ensure that two approved bookings cannot use the same space during overlapping time periods, regardless of whether the bookings are created through instant booking or staff approval. This rule must remain valid even when multiple users or staff members perform booking and approval operations simultaneously.

In accordance with course specifications, **explicit application locks (`sp_getapplock` / `sp_releaseapplock`) and explicit locking hints (`WITH (HOLDLOCK, UPDLOCK, XLOCK, TABLOCK)`) are forbidden in this phase**. Concurrency control must be achieved declaratively through standard transaction isolation levels (`SERIALIZABLE`) and proper transaction demarcation in stored procedures.

---

## 2. Identified Concurrency Conflicts

### 2.1 Conflict 1: Double-Booking via Concurrent Approval (Write Skew)

This is the primary conflict the system must prevent.

#### Scenario

```
Time    Transaction A (Staff A)              Transaction B (Staff B)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION                    
T2      SELECT overlapping bookings          BEGIN TRANSACTION
        for CS-101 → none found              
T3                                           SELECT overlapping bookings
                                             for CS-101 → none found
T4      UPDATE Booking X to 'Approved'       
        (CS-101, 10:00-12:00)                
T5                                           UPDATE Booking Y to 'Approved'
                                             (CS-101, 11:00-13:00)
T6      COMMIT ✓                             
T7                                           COMMIT ✓
T8      *** RESULT: Two overlapping approved bookings exist! ***
```

#### Root Cause

Under SQL Server's default `READ COMMITTED` isolation:
- At T2, Transaction A reads the `Bookings` table and finds no approved overlap for CS-101 during 10:00–12:00.
- At T3, Transaction B reads the same table and finds no approved overlap for CS-101 during 11:00–13:00 — because Transaction A's update has not yet committed.
- Both transactions pass the overlap check independently and commit, producing two conflicting approved bookings.

The Phase 1 trigger `trg_Booking_PreventOverlap` fires within each transaction, but under `READ COMMITTED`, it only sees committed data at the moment of statement execution, allowing the uncommitted changes in concurrent transactions to slip through.

#### Impact

- Two approved bookings for the same space with overlapping time periods.
- Physical double-booking of the room.
- Disruption to university operations requiring manual staff intervention.

---

### 2.2 Conflict 2: Concurrent Auto-Approval Race (Insert Skew)

#### Scenario

```
Time    Transaction A (User 1)               Transaction B (User 2)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION                    
T2      Check: any approved overlap          BEGIN TRANSACTION
        for CS-201 10:00-12:00?              
        → No                                 
T3                                           Check: any approved overlap
                                             for CS-201 10:00-12:00?
                                             → No
T4      INSERT Booking (status='Approved')   
        CS-201, 10:00-12:00                  
T5                                           INSERT Booking (status='Approved')
                                             CS-201, 10:00-12:00
T6      COMMIT ✓                             
T7                                           COMMIT ✓
T8      *** RESULT: Two identical approved bookings! ***
```

#### Root Cause

For auto-approve-eligible spaces (§1.2), bookings are inserted directly with status `Approved`. Under `READ COMMITTED`, both concurrent transactions check for existing approved bookings before either insert commits. Both checks evaluate to false (no overlap found), and both inserts commit, creating two conflicting approved bookings.

---

### 2.3 Conflict 3: Approval During Maintenance Escalation

#### Scenario

```
Time    Transaction A (Staff Approver)       Transaction B (Facility Manager)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION                    
T2      Check maintenance for CS-101         BEGIN TRANSACTION
        → Advisory only (booking allowed)    
T3                                           UPDATE MaintenanceRecord
                                             impact_level = 'Out-of-Service'
T4      UPDATE Booking → 'Approved'          
        (allowed based on stale Advisory)   
T5      COMMIT ✓                             COMMIT ✓
T6      *** RESULT: Approved booking overlaps Out-of-Service maintenance! ***
```

#### Root Cause

The approval transaction reads the maintenance impact level before the escalation transaction commits. The approval proceeds based on stale data.

---

## 3. Concurrency Control Strategy: SERIALIZABLE Isolation

### 3.1 Approach Overview

We solve all identified concurrency conflicts by enforcing **`SERIALIZABLE` transaction isolation** inside all business-critical stored procedures (`sp_CreateBooking`, `sp_ApproveBooking`, `sp_UpdateMaintenanceImpactLevel`) without using explicit locks or hints.

| Component | Mechanism | Role |
|---|---|---|
| **Transaction Isolation Level** | `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE` | Ensures strict serializability and prevents phantom reads, non-repeatable reads, and write skew |
| **Transaction Demarcation** | `BEGIN TRANSACTION ... COMMIT TRANSACTION` inside Stored Procedures | Packages validation, overlap checks, and DML into atomic units |
| **Structured Exception Handling** | `BEGIN TRY ... BEGIN CATCH` with `XACT_ABORT OFF` and rollback | Catches concurrency conflicts (e.g. Error 1205 serialization aborts) and returns clean diagnostic messages |
| **Integrity Trigger** | `trg_Booking_PreventOverlap` | Acts as a declarative safety net against ad-hoc DML |

---

### 3.2 Comparison of Concurrency Control Approaches

| Approach | Lock Mechanism | Pros | Cons / Constraints | Decision |
|---|---|---|---|---|
| **`SERIALIZABLE` Isolation Level** | Automatic DBMS key-range locking | Fully standard ANSI/ISO SQL; no explicit locks; guaranteed conflict prevention | May abort one transaction on conflict (deadlock 1205), handled via structured TRY/CATCH | **Selected (Required)** |
| **Application Locks (`sp_getapplock`)** | Explicit named lock | High control over lock granularity | Explicit locks are **forbidden** in this phase | **Excluded** |
| **Table/Row Lock Hints (`HOLDLOCK`, `TABLOCK`)** | Explicit query hints | Forces specific locking behavior | Explicit lock hints are **forbidden** in this phase | **Excluded** |
| **`READ COMMITTED` (Default)** | Statement-level shared locks | High concurrency | Vulnerable to write skew, insert skew, and race conditions | **Insufficient** |
| **Optimistic / Snapshot Isolation** | Row versioning (tempdb) | Readers do not block writers | Requires database-level configuration (`ALLOW_SNAPSHOT_ISOLATION`) and still requires update conflict handling | **Alternative** |

---

### 3.3 How SERIALIZABLE Prevents Each Conflict

#### Conflict 1 (Double Approval) — Prevented

```
Time    Transaction A (Staff A)                   Transaction B (Staff B)
────    ───────────────────────────────           ───────────────────────────────
T1      BEGIN TRAN (SERIALIZABLE)                 
T2      SELECT overlaps for CS-101                BEGIN TRAN (SERIALIZABLE)
        (places Shared Key-Range Lock)            
T3                                                SELECT overlaps for CS-101
                                                  (places Shared Key-Range Lock)
T4      UPDATE Booking X → 'Approved'             
        (converts S-lock to Exclusive Lock)       
T5                                                UPDATE Booking Y → 'Approved'
                                                  (waits or detects conflict with A)
T6      COMMIT ✓                                  
T7                                                Transaction B resumes:
                                                  Re-evaluates overlap → Booking X found!
                                                  REJECT / Conflict Error!
                                                  ROLLBACK ✓
```

**Result**: Only Booking X is approved. Transaction B detects the overlap and rejects Booking Y. If SQL Server detects a concurrent conversion deadlock (Error 1205), the TRY/CATCH block catches it and returns a descriptive concurrency error message, preventing corruption.

#### Conflict 2 (Auto-Approval Race) — Prevented

When two users execute `sp_CreateBooking` concurrently for the same space and time slot under `SERIALIZABLE` isolation:
1. Transaction A inserts the approved booking and commits.
2. Transaction B's serializable transaction evaluates the overlap check against the newly committed row and detects the conflict.
3. Transaction B aborts and returns `'Time conflict: another approved booking overlaps the requested period.'`

#### Conflict 3 (Approval During Escalation) — Prevented

Both `sp_ApproveBooking` and `sp_UpdateMaintenanceImpactLevel` execute inside serializable transactions. If maintenance is escalated, the approval transaction either reads the new `Out-of-Service` status and blocks the approval, or the escalation transaction identifies the approved booking and logs the affected user details for staff contact (§1.1 requirement).

---

## 4. Stored Procedure Design

### 4.1 sp_CreateBooking

| Aspect | Details |
|---|---|
| **Purpose** | Creates a new booking with concurrency control and auto-approval logic |
| **Isolation Level** | `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE` |
| **Pre-checks** | Requester account is `Active`; space exists and is bookable; no overlapping approved bookings; no active `Out-of-Service` maintenance |
| **Advisory Handling** | Restricts booking to windows outside active `Advisory` maintenance; automatically inserts acknowledgement records in `BookingAdvisoryAcknowledgement` |
| **Auto-Approve** | If `Spaces.auto_approve_eligible = 1`, sets status to `Approved` with requester as approver |
| **Error Handling** | TRY/CATCH with ROLLBACK; handles error 1205 (deadlock/serialization failure) with clear retry message |

### 4.2 sp_ApproveBooking

| Aspect | Details |
|---|---|
| **Purpose** | Approves a pending booking with concurrency control |
| **Isolation Level** | `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE` |
| **Pre-checks** | Booking exists and is in `Pending` status; authoritative re-read inside serializable transaction; approver is active `Facility Staff` or `Facility Manager` |
| **Conflict Checks** | Checks for overlapping approved/checked-in bookings; checks for active `Out-of-Service` maintenance |
| **Outcome** | Updates status to `Approved`, records approver and timestamp; returns success or detailed error |

### 4.3 sp_UpdateMaintenanceImpactLevel

| Aspect | Details |
|---|---|
| **Purpose** | Updates the impact level of a maintenance record (escalation/downgrade) and logs the change |
| **Audit Trail** | Inserts audit entry into `MaintenanceImpactLog` |
| **Escalation Detection** | When escalating to `Out-of-Service`, queries and returns all approved bookings that overlap the maintenance period with requester contact info |
| **Trigger Integration** | Fires `trg_Maintenance_SyncSpaceStatus` to update space status accordingly |

---

## 5. Transaction Flow Diagrams

### 5.1 sp_CreateBooking Flow

```
START
  │
  ├─ Basic input validation (start < end, participants > 0)
  │
  ├─ BEGIN TRANSACTION (SERIALIZABLE)
  │     │
  │     ├─ Validate requester account status (Active?)
  │     │     └─ No → ROLLBACK, return error
  │     │
  │     ├─ Validate space existence and status (Available?)
  │     │     └─ No → ROLLBACK, return error
  │     │
  │     ├─ Check overlapping approved/checked-in bookings
  │     │     └─ Overlap found → ROLLBACK, return conflict error
  │     │
  │     ├─ Check active Out-of-Service maintenance
  │     │     └─ Active OOS → ROLLBACK, return maintenance error
  │     │
  │     ├─ Check active Advisory maintenance
  │     │     └─ Active Advisory → ROLLBACK, return advisory window error
  │     │
  │     ├─ Determine status: Approved (if auto_approve_eligible=1) or Pending
  │     │
  │     ├─ INSERT INTO Bookings
  │     ├─ INSERT INTO BookingAdvisoryAcknowledgement (if active advisories exist)
  │     │
  │     └─ COMMIT TRANSACTION
  │
  └─ CATCH block:
        ├─ If Error 1205 → ROLLBACK, return concurrency conflict retry message
        └─ Other error  → ROLLBACK, return error message
```

### 5.2 sp_ApproveBooking Flow

```
START
  │
  ├─ Fast pre-check (Booking exists & Pending?)
  │     └─ No → return error
  │
  ├─ BEGIN TRANSACTION (SERIALIZABLE)
  │     │
  │     ├─ Re-read booking details inside serializable transaction
  │     │     └─ Status != Pending → ROLLBACK, return status changed error
  │     │
  │     ├─ Check overlapping approved bookings for space
  │     │     └─ Overlap found → ROLLBACK, return overlap error
  │     │
  │     ├─ Check active Out-of-Service maintenance
  │     │     └─ Active OOS → ROLLBACK, return maintenance error
  │     │
  │     ├─ Validate approver role (Facility Staff / Manager?)
  │     │     └─ No → ROLLBACK, return permission error
  │     │
  │     ├─ UPDATE Bookings SET status = 'Approved', approver_id, decision_time
  │     │
  │     └─ COMMIT TRANSACTION
  │
  └─ CATCH block:
        ├─ If Error 1205 → ROLLBACK, return concurrency conflict retry message
        └─ Other error  → ROLLBACK, return error message
```

---

## 6. Concurrency Guarantees

| Guarantee | Mechanism | Verification |
|---|---|---|
| **No Double-Booking** | `SERIALIZABLE` isolation prevents write skew during concurrent approvals | `02-fix-double-approval.sql` |
| **No Auto-Approval Race** | `SERIALIZABLE` isolation serializes concurrent inserts for the same space | `04-fix-auto-approval-race.sql` |
| **Phantom Read Immunity** | Range locks automatically managed by SQL Server under `SERIALIZABLE` | SQL Server storage engine |
| **Data Integrity on Error** | Structured `TRY/CATCH` ensures transactions rollback cleanly on serialization conflict | Exception handling blocks |
| **No Explicit Lock Dependencies** | Pure transaction isolation; zero `sp_getapplock` or lock hint dependencies | Code review & schema validation |

---

## 7. Performance Considerations

| Aspect | Evaluation |
|---|---|
| **Lock Scope** | SQL Server applies fine-grained key-range locks on the clustered index of `Bookings` and `Spaces`. Bookings for **different spaces** do not conflict and execute with full concurrency. |
| **Transaction Duration** | Stored procedures perform only primary-key lookups, indexed overlap checks, and single-row inserts/updates. Execution time is under 5 ms, minimizing contention. |
| **Contention Level** | Even with 100 concurrent users across 50 spaces, contention per space remains very low (~2 concurrent operations per space). |
| **Index Support** | Covered indexes on `Bookings(space_code, status, requested_start_time, requested_end_time)` ensure fast seek operations during serializable overlap evaluation. |
