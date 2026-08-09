# Concurrency Tests — Phase 2 — Group G01

## Overview

This directory contains SQL scripts that demonstrate the concurrency conflicts identified in the design document (`11-concurrency-design-G01.md`) and show how the stored procedures in `12-concurrency-implementation-G01.sql` prevent them.

## Prerequisites

Before executing the concurrency test scripts, ensure the database is initialized in the following order:

1. Run `05-db-definition-G01.sql` to create the Phase 1 database schema.
2. Run `06-sample-data-G01.sql` to load baseline sample data.
3. Run `10-schema-migration-G01.sql` to apply Phase 2 schema changes and tables.
4. Run `12-concurrency-implementation-G01.sql` to create/update the concurrency-safe stored procedures.

---

## Test Files

| File | Description |
|---|---|
| `00-test-setup.sql` | Sets up dedicated test spaces and test users required for concurrency tests |
| `01-bug-double-approval.sql` | Demonstrates the double-approval / double-booking bug **WITHOUT** concurrency control |
| `02-fix-double-approval.sql` | Demonstrates the fix using `sp_ApproveBooking` **WITH** concurrency control |
| `03-bug-auto-approval-race.sql` | Demonstrates the auto-approval race condition **WITHOUT** concurrency control |
| `04-fix-auto-approval-race.sql` | Demonstrates the fix using `sp_CreateBooking` **WITH** concurrency control |
| `05-cleanup.sql` | Cleans up test bookings, logs, and test entities after running each test |
| `windowA.sql` | Buffer / execution script for Window A query session |
| `windowB.sql` | Buffer / execution script for Window B query session |

---

## Detailed Step-by-Step Execution Guide

Concurrency testing requires **two simultaneous SSMS query windows** (connected to `SpaceBookingDB`) to simulate concurrent transactions from different staff members or users:
- **Window A** (`windowA.sql`) — Simulates User / Staff A.
- **Window B** (`windowB.sql`) — Simulates User / Staff B.

Always perform cleanup between tests to maintain a deterministic testing state.

---

### Test 1: Double-Approval Bug Demonstration (`01-bug-double-approval.sql`)

1. **Setup test data**: Run `00-test-setup.sql` in any query window.
2. **Execute preparation**: Run the `PREPARATION` block in `01-bug-double-approval.sql` to create two overlapping `Pending` bookings and output the generated IDs.
3. **Execute steps manually & concurrently**:
   - Read the step comments in `01-bug-double-approval.sql`.
   - Copy and paste the respective SQL code for each step onto `windowA.sql` (for Window A steps) and `windowB.sql` (for Window B steps).
   - Execute the steps in strict chronological order across the two windows (Step 1 in Window A $\rightarrow$ Step 2 in Window B $\rightarrow$ Step 3 in Window A $\rightarrow$ Step 4 in Window B $\rightarrow$ Step 5 in Window A $\rightarrow$ Step 6 in Window B).
4. **Observe result**: Both transactions commit successfully, resulting in overlapping approved bookings (Bug demonstrated).
5. **Clean up**: Run `05-cleanup.sql` to clean up the data and prepare for the next test.

---

### Test 2: Double-Approval Fix Demonstration (`02-fix-double-approval.sql`)

1. **Setup test data**: Run `00-test-setup.sql` to re-initialize test data.
2. **Execute preparation**: Run the `PREPARATION` block in `02-fix-double-approval.sql`.
3. **Execute steps manually & concurrently**:
   - Read the step comments in `02-fix-double-approval.sql`.
   - Copy and paste the step code into `windowA.sql` and `windowB.sql`.
   - Execute the calls to `sp_ApproveBooking` in Window A and Window B as instructed.
4. **Observe result**: Concurrency control locks the space range; Window A's approval succeeds (`Approved`), while Window B's approval is safely rejected (`Error: time conflict`) without creating double bookings.
5. **Clean up**: Run `05-cleanup.sql` to clean up the test data.

---

### Test 3: Auto-Approval Race Bug Demonstration (`03-bug-auto-approval-race.sql`)

1. **Setup test data**: Run `00-test-setup.sql`.
2. **Execute preparation**: Run the `PREPARATION` block in `03-bug-auto-approval-race.sql`.
3. **Execute steps manually & concurrently**:
   - Follow the step comments in `03-bug-auto-approval-race.sql`.
   - Copy and paste the code blocks into `windowA.sql` and `windowB.sql`.
   - Execute each step across Window A and Window B as detailed in the script comments.
4. **Observe result**: Both concurrent uncoordinated auto-approved inserts succeed, creating overlapping approved bookings for the same room.
5. **Clean up**: Run `05-cleanup.sql` to clean up the test data.

---

### Test 4: Auto-Approval Race Fix Demonstration (`04-fix-auto-approval-race.sql`)

1. **Stored Procedure preparation**:
   - Open `outputs/12-concurrency-implementation-G01.sql`.
   - Ensure the artificial `WAITFOR DELAY` commands on lines **211** (inside `sp_CreateBooking`) and **421** (inside `sp_ApproveBooking`) are removed / commented out.
   - Run `outputs/12-concurrency-implementation-G01.sql` again in SSMS to update the stored procedures in the database.
2. **Setup test data**: Run `00-test-setup.sql`.
3. **Execute preparation**: Run the `PREPARATION` block in `04-fix-auto-approval-race.sql`.
4. **Execute steps concurrently**:
   - Read the instructions in `04-fix-auto-approval-race.sql`.
   - Copy and paste the `sp_CreateBooking` execution code into `windowA.sql` and `windowB.sql`.
   - Execute Window A and Window B simultaneously (or closely together).
5. **Observe result**: `sp_CreateBooking` acquires range locks; the first booking is created as `Approved`, and the second booking is correctly rejected with a conflict error (`result_status = 'Error'`).
6. **Clean up**: Run `05-cleanup.sql` to clean up test data after completing the test suite.

---

## Expected Results Summary

| Test Scenario | Script | Without Concurrency Control | With Stored Procedure Concurrency Control |
|---|---|---|---|
| **Double Approval** | `01` / `02` | Both bookings approved (`Approved` + `Approved`) — **Conflict Bug** | First approved, second rejected with conflict message — **Correct** |
| **Auto-Approval Race** | `03` / `04` | Both bookings auto-approved simultaneously — **Race Condition Bug** | First approved, second rejected with conflict message — **Correct** |
