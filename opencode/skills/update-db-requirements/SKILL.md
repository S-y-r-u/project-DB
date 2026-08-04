---
name: update-db-requirements
description: Update the Phase 1 database design with Phase 2 requirement changes. Performs incremental schema migration, concurrency design, data generation, analytical queries, and index tuning.
compatibility: opencode
---

# Update Database Requirements Skill

Use this skill when the user provides Phase 2 requirements to update the existing Phase 1 database design.

## Important behavior

1. Read the Phase 2 requirement file passed via `$ARGUMENTS`.
2. Read ALL existing Phase 1 outputs in `outputs/` (files 01–07) to understand the current schema.
3. Do NOT recreate Phase 1 tables — use ALTER TABLE for modifications and CREATE TABLE for new entities.
4. Preserve traceability from Phase 1 requirement → Phase 2 change → updated entity → migration DDL.
5. Record all assumptions and open questions explicitly.

## Design decisions (pre-resolved)

- Maintenance impact level: `impact_level` column on MaintenanceRecords (CHECK IN ('Out-of-Service', 'Advisory')).
- Escalation tracking: `MaintenanceImpactLog` table (log_id PK, maintenance_id FK, old_level, new_level, changed_at, changed_by FK).
- Advisory acknowledgement: `BookingAdvisoryAcknowledgement` junction table (acknowledgement_id PK, booking_id FK, maintenance_id FK, acknowledged_at, acknowledged_by FK).
- Auto-approval: `auto_approve_eligible` BIT column on Spaces table.
- Concurrency: SERIALIZABLE isolation + sp_getapplock in booking stored procedures.
- Data generation: T-SQL stored procedure (no external dependencies).
- Index tuning targets: booking conflict check, room finder, total approved hours per space, booking count by weekday/hour.
- Phase 1 sample data: preserved separately; generated dataset is the primary test data.

## Output files Requirements

Do not skip any file.

All .sql files should be compatible with MSSQL Syntax and avoid using database-specific features.

Do the steps sequentially, starting with `commands/phase-2/step-1.md` and proceed to the next step

---