#!/usr/bin/env bash
# Submit one job per (benchmark, node count) for 1, 2, 4, 8 and 16 nodes:
# hpx_tests.sbatch for each HPX parcelport, and mpi_tests.sbatch for the MPI
# reference ("ref").
# Usage: ./run.sh [mpi|tcp|lci|ref ...]   (default: all four)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
targets=("$@")
[[ ${#targets[@]} -eq 0 ]] && targets=(mpi tcp lci ref)

# Select the SLURM partition by hostname (the sbatch scripts default to buran).
# rostam1 is only the login node, so it maps to buran.
case "$(hostname)" in
    rostam1*)
        partition=buran
        ;;
    medusa*)
        partition=medusa
        ;;
    buran*)
        partition=buran
        ;;
    *)
        echo "ERROR: unknown host $(hostname), cannot select SLURM partition" >&2
        exit 1
        ;;
esac

for target in "${targets[@]}"; do
    case "$target" in
        mpi|tcp|lci|ref) ;;
        *) echo "ERROR: unknown target '$target' (expected mpi, tcp, lci or ref)" >&2; exit 1 ;;
    esac
    for nodes in 1 2 4 8 16; do
        echo "Submitting $target nodes=$nodes"
        if [[ "$target" == "ref" ]]; then
            sbatch --nodes="$nodes" \
                   --partition="$partition" \
                   --job-name="mpi_ref_n${nodes}" \
                   "${ROOT}/mpi_tests.sbatch" --nodes="$nodes"
        else
            # The 16-node HPX sweeps outlast hpx_tests.sbatch's default 2-day limit.
            time_limit=()
            [[ "$nodes" -eq 16 ]] && time_limit=(--time=3-00:00:00)
            sbatch --nodes="$nodes" \
                   --partition="$partition" \
                   --job-name="hpx_${target}_n${nodes}" \
                   ${time_limit[@]+"${time_limit[@]}"} \
                   "${ROOT}/hpx_tests.sbatch" \
                   --parcelport="$target" --nodes="$nodes"
        fi
    done
done
