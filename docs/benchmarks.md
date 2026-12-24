# Release workload baseline

Run from the repository root with the release compiler settings.

```sh
moon bench --release --target wasm --deny-warn
```

Expect one benchmark entry and nine named measurements. The benchmark
validates each result before timing and keeps the returned objects alive.
Fixture generation, parsing JSON, disk access and process startup are excluded.

- **compare** compares two already captured snapshots. Each call observes
  two fields. One in ten changes its default retry count.
- **plan** fills five goals from a one-case seed and the pool. The planner
  must add exactly one invocation. This workload has a single command route.
- **history** traces four releases, including a rollback and a recurrence.
  Each must account for the same 10% of cases.

## Local measurements

Windows x64, Intel Core i9-14900HX, MoonBit RC3 (`59b6157b9`), moon
`6ec65ea`, Wasm via moonrun. Each cell gives the mean and standard
deviation in milliseconds over ten samples from one run. The first run
used the comparison implementation at `c6e463e` with this benchmark added.
The second used the ordered scan in this revision on the same machine.

| Workload | Cases | Before (ms) | Ordered scan (ms) |
|---|---:|---:|---:|
| compare | 100 | 0.064 ± 0.007 | 0.037 ± 0.003 |
| compare | 1,000 | 0.958 ± 0.208 | 0.511 ± 0.084 |
| compare | 10,000 | 10.56 ± 2.04 | 5.64 ± 0.55 |
| plan | 100 | 0.291 ± 0.051 | 0.240 ± 0.028 |
| plan | 1,000 | 2.29 ± 0.25 | 3.46 ± 0.20 |
| plan | 10,000 | 30.18 ± 5.10 | 32.71 ± 2.70 |
| history | 100 | 0.291 ± 0.043 | 0.213 ± 0.044 |
| history | 1,000 | 3.84 ± 0.30 | 2.56 ± 0.22 |
| history | 10,000 | 53.99 ± 3.49 | 28.65 ± 2.52 |

Snapshot constructors enforce sorted, unique IDs. Comparing two snapshots
now walks both arrays with constant auxiliary indexing space. Findings still
consume space proportional to their evidence. The planner does not call
the changed comparator and ran slower at the two larger sizes in this
sample. Machine load, allocation and timer variation affect these numbers.
Repeat measurements on your target before setting limits. CI enforces
correctness without a wall-clock threshold.
