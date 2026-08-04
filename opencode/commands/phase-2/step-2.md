---
description: Read outputs/08-requirement-change-analysis-G01.md and Phase 1 outputs to generate outputs/09-updated-erd-and-logical-design-G01.md.
---

1. Read `req/phase2-requirement.md`, `outputs/08-requirement-change-analysis-G01.md`, and Phase 1 outputs (`outputs/02-conceptual-design-erd-G01.md`, `outputs/03-logical-design-G01.md`).
2. Update the Mermaid erDiagram with:
- New entities: MaintenanceImpactLog, BookingAdvisoryAcknowledgement.
- Modified entities: MaintenanceRecords (add impact_level), Spaces (add auto_approve_eligible).
- New relationships and their cardinalities.
- Updated relational schema with all columns, types, and constraints.
3. Save to `outputs/09-updated-erd-and-logical-design-G01.md`.
