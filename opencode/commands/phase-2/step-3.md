---
description: Read outputs/08-requirement-change-analysis-G01.md and outputs/09-updated-erd-and-logical-design-G01.md to generate outputs/10-schema-migration-G01.sql.
---

1. Read `outputs/05-db-definition-G01.sql`, `outputs/08-requirement-change-analysis-G01.md`, and `outputs/09-updated-erd-and-logical-design-G01.md`.
2. Write SQL migration DDL that runs on top of the Phase 1 database:
- ALTER TABLE statements to add new columns.
- CREATE TABLE statements for new entities.
- Updated triggers (modify trg_Maintenance_SyncSpaceStatus for impact levels).
- New stored procedures for booking with concurrency control.
- Default values for new columns on existing rows.
3. Save to `outputs/10-schema-migration-G01.sql`.
