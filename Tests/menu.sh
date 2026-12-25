set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
units=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then units+=("$file"); fi
done
xcrun swiftc -swift-version 5 "${units[@]}" Tests/Menu/main.swift -o "$scratch/DoxieChecks"
"$scratch/DoxieChecks" "$PWD/Resources" | tee "$scratch/results.log"
grep -q 'PASS back to normal size' "$scratch/results.log"
! grep -q FAIL "$scratch/results.log"
