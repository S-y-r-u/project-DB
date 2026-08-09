# Concurrency Design Document — Phase 2 — Group G01

## 1. Problem Statement

At the beginning of each semester, many users submit booking requests simultaneously. Popular spaces may receive several requests for overlapping time periods within a short interval. The Phase 1 system uses a trigger (`trg_Booking_PreventOverlap`) to detect conflicts, but this mechanism is insufficient under concurrent execution because SQL Server's default isolation level (`READ COMMITTED`) allows race conditions.

The Phase 2 requirement (§1.2) states:

> The system must ensure that two approved bookings cannot use the same space during overlapping time periods, regardless of whether the bookings are created through instant booking or staff approval. This rule must remain valid even when multiple users or staff members perform booking and approval operations simultaneously.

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

Under `READ COMMITTED` isolation:
- At T2, Transaction A reads the Bookings table and finds no approved overlap for CS-101 during 10:00–12:00.
- At T3, Transaction B reads the same table and finds no approved overlap for CS-101 during 11:00–13:00 — because A's update at T4 has not yet been committed.
- Both transactions pass the overlap check and commit, producing two conflicting approved bookings.

The Phase 1 trigger `trg_Booking_PreventOverlap` fires within each transaction, but it only sees the rows visible to its own transaction. Under `READ COMMITTED`, uncommitted rows from other transactions are invisible.

#### Impact

- Two approved bookings for the same space with overlapping time periods.
- Physical double-booking of the room.
- Requires manual intervention by staff to resolve.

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

Same as Conflict 1. For auto-approve-eligible spaces, bookings are inserted directly with status `Approved`. Without serialization, two concurrent inserts can both pass the overlap check.

---

### 2.3 Conflict 3: Approval During Maintenance Escalation

#### Scenario

```
Time    Transaction A (Staff)                Transaction B (Staff)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION                    
T2      Check maintenance for CS-101         BEGIN TRANSACTION
        → Advisory only (booking allowed)    
T3                                           UPDATE MaintenanceRecord
                                             impact_level = 'Out-of-Service'
T4      UPDATE Booking → 'Approved'          
        (allowed since only Advisory)        
T5      COMMIT ✓                             COMMIT ✓
T6      *** RESULT: Approved booking overlaps Out-of-Service maintenance! ***
```

#### Root Cause

The approval transaction reads the maintenance impact level before the escalation transaction commits. The approval proceeds based on stale data.

#### Note
This is simply a potential conflict that our team have identified. However, since we have implemented a specific trigger for this in File 11 and serializable isolation level in File 12, it has been fully prevented in our current design.

---

## 3. Solution Design

### 3.1 Approach: SERIALIZABLE Isolation with Key-Range Locking

We use a single-layer approach built on the isolation level:

| Layer | Mechanism | Purpose |
|---|---|---|
| **Isolation Level** | `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE` within the transaction | Prevents phantom reads; the overlap-check query acquires key-range locks that block concurrent overlapping inserts |

Under `SERIALIZABLE`, the conflict-detection query in each booking stored procedure performs a range scan on the per-space index `IX_Bookings_SpaceCode_TimeRange` and takes key-range locks on the scanned range. A concurrent transaction that tries to insert or approve an overlapping booking needs an incompatible lock on the same key range, so it blocks until the first transaction commits (or rolls back). This serializes booking operations for the same space and time range without an explicit application lock.

### 3.2 Why SERIALIZABLE?

| Alternative | Limitation | Why SERIALIZABLE is used |
|---|---|---|
| Application locks (`sp_getapplock`) | Requires manual acquire/release code in every procedure; an application-level resource separate from the database engine | SERIALIZABLE key-range locking is applied automatically by the engine on the overlap-check query — no explicit lock code, and no risk of forgetting to release |
| `READ COMMITTED` (default) | Allows phantom reads; concurrent overlap checks can both see "no conflict" and both commit | SERIALIZABLE converts the overlap check into a range lock that blocks the phantom insert |
| Row-level hints (`UPDLOCK`, `HOLDLOCK`) | Must be placed manually on every query; easy to miss one and silently lose protection | SERIALIZABLE provides range protection implicitly on every read in the transaction |
| Optimistic concurrency (retry loops) | Relies on detect-and-retry; conflicts can still occur before detection | SERIALIZABLE prevents the phantom rather than retrying after it |

