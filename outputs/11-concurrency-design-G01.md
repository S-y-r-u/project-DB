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

### 3.1 Approach: Application Locks with SERIALIZABLE Isolation

We use a two-layer approach:

| Layer | Mechanism | Purpose |
|---|---|---|
| **Application Lock** | `sp_getapplock` with resource key `'BookingLock_' + @space_code` | Serializes all booking operations for the same space |
| **Isolation Level** | `SERIALIZABLE` within the transaction | Prevents phantom reads and ensures consistent snapshots |

### 3.2 Why sp_getapplock?

| Alternative | Limitation | Why sp_getapplock is better |
|---|---|---|
| `SERIALIZABLE` alone | Can cause deadlocks when multiple transactions lock different rows in different orders | sp_getapplock provides a single, well-defined lock point |
| Row-level locks (UPDLOCK, HOLDLOCK) | Complex to implement correctly; requires careful hint placement on every query | sp_getapplock is simpler and more predictable |
| Optimistic concurrency (retry loops) | Still allows conflicts; relies on detection-and-retry | sp_getapplock prevents conflicts entirely |
| Table-level locks | Too coarse — blocks ALL bookings, even for different spaces | sp_getapplock locks per-space, allowing parallel bookings for different spaces |

### 3.3 Lock Resource Design

```
Lock Resource: 'BookingLock_' + @space_code
Lock Mode:     Exclusive
Lock Timeout:  5000 ms (5 seconds)
Lock Owner:    Transaction
```

- The lock resource is keyed by `space_code`, so bookings for **different spaces** can proceed in parallel.
- The lock mode is `Exclusive`, ensuring that only one transaction can hold the lock at a time.
- The lock timeout is 5 seconds, after which the operation fails gracefully instead of waiting indefinitely.

### 3.4 How This Prevents Each Conflict

#### Conflict 1 (Double Approval) — Prevented

```
Time    Transaction A (Staff A)              Transaction B (Staff B)
────    ─────────────────────────            ─────────────────────────
T1      BEGIN TRANSACTION                    
T2      sp_getapplock('BookingLock_CS-101')  BEGIN TRANSACTION
        → Lock acquired ✓                   
T3      SELECT overlaps → none found         sp_getapplock('BookingLock_CS-101')
                                             → BLOCKED (waiting for A's lock)
T4      UPDATE Booking X → 'Approved'        ... still waiting ...
T5      COMMIT → lock released               
T6                                           Lock acquired ✓
T7                                           SELECT overlaps → Booking X found!
T8                                           REJECT: overlap detected
T9                                           ROLLBACK
```

**Result**: Only Booking X is approved. Booking Y is correctly rejected.

#### Conflict 2 (Auto-Approval Race) — Prevented

Same mechanism. Both users' `sp_CreateBooking` calls acquire the lock on the same space. The second call waits, then detects the first booking and fails.

#### Conflict 3 (Approval During Escalation) — Prevented

The `sp_ApproveBooking` procedure checks for active Out-of-Service maintenance inside the lock. The `sp_UpdateMaintenanceImpactLevel` procedure updates the maintenance record in its own transaction. Because the approval holds the space lock and re-reads maintenance status inside the lock, it will see the escalated status if the escalation committed first, or the escalation will commit after the approval, allowing the system to identify the affected booking via the escalation procedure's output.

---

## 4. Stored Procedure Design

### 4.1 sp_CreateBooking

| Aspect | Details |
|---|---|
| **Purpose** | Create a new booking with concurrency control |
| **Lock** | `sp_getapplock('BookingLock_' + @space_code, 'Exclusive', 5000)` |
| **Pre-checks** | Requester is active; space exists and is bookable; no overlapping approved bookings; no Out-of-Service maintenance overlap |
| **Auto-approve** | If `Spaces.auto_approve_eligible = 1`, set status to `Approved` with requester as approver |
| **Advisory acknowledgement** | Inserts rows into `BookingAdvisoryAcknowledgement` for all active Advisory maintenance on the space |
| **Error handling** | TRY/CATCH with ROLLBACK; returns status and message via OUTPUT parameters |

### 4.2 sp_ApproveBooking

