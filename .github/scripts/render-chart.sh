#!/usr/bin/env bash
# Lint and render one chart once per committed values file, for the Chart CI workflow.
#
#   .github/scripts/render-chart.sh charts/flame-node rendered/flame-node
#
# Value sets: the chart defaults (values.yaml) and every committed values_*.yaml next to it.
# Files in <chart>/ci/*.yaml are added to every set; they hold dummy values for required settings.
# Writes <out-dir>/<values-file-name>.yaml. Runs every set and fails at the end if any set failed.
# KUBE_VERSION (default 1.32.0, the oldest cluster) is passed to helm template --kube-version.
set -euo pipefail

chart=${1:?usage: render-chart.sh <chart-dir> <out-dir>}
out=${2:?usage: render-chart.sh <chart-dir> <out-dir>}
kube_version=${KUBE_VERSION:-1.32.0}

ci_values=()
for f in "$chart"/ci/*.yaml; do
  [[ -e $f ]] && ci_values+=(-f "$f")
done

sets=(values.yaml)
while IFS= read -r f; do
  sets+=("$(basename "$f")")
done < <(git ls-files -- "$chart/values_*.yaml" | sort)

# update, not build: Chart.lock is gitignored, so Chart.yaml is the source of truth
helm dependency update "$chart"
mkdir -p "$out"

failed=()
for set in "${sets[@]}"; do
  args=(-f "$chart/$set" "${ci_values[@]}")
  echo "::group::$chart with $set"
  ok=true
  helm lint --strict "$chart" "${args[@]}" || ok=false
  helm template ci "$chart" --namespace ci --kube-version "$kube_version" "${args[@]}" \
    > "$out/$set" || ok=false
  echo "::endgroup::"
  if [[ $ok == true ]]; then
    echo "$chart with $set: $(grep -c '^kind:' "$out/$set") resources"
  else
    echo "::error title=$chart with $set::helm lint or helm template failed"
    failed+=("$set")
  fi
done

if (( ${#failed[@]} )); then
  echo "Failed value sets for $chart: ${failed[*]}" >&2
  exit 1
fi
