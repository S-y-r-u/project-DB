# Concurrency Tests — Phase 2 — Group G01

## Overview

This directory contains SQL scripts that demonstrate the concurrency conflicts identified in the design document (`11-concurrency-design-G01.md`) and show how the stored procedures in `12-concurrency-implementation-G01.sql` prevent them using `SERIALIZABLE` transaction isolation.

## Prerequisites

1. Run `05-db-definition-G01.sql` to create the Phase 1 database.
2. Run `06-sample-data-G01.sql` to load Phase 1 sample data.
3. Run `10-schema-migration-G01.sql` to apply Phase 2 schema changes.
4. Run `12-concurrency-implementation-G01.sql` to create the stored procedures.

## Test Files

| File | Description |
|---|---|
| `00-test-setup.sql` | Creates test data specifically for concurrency tests |
| `01-bug-double-approval.sql` | Demonstrates the double-booking bug under default `READ COMMITTED` WITHOUT concurrency control |
| `02-fix-double-approval.sql` | Demonstrates the fix using `sp_ApproveBooking` WITH `SERIALIZABLE` concurrency control |
| `03-bug-auto-approval-race.sql` | Demonstrates the auto-approval race condition under default `READ COMMITTED` WITHOUT concurrency control |
| `04-fix-auto-approval-race.sql` | Demonstrates the fix using `sp_CreateBooking` WITH `SERIALIZABLE` concurrency control |
| `05-cleanup.sql` | Cleans up test data after running tests |

## How to Run

### Method: Two SSMS Query Windows

The concurrency tests require **two simultaneous SQL Server Management Studio (SSMS) query windows** connected to the same database. Each window simulates a concurrent user or staff member.

#### Test 1: Double-Approval Bug and Fix

1. Run `00-test-setup.sql` in any window to set up test data.
2. **Bug demonstration** (`01-bug-double-approval.sql`):
   - Open two SSMS windows (Window A and Window B).
   - Follow the step-by-step instructions in the file.
   - Each window runs specific SQL statements in the order indicated.
   - Observe that both transactions approve overlapping bookings under `READ COMMITTED`.
3. Run `05-cleanup.sql` to reset.
4. Run `00-test-setup.sql` again.
5. **Fix demonstration** (`02-fix-double-approval.sql`):
   - Open two SSMS windows.
   - Follow the step-by-step instructions using `sp_ApproveBooking`.
   - Observe that only one booking is approved; the second approval is rejected due to `SERIALIZABLE` isolation and overlap validation.
6. Run `05-cleanup.sql` to reset.

#### Test 2: Auto-Approval Race Bug and Fix

1. Run `00-test-setup.sql` in any window.
2. **Bug demonstration** (`03-bug-auto-approval-race.sql`):
   - Open two SSMS windows.
   - Follow the step-by-step instructions.
   - Observe that both auto-approved bookings are created concurrently under `READ COMMITTED`.
3. Run `05-cleanup.sql` to reset.
4. Run `00-test-setup.sql` again.
5. **Fix demonstration** (`04-fix-auto-approval-race.sql`):
   - Open two SSMS windows.
   - Follow the step-by-step instructions using `sp_CreateBooking`.
   - Observe that only one booking is created and approved; the second booking is correctly rejected with a conflict error.
6. Run `05-cleanup.sql` to reset.

## Expected Results

| Test | Without Concurrency Control (READ COMMITTED) | With Concurrency Control (SERIALIZABLE) |
|---|---|---|
| Double Approval | Both bookings approved (BUG / Write Skew) | Second approval rejected (CORRECT) |
| Auto-Approval Race | Both bookings auto-approved (BUG / Insert Skew) | Second booking rejected with conflict error (CORRECT) |
