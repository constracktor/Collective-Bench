# Collective-Bench

Benchmarks HPX's hierarchical collectives (TCP, MPI and LCI parcelports)
against an MPI reference (OpenMPI 5.0.x `coll/tuned`) on SLURM clusters.

Both benchmarks cover `broadcast`, `reduce`, `scatter`, `gather`,
`all_gather`, `all_reduce`, `all_to_all`, `inclusive_scan` and
`exclusive_scan`; the HPX benchmark also covers `barrier`. Every iteration is
validated, and per-run statistics are appended to a semicolon-separated file
under `result/`.

Only the MPI benchmark's source is in this repo. The HPX benchmark is part of
upstream HPX (release `v2.0.0`); `compile_hpx.sh` clones and builds it.

## Layout

| Path | Purpose |
| --- | --- |
| `compile_hpx.sh` | Clone HPX `v2.0.0`, apply `patches/`, build the benchmark. |
| `compile_mpi.sh` | Build the MPI benchmark (`mpi/`). |
| `run.sh` | Submit all sweeps (HPX parcelports and MPI reference × node counts). |
| `hpx_tests.sbatch`, `mpi_tests.sbatch` | Full sweeps for HPX and MPI. |
| `hpx_quick_tests.sbatch`, `mpi_quick_tests.sbatch` | ~1 minute smoke tests on 2 nodes. |
| `patches/hpx-lci-scale.patch` | HPX fixes that make LCI work at 500+ localities. |

## Requirements

- `gcc/14.2.0` and `openmpi/5.0.5` (loaded by `module load` on rostam, medusa
  and buran; the scripts pick modules by hostname and abort on unknown hosts)
- CMake ≥ 3.16
- cxxopts (fetched automatically if not installed)

## Build

```
./compile_mpi.sh    # -> build/mpi/bin/benchmark_collectives_mpi
./compile_hpx.sh    # -> build/hpx/bin/benchmark_collectives_test
```

`compile_hpx.sh` only clones and configures if `hpx/` and `build/hpx/` don't
exist. To change HPX versions, edit `HPX_VERSION` and remove both first.

## Run

```
./run.sh                                      # everything: mpi, tcp, lci and ref at 1-16 nodes
./run.sh lci ref                              # only some targets (mpi, tcp, lci, ref)
sbatch --nodes=4 mpi_tests.sbatch --nodes=4   # one MPI reference sweep by hand
```

`--nodes` must be given to `sbatch` and to the script. The scripts default to
`--partition=buran`; pass `--partition=medusa` on medusa. `run.sh` picks the
partition by hostname.

Smoke test (all operations, one size, 2 nodes):

```
sbatch hpx_quick_tests.sbatch --parcelport=tcp    # or mpi, lci
sbatch mpi_quick_tests.sbatch
```

Sweep options for `hpx_tests.sbatch`: `--parcelport=<tcp|mpi|lci>`,
`--nodes=<n>`, `--rpn=<n>`, `--arities=<list>`, `--loop=<n>`.

Both sweeps use 32 ranks per node and sizes 1 to 65536 ints per rank. HPX runs
arities -1, 2 and 8; MPI runs algorithm 0 (OpenMPI's automatic choice) only.
To sweep specific algorithms, raise the counts in the `pairs` array of
`mpi_tests.sbatch`, which lists all algorithm IDs in its header.

## Notes

- OpenMPI's MCA names differ from the operation names: `bcast`, `allgather`,
  `allreduce`, `alltoall`, `scan`, `exscan`. An unmapped name is silently
  ignored.
- OpenMPI's `coll/han` outranks `coll/tuned` on multi-node runs, so the
  `coll_tuned_*` algorithm settings may not apply. Set
  `OMPI_MCA_coll_han_priority=0` for a tuned-only baseline.
- MPI latency is the slowest rank's time per iteration (`MPI_MAX` reduction
  after the timing loop). `MPIBENCH_DUMP_ITERS=<dir>` dumps raw per-rank times.
- The `mpi` parcelport runs with `hpx.parcel.mpi.multithreaded=0` because this
  cluster's OpenMPI/UCX can't provide `MPI_THREAD_MULTIPLE`.

## Output

```
result/hpx/<parcelport>/<localities>/<collective>/runtimes_<collective>_<variant>.txt
result/mpi/<ranks>/<collective>/<algorithm>/runtimes_<collective>_mpi.txt
```

Each file has a single header line. Columns:

```
MPI: collective;module;algorithm;nodes;ranks;rpn;size;warmup;iterations;mean;variance;stddev;min;max;median
HPX: collective;type;arity;nodes;localities;lpn;threads;size;warmup;cooldown;iterations;mean;variance;stddev;min;max;median
```

## CI

GitHub Actions builds the MPI benchmark, runs a smoke test on 2 ranks, and
lints (ShellCheck, `-Werror`, clang-format).

## License

Boost Software License 1.0 (see `LICENSE`).

## Contact

alexander.strack@ipvs.uni-stuttgart.de
