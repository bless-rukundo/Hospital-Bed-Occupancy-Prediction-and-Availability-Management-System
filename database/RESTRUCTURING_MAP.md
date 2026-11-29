# Restructuring map

The original SQL scripts were split into one file per object. The original files were removed
from the working tree after the new structure was adopted; they remain available in Git history
(commit `c005dfc`, folder `database/backups/original_sql/`).

| Original file | New authoritative location(s) |
|---|---|
| `01_schema.sql` | `tables/*.sql`, `constraints/table_constraints.sql`, `indexes/performance_indexes.sql`, `views/*.sql`, `triggers/*.sql` |
| `02_security_package.sql` | `security/pkg_security.sql` |
| `02_bed_management_package.sql` | `packages/pkg_bed_management.sql` |
| `03_seed_demo_data.sql` | `demo_data/seed_demo_data.sql` |
| `04_workflow_demo.sql` | `tests/workflow_demo.sql` |

`sequences/`, `functions/`, `procedures/` and `reports/` contain documentation only. No standalone
objects were created there because the implementation uses identity columns, and related procedures
and functions are grouped in packages.

Historical data work lives in `staging/` (raw copies of each source) and `packages/` (loading and
cleaning packages such as `pkg_rem20_load`).
