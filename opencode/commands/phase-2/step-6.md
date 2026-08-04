---
description: Read outputs/09, outputs/10, and outputs/12 to generate outputs/14-data-generator-G01/ directory.
---

1. Read `outputs/09-updated-erd-and-logical-design-G01.md`, `outputs/10-schema-migration-G01.sql`, and `outputs/12-concurrency-implementation-G01.sql`.
2. Create a T-SQL stored procedure in `outputs/14-data-generator-G01/` directory that generates:
- At least 100,000 booking records across 3+ academic years.
- Realistic distribution of statuses (Approved, Rejected, Cancelled, No-Show, Completed).
- Maintenance records with both impact levels.
- Advisory acknowledgements.
- Enough data to demonstrate indexing effects.
3. Save to `outputs/14-data-generator-G01/` directory.