### 3.3 Range-Locking Behaviour

```
Locked query:      IF EXISTS (SELECT 1 FROM Bookings
                             WHERE space_code = @space_code
                               AND status IN ('Approved', 'Checked In')
                               AND requested_start_time < @end_time
                               AND @start_time < requested_end_time)
Index used:        IX_Bookings_SpaceCode_TimeRange
                   (space_code, requested_start_time, requested_end_time)
                   filtered on status IN ('Approved', 'Checked In')
Lock mode:         Shared key-range locks (RangeS-S) on the scanned range,
                   upgraded as needed; block incompatible phantom inserts
Lock duration:     From the overlap check until COMMIT / ROLLBACK
```

- The range scanned is bounded by `space_code` and the requested time window, so bookings for **different spaces** (or non-overlapping windows) touch different ranges and proceed in parallel.
- A concurrent INSERT of an overlapping `Approved`/`Checked In` booking must acquire an insert lock on the same key range, which is incompatible with the shared range lock held by the first transaction.
- No application-level lock timeout exists; contention resolves as soon as the blocking transaction commits.

### 3.4 How This Prevents Each Conflict

#### Conflict 1 (Double Approval) — Prevented

```
Time    Transaction A (Staff A)              Transaction B (Staff B)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION
T2      SELECT overlaps for CS-101           BEGIN TRANSACTION
        (acquires key-range locks)
T3                                            SELECT overlaps for CS-101
                                              → tries same range locks
                                              → BLOCKED
T4      UPDATE Booking X → 'Approved'
T5      COMMIT → range locks released
T6                                           Range locks acquired ✓
T7                                           SELECT overlaps → Booking X found!
T8                                           REJECT: overlap detected
T9                                           ROLLBACK
```

**Result**: Only Booking X is approved. Booking Y is correctly rejected.

#### Conflict 2 (Auto-Approval Race) — Prevented

Same mechanism. Both users' `sp_CreateBooking` calls run the overlap check under SERIALIZABLE. The first call's range locks block the second call's insert of an overlapping `Approved` booking; when the first commits, the second detects the conflict and fails.

#### Conflict 3 (Approval During Escalation) — Prevented

The `sp_ApproveBooking` procedure checks for active Out-of-Service maintenance inside its transaction. Under SERIALIZABLE, the maintenance-check query holds range locks on the maintenance records it reads, so it serializes with `sp_UpdateMaintenanceImpactLevel`. If the escalation commits first, the approval sees the escalated status and rejects the booking; otherwise the escalation commits after the approval and the escalation procedure's output identifies the affected booking for staff follow-up.

---

## 4. Stored Procedure Design

### 4.1 sp_CreateBooking

| Aspect | Details |
|---|---|
| **Purpose** | Create a new booking with concurrency control |
| **Isolation** | `SERIALIZABLE`; the overlap-check query acquires key-range locks that serialize concurrent bookings for the same space/time |
| **Pre-checks** | Requester is active; space exists and is bookable; no overlapping approved bookings; no Out-of-Service maintenance overlap |
| **Auto-approve** | If `Spaces.auto_approve_eligible = 1`, set status to `Approved` with requester as approver |
| **Advisory acknowledgement** | Inserts rows into `BookingAdvisoryAcknowledgement` for all active Advisory maintenance on the space |
| **Error handling** | TRY/CATCH with ROLLBACK; returns status and message via OUTPUT parameters |

### 4.2 sp_ApproveBooking

| Aspect | Details |
|---|---|
| **Purpose** | Approve a pending booking with concurrency control |
| **Isolation** | `SERIALIZABLE`; the overlap-check query acquires key-range locks that serialize concurrent approvals for the same space/time |
| **Pre-checks** | Booking exists and is Pending; re-check inside transaction; no overlapping approved bookings; no Out-of-Service maintenance overlap; approver has correct role |
| **Double-check pattern** | Reads booking status both before and after entering the transaction to handle status changes during the wait |
| **Error handling** | TRY/CATCH with ROLLBACK; returns status and message via OUTPUT parameters |

### 4.3 sp_UpdateMaintenanceImpactLevel

