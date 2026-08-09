---
description: Read outputs/08, outputs/09, and outputs/10 to generate outputs/11-concurrency-design-G01.md and outputs/12-concurrency-implementation-G01.sql.
---

1. Read `outputs/08-requirement-change-analysis-G01.md`, `outputs/09-updated-erd-and-logical-design-G01.md`, and `outputs/10-schema-migration-G01.sql`.
2. Design and implement concurrency controls:
- Design document (`outputs/11-concurrency-design-G01.md`):
  - Identify at least one concurrency conflict (e.g., two users approving overlapping bookings simultaneously).
  - Describe the solution (SERIALIZABLE isolation with key-range locking).
  - Explain why this prevents the conflict.
- Implementation (`outputs/12-concurrency-implementation-G01.sql`):
  - Stored procedure(s) for booking creation and approval with proper locking.
  - Transaction handling with error management.
3. Save design to `outputs/11-concurrency-design-G01.md` and implementation to `outputs/12-concurrency-implementation-G01.sql`.