| Aspect | Details |
|---|---|
| **Purpose** | Approve a pending booking with concurrency control |
| **Lock** | `sp_getapplock('BookingLock_' + @space_code, 'Exclusive', 5000)` |
| **Pre-checks** | Booking exists and is Pending; re-check inside lock; no overlapping approved bookings; no Out-of-Service maintenance overlap; approver has correct role |
| **Double-check pattern** | Reads booking status both before and after acquiring the lock to handle status changes during wait |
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
  ├─ sp_getapplock('BookingLock_<space_code>', 'Exclusive')
  │     ├─ Lock failed? → ROLLBACK, return error
  │     └─ Lock acquired ✓
  │
  ├─ Check: requester account active?
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: space exists, status bookable?
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: overlapping approved bookings?
  │     └─ Yes → ROLLBACK, return conflict error
  │
  ├─ Check: Out-of-Service maintenance overlap?
  │     └─ Yes → ROLLBACK, return error
  │
  ├─ Determine status (auto-approve or Pending)
  ├─ INSERT INTO Bookings
  ├─ INSERT advisory acknowledgements (if any)
  ├─ sp_releaseapplock
  ├─ COMMIT
  └─ Return success (booking_id, status)
```

### 5.2 sp_ApproveBooking Flow

```
START
  │
  ├─ Read booking details (before lock)
  │     ├─ Not found? → return error
  │     └─ Not Pending? → return error
  │
  ├─ BEGIN TRANSACTION
  ├─ sp_getapplock('BookingLock_<space_code>', 'Exclusive')
  │     └─ Lock failed? → ROLLBACK, return error
  │
  ├─ Re-check: booking still Pending? (inside lock)
  │     └─ No → ROLLBACK, return error
  │
  ├─ Check: overlapping approved bookings?
  │     └─ Yes → ROLLBACK, return conflict error
  │
  ├─ Check: Out-of-Service maintenance overlap?
  │     └─ Yes → ROLLBACK, return error
  │
  ├─ Check: approver role valid?
  │     └─ No → ROLLBACK, return error
  │
  ├─ UPDATE Bookings SET status='Approved'
  ├─ sp_releaseapplock
  ├─ COMMIT
  └─ Return success
```

---

## 6. Concurrency Guarantees

| Guarantee | Mechanism |
|---|---|
| No two approved bookings overlap for the same space | sp_getapplock serializes all booking operations per space |
| No phantom reads during overlap check | Lock held throughout the entire check-and-update sequence |
| No deadlocks between booking operations | Single lock point per space; no multi-resource lock ordering issues |
| Different spaces are not blocked | Lock resource is per-space (`BookingLock_<space_code>`) |
| Graceful timeout on contention | 5-second timeout with clear error message |
| Atomic commit | All changes (INSERT/UPDATE + acknowledgements) within one transaction |

---

## 7. Performance Considerations

| Aspect | Details |
|---|---|
| **Lock granularity** | Per-space — only bookings for the same space are serialized |
| **Lock duration** | Short — only held for the duration of the overlap check and INSERT/UPDATE |
| **Lock timeout** | 5 seconds — prevents indefinite blocking |
| **Parallelism** | Bookings for different spaces proceed concurrently |
| **Scalability** | With 50 spaces and 100 concurrent users, on average 2 users contend per space — very low contention |
| **Trigger interaction** | The existing `trg_Booking_PreventOverlap` trigger still fires as a safety net but should never reject inside these stored procedures because the application lock prevents the race condition |

---

## 8. Limitations and Assumptions

| # | Limitation/Assumption |
|---|---|
| 1 | Concurrency control only works when all booking operations go through the stored procedures. Direct INSERT/UPDATE on the Bookings table bypasses the application locks. |
| 2 | The trigger `trg_Booking_PreventOverlap` remains as a safety net for any direct table modifications, but it cannot prevent race conditions under `READ COMMITTED`. |
| 3 | Lock timeout of 5 seconds is a tunable parameter. Under very high load, it may need to be increased. |
| 4 | The solution does not address cross-space conflicts (e.g., a user booking two different rooms at the same time). This is not a requirement. |
| 5 | Auto-approval uses the requester as the approver in the system record, since no staff member is involved. |
