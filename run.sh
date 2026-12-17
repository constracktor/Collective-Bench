#!/usr/bin/env bash
# Submit one hpx_tests.sbatch job per (parcelport, node count) for 1, 2, 4, 8
# and 16 nodes. Does not submit the MPI reference sweep (mpi_tests.sbatch).
# lci runs at the same node counts as the others thanks to
# patches/hpx-lci-scale.patch.
# Usage: ./run.sh [parcelport...]   (default: mpi tcp lci)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
parcelports=("$@")
[[ ${#parcelports[@]} -eq 0 ]] && parcelports=(mpi tcp lci)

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

for parcelport in "${parcelports[@]}"; do
    case "$parcelport" in
        mpi|tcp|lci) ;;
        *) echo "ERROR: unknown parcelport '$parcelport' (expected mpi, tcp or lci)" >&2; exit 1 ;;
    esac
    for nodes in 1 2 4 8 16; do
        # The 16-node sweeps outlast hpx_tests.sbatch's default 2-day limit.
        time_limit=()
        [[ "$nodes" -eq 16 ]] && time_limit=(--time=3-00:00:00)
        echo "Submitting HPX parcelport=$parcelport nodes=$nodes"
        sbatch --nodes="$nodes" \
               --partition="$partition" \
               --job-name="hpx_${parcelport}_n${nodes}" \
               ${time_limit[@]+"${time_limit[@]}"} \
               "${ROOT}/hpx_tests.sbatch" \
               --parcelport="$parcelport" --nodes="$nodes"
    done
done
