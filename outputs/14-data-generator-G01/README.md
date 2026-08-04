# Sample Data Generator — Phase 2 — Group G01

## Overview

This directory contains a T-SQL stored procedure that generates large-scale realistic sample data for the Space Booking and Maintenance Management System.

## Files

| File | Description |
|---|---|
| `README.md` | This file |
| `sp_GenerateSampleData.sql` | Main stored procedure for data generation |
| `run-generator.sql` | Script to execute the generator and verify results |

## Data Generation Summary

| Table | Approximate Count | Notes |
|---|---|---|
| Users | ~200 | Students, lecturers, TAs, staff, admins, managers |
| Spaces | ~50 | Mix of all space types, some auto-approve eligible |
| Facilities | ~200 | 3-6 facilities per space |
| Bookings | ≥100,000 | 3 academic years (2024-2027), realistic status distribution |
| MaintenanceRecords | ~500 | Mix of Out-of-Service and Advisory impact levels |
| MaintenanceImpactLog | ~50 | Escalation and downgrade events |
| BookingAdvisoryAcknowledgement | ~2,000 | Acknowledgements for Advisory-level maintenance |

## Status Distribution

Bookings are distributed across statuses to reflect realistic usage:

| Status | Approximate % | Rationale |
|---|---|---|
| Completed | 45% | Most bookings in past semesters are completed |
| Approved | 15% | Current/upcoming bookings that are approved |
| Cancelled | 12% | Users cancel some bookings |
| Rejected | 10% | Some requests are denied |
| No-Show | 8% | Some users don't show up |
| Checked In | 5% | Currently active bookings |
| Pending | 5% | Awaiting approval |

## Prerequisites

1. Phase 1 database created (`05-db-definition-G01.sql`)
2. Phase 2 migration applied (`10-schema-migration-G01.sql`)
3. Phase 1 sample data may be present (the generator preserves it)

## Usage

```sql
-- Run the stored procedure creation script first
-- (in SSMS or sqlcmd)
:r sp_GenerateSampleData.sql

-- Then execute the generator
:r run-generator.sql
```

## Notes

- The generator uses `SET IDENTITY_INSERT OFF` and lets SQL Server auto-generate IDs.
- Phase 1 sample data is preserved. The generator starts IDs above existing data.
- The generator disables triggers during bulk insert for performance and re-enables them after.
- Random seed is based on a fixed value for reproducibility. Change the seed in the stored procedure for different datasets.
