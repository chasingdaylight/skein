# Diagrams

<!-- cspell:ignore xychart -->

Each kind of diagram Skein writes or shows, in the forms it writes them (`src/render/gantt.zig`, `burnchart.zig`, `measures.zig`); `tools/mermaid/check.sh` checks that mermaid.js draws every one.

A flowchart, as a project's own documents have them:

```mermaid
graph TD
  A[Requirement] --> B{Tested?}
  B -->|yes| C[Covered]
  B -->|no| D[Gap]
```

A Gantt chart, as the `gantt` block writes it:

```mermaid
gantt
  dateFormat YYYY-MM-DD
  excludes weekends, 2027-01-01
  section Work
  Design :t1, 2026-12-01, 2026-12-08
  Build :crit, t2, 2026-12-08, 2026-12-19
  Release :milestone, t3, 2026-12-19, 0d
```

A chart of lines, as the burndown, the burnup and the measures write it:

```mermaid
xychart-beta
  title "Burndown of v0.3.0"
  x-axis ["12-01", "12-02", "12-03", "12-04"]
  y-axis "Items" 0 --> 10
  line [10, 8, 5, 3]
  line [10, 6.67, 3.33, 0]
```
