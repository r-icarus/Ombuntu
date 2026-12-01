#!/usr/bin/env bash
# Build and run the Omarchy-4 Phase 0 spike in rootless podman. The host is not
# modified: no packages, no PPAs, no systemd units. Results land in ./out/.
#
#   ./run.sh            # default: pass /dev/dri through. Needed because aquamarine
#                       # requires a DRM render node (dmabuf feedback) to nest.
#                       # Render-node access only: no KMS, nothing installed/changed.
#   ./run.sh --gpuless  # no device passthrough; the compositor checks fail by
#                       # design, the QML syntax scan + binary inventory still run.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
DEV=(--device /dev/dri --group-add keep-groups)
if [[ "${1:-}" == "--gpuless" ]]; then
  DEV=()
  echo "== mode: GPU-less (software GL; compositor checks expected to fail) =="
else
  echo "== mode: render-node passthrough (--device /dev/dri) =="
fi
echo "== build (log: out/build.log) =="
podman build --ulimit nofile=1024:524288 -t ombuntu-spike-omarchy4 -f Containerfile . 2>&1 | tee out/build.log
echo "== run (log: out/run.log) =="
podman run --rm --name ombuntu-spike-omarchy4 \
  --userns=keep-id:uid=1000,gid=1000 \
  --security-opt seccomp=unconfined --security-opt label=disable \
  --shm-size=512m "${DEV[@]}" \
  -v "$PWD/out:/out:Z" \
  ombuntu-spike-omarchy4 2>&1 | tee out/run.log
echo "== report: $(pwd)/out/report.md =="
