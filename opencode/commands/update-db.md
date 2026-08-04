---
description: update phase 2 requirement to current project
---

Use the update-db-requirements skill in:

`.opencode/skills/update-db-requirements/SKILL.md`

Run the full pipeline and generate/update all required outputs. The pipeline has 7 steps:
1. Requirement Change Analysis
2. Design Update
3. Schema Migration
4. Concurrency Design and Implementation
5. Sample Data Generation
6. Analytical Queries
7. Indexing and Query Tuning

Use `update-db-requirements` with:

```bash
$ARGUMENTS: req/phase2-requirement.md
```