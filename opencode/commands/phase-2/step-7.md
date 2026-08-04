---
description: Read previous Phase 2 outputs to generate outputs/15-index-tuning-report-G01.md and outputs/16-analytical-queries-G01.sql.
---

1. Read `req/phase2-requirement.md`, `outputs/09-updated-erd-and-logical-design-G01.md`, `outputs/10-schema-migration-G01.sql`, `outputs/12-concurrency-implementation-G01.sql`, and `outputs/14-data-generator-G01/`.
2. Implement ALL analytical queries from Phase 2 requirement Section 1.3 in `outputs/16-analytical-queries-G01.sql`:
- Total approved booking hours per space per semester.
- Booking count by weekday and hour per semester.
- Available spaces by capacity and facility list within a time period.
- Affected bookings when maintenance escalated to out-of-service.
3. Perform index tuning and create report in `outputs/15-index-tuning-report-G01.md`:
- Booking conflict check query.
- Room finder query.
- Total approved booking hours per space per semester.
- Booking count by weekday and hour per semester.
- For each tuned query, compare execution plans and times before and after indexing.
4. Save queries to `outputs/16-analytical-queries-G01.sql` and tuning report to `outputs/15-index-tuning-report-G01.md`.
