# AGENTS.md — CS486 Database Design Agent (G01)

Space booking & maintenance management system (School of Computer Science). Demo project, not production. Transforms business requirements (`req/`) into database design artifacts under `outputs/`.

## Layout

- `req/` — input requirements: `business-requirement.md` (Phase 1), `phase2-requirement.md` (Phase 2)
- `outputs/` — generated artifacts `NN-<name>-G01.{md,sql}` (see Required Outputs below)
- `opencode/` — commands and skills (note: directory is `opencode/`, NOT `.opencode/` as referenced in README)
- `verification_checklist.md` — Phase 2 requirements coverage vs. artifacts; consult before claiming completeness

## How to run

Phase 1 (outputs 01–07): command `/design-db <req file>` → skill `db-design-pipeline`. Per-step commands `/step-1` … `/step-7`.
Phase 2 (outputs 08–16): command `/update-db` → skill `update-db-requirements`, which runs `opencode/commands/phase-2/step-1.md` … `step-7.md` sequentially. Do not skip steps or files.

Workflow order is fixed and must not jump straight to DDL: analyze requirements → conceptual ERD (Mermaid `erDiagram`) → logical design → validate → implement → sample data → queries.

## Required outputs

Phase 1: `01-business-requirement-analysis-G01.md`, `02-conceptual-design-erd-G01.md`, `03-logical-design-G01.md`, `04-design-validation-G01.md`, `05-db-definition-G01.sql`, `06-sample-data-G01.sql`, `07-query-design-G01.sql`
Phase 2: `08-requirement-change-analysis-G01.md`, `09-updated-erd-and-logical-design-G01.md`, `10-schema-migration-G01.sql`, `11-concurrency-design-G01.md`, `12-concurrency-implementation-G01.sql`, `13-concurrency-tests-G01/`, `14-data-generator-G01/`, `15-index-tuning-report-G01.md`, `16-analytical-queries-G01.sql`

## SQL execution order (MSSQL only)

Database: `SpaceBookingDB`. Correct run order: `05` (create) → `06` (sample data) → `10` (migration) → `12` (concurrency SPs) → `14-data-generator-G01/` (`sp_GenerateSampleData.sql` then `run-generator.sql`) → `13`-tests → `16` (analytics).

- Phase 2 must NOT drop/recreate Phase 1 tables — only `ALTER TABLE` / `CREATE TABLE` for new entities; preserve existing data.
- Stored procedures exist in both `10-schema-migration-G01.sql` and `12-concurrency-implementation-G01.sql`; both use `CREATE OR ALTER` and 12 is the definitive version. Run order 10 → 12 matters.
- Generator targets ≥100,000 bookings over 3+ academic years; run on large dataset so index effects are observable.

## Concurrency tests gotcha

`13-concurrency-tests-G01/` scripts require TWO simultaneous SSMS query windows (each window is a concurrent user/staff). They cannot be verified from a single session. Bug scripts (01/03) and fix scripts (02/04) each need `00-test-setup.sql` before and `05-cleanup.sql` after.

## Design rules

- DBMS: Microsoft SQL Server unless told otherwise.
- Record assumptions and open questions explicitly; never silently invent business rules.
- Preserve traceability: requirement → entity → relationship → table → constraint (Phase 2 also: Phase 1 requirement → change → updated entity → migration DDL).
- Pre-resolved Phase 2 design decisions in `update-db-requirements/SKILL.md` (impact_level CHECK, MaintenanceImpactLog, BookingAdvisoryAcknowledgement, Spaces.auto_approve_eligible BIT, SERIALIZABLE isolation for concurrency) — follow them, do not re-derive.
- All `.sql` must be T-SQL, avoid database-specific features beyond MSSQL.
- Do not commit API keys/tokens; group identity is `G01` (file naming must keep `-G01`).
