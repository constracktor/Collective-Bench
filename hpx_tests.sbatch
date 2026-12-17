#!/bin/bash
#SBATCH --job-name=hpx_collectives          # Job name
#SBATCH --nodes=1                 # Overridden at submission time via --nodes=
#SBATCH --ntasks-per-node=32        # Default: 16 tasks per node
#SBATCH --cpus-per-task=1           # 1 core per task (32 tasks/node fits medusa's 40 and buran's 48 cores/node; 2 fits neither)
#SBATCH --time=2-00:00:00           # Time limit (d-hh:mm:ss); scaled for loop=10 (~10x the single-pass runtime), still under buran's 3-day partition cap
#SBATCH --partition=buran         # Specify partition
#SBATCH --output=logs/output_%j.log      # Standard output log
#SBATCH --error=logs/error_%j.log        # Error log file
set -uo pipefail

case "$(hostname)" in
    rostam1*|medusa*|buran*)
        module load gcc/14.2.0
        module load openmpi/5.0.5
        ;;
    *)
        echo "ERROR: unknown host $(hostname), cannot load modules" >&2
        exit 1
        ;;
esac

executable="$(pwd)/build/hpx/bin/benchmark_collectives_test"
# Every collective except barrier (size-independent, so no size sweep).
pairs=("broadcast" "reduce" "all_reduce" "exclusive_scan" "inclusive_scan" "scatter" "gather" "all_gather" "all_to_all")
sizes=(1 4 16 64 256 1024 4096 16384 65536)
export PMIX_MCA_gds=hash

# Force UCX's eager path: above the default rendezvous threshold every small
# all_to_all message triggers its own RDMA registration (29 s/iteration at 256
# ranks vs 2.1 s at 128; ~7-8x faster with this).
export UCX_RNDV_THRESH=1048576

parcelport=mpi  # default; override with --parcelport=<tcp|mpi|lci>
nodes=1         # default; override with --nodes=<n>
rpn=32          # default; override with --rpn=<n> (also pass --ntasks-per-node=<n> to sbatch itself)
arities=(-1 2 8)  # default; override with --arities=<comma-separated list, e.g. 4,8,16>
loop=""         # default depends on parcelport (see below); override with --loop=<n>
for arg in "$@"; do
    case "$arg" in
        --parcelport=*) parcelport="${arg#--parcelport=}" ;;
        --nodes=*)      nodes="${arg#--nodes=}" ;;
        --rpn=*)        rpn="${arg#--rpn=}" ;;
        --arities=*)    IFS=',' read -ra arities <<< "${arg#--arities=}" ;;
        --loop=*)       loop="${arg#--loop=}" ;;
        *) echo "WARNING: unknown argument '$arg'" >&2 ;;
    esac
done
# lci repeats each step twice as often as mpi/tcp: crashes at 256+ ranks lose
# some steps per pass, so extra repeats recover coverage.
if [ -z "$loop" ]; then
    if [ "$parcelport" = "lci" ]; then
        loop=20
    else
        loop=10
    fi
fi
echo "Using parcelport: $parcelport, nodes: $nodes, rpn: $rpn, arities: ${arities[*]}, loop: $loop"
iterations=10

# mpi parcelport: disable MPI_THREAD_MULTIPLE (unsupported here, falls back to a
# slow transport); no cost with one worker thread per locality.

# lci: each device opens one QP per remote rank. HPX defaults to 2 devices and
# LCI adds an unused default device, so QPs run out (~500/process) at 8 nodes.
# One device (ndevices=1 below) and no default device gives 1 QP per peer.
export LCI_ATTR_ALLOC_DEFAULT_DEVICE=0

# lci's shared receive queue has 4096 slots, too few at 256+ ranks (receivers
# NAK, senders hit IBV_WC_RETRY_EXC_ERR). LCI clamps this to the HCA maximum.
export LCI_ATTR_NET_MAX_RECVS=65536

# Per-step time limit by size: 16384/65536 are legitimately slow for
# all_gather/all_to_all at 256+ ranks (~4 and ~17 min), not hangs.
step_time_for_size() {
    case "$1" in
        65536) echo "0:20:00" ;;
        16384) echo "0:08:00" ;;
        *)     echo "0:02:00" ;;
    esac
}

execute_task() {
  local task_name=$1
  shift
  local sizes=("$@")

  for arity in "${arities[@]}"; do
    for test_size in "${sizes[@]}"; do
        for (( j=0; j<loop; j++ )); do
            srun --mpi=pmix --time="$(step_time_for_size "$test_size")" --cpu-bind=none \
                -N "$nodes" --ntasks-per-node "$rpn" -c 1 \
                "$executable" --arity="$arity" --lpn="$rpn" --operation="$task_name" \
                --test_size="$test_size" --iterations="$iterations" \
                --warmup_iterations=3 --cooldown_iterations=3 \
                --hpx:ini=hpx.parcel.tcp.enable=0 \
                --hpx:ini=hpx.parcel.mpi.enable=0 \
                --hpx:ini=hpx.parcel.lci.enable=0 \
                --hpx:ini=hpx.parcel."$parcelport".enable=1 \
                --hpx:ini=hpx.parcel.bootstrap="$parcelport" \
                --hpx:ini=hpx.parcel."$parcelport".priority=1000 \
                --hpx:ini=hpx.parcel.mpi.multithreaded=0 \
                --hpx:ini=hpx.parcel.lci.ndevices=1
        done
    done
  done
}

for operation in "${pairs[@]}"; do
  execute_task "$operation" "${sizes[@]}"
done