| Aspect | Details |
|---|---|
| **Purpose** | Change impact level of a maintenance record and log the change |
| **Pre-checks** | Maintenance record exists; current level differs from new level; maintenance is active |
| **Audit trail** | Inserts row into `MaintenanceImpactLog` |
| **Affected bookings** | On escalation to Out-of-Service, counts approved bookings that overlap the maintenance period |
| **Error handling** | TRY/CATCH with ROLLBACK; returns affected count and message via OUTPUT parameters |

---

## 5. Transaction Flow Diagrams

### 5.1 sp_CreateBooking Flow

```
START
  │
  ├─ BEGIN TRANSACTION
  ├─ SET TRANSACTION ISOLATION LEVEL SERIALIZABLE
  │
  ├─ Check: requester account active?
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: space exists, status bookable?
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: overlapping approved bookings?
  │     (SERIALIZABLE acquires key-range locks on this query,
  │      blocking concurrent overlapping inserts)
  │     └─ Yes → ROLLBACK, return conflict error
  │
  ├─ Check: Out-of-Service maintenance overlap?
  │     └─ Yes → ROLLBACK, return error
  │
  ├─ Determine status (auto-approve or Pending)
  ├─ INSERT INTO Bookings
  ├─ INSERT advisory acknowledgements (if any)
  ├─ COMMIT (releases key-range locks)
  └─ Return success (booking_id, status)
```

### 5.2 sp_ApproveBooking Flow

```
START
  │
  ├─ Read booking details (before transaction)
  │     ├─ Not found? → return error
  │     └─ Not Pending? → return error
  │
  ├─ BEGIN TRANSACTION
  ├─ SET TRANSACTION ISOLATION LEVEL SERIALIZABLE
  │
  ├─ Re-check: booking still Pending? (inside transaction)
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: overlapping approved bookings?
  │     (SERIALIZABLE acquires key-range locks on this query,
  │      blocking concurrent overlapping inserts)
  │     └─ Yes → ROLLBACK, return conflict error
  │
  ├─ Check: Out-of-Service maintenance overlap?
  │     └─ Yes → ROLLBACK, return error
  │
  ├─ Check: approver role valid?
  │     └─ No → ROLLBACK, return error
  │
  ├─ UPDATE Bookings SET status='Approved'
  ├─ COMMIT (releases key-range locks)
  └─ Return success
```

---

## 6. Concurrency Guarantees

| Guarantee | Mechanism |
|---|---|
| No two approved bookings overlap for the same space | SERIALIZABLE key-range locks on the overlap-check query serialize concurrent booking operations for the same space/time range |
| No phantom reads during overlap check | Range locks held from the overlap check until COMMIT |
| Deadlock handling | Concurrent operations may deadlock in rare cases; TRY/CATCH + ROLLBACK returns an error so the caller can retry |
| Different spaces are not blocked | Range locks are scoped to the per-space index range |
| Atomic commit | All changes (INSERT/UPDATE + acknowledgements) within one transaction |

---

## 7. Performance Considerations

| Aspect | Details |
|---|---|
| **Lock granularity** | Per-space index range — only bookings overlapping the same space/time window are serialized |
| **Lock duration** | Held from the overlap check until COMMIT |
| **Parallelism** | Bookings for different spaces or non-overlapping windows proceed concurrently |
| **Scalability** | With 50 spaces and 100 concurrent users, on average 2 users contend per space — very low contention |
| **Index support** | `IX_Bookings_SpaceCode_TimeRange` (filtered) enables narrow, efficient range locking for the overlap check |
| **Trigger interaction** | The existing `trg_Booking_PreventOverlap` trigger still fires as a safety net but should never reject inside these stored procedures because SERIALIZABLE prevents the race condition |

---

## 8. Limitations and Assumptions

| # | Limitation/Assumption |
|---|---|
| 1 | Concurrency control only works when all booking operations go through the stored procedures. Direct INSERT/UPDATE on the Bookings table bypasses the isolation-level control unless the caller's transaction also uses SERIALIZABLE. |
| 2 | The trigger `trg_Booking_PreventOverlap` remains as a safety net for any direct table modifications, but it cannot prevent race conditions under `READ COMMITTED`. |
| 3 | There is no application-level lock timeout; a blocked transaction waits until the blocking transaction commits. Under very high contention this can extend wait times. |
| 4 | The solution does not address cross-space conflicts (e.g., a user booking two different rooms at the same time). This is not a requirement. |
| 5 | Auto-approval uses the requester as the approver in the system record, since no staff member is involved. |
