#!/bin/bash
# platform_folders_check.sh -- enforce STILL.md's platform folder and #if guard rules.
#
# Checks:
#   1. Every .swift file under Sources/Pad/ has an #if containing !targetEnvironment(macCatalyst)
#      before its first `import`.
#   2. Every .swift file under Sources/Still/Mac/ has an #if targetEnvironment(macCatalyst)
#      (without negation) before its first `import`.
#   3. No file named Pad* exists under Sources/ outside Sources/Pad/.
set -euo pipefail

here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
src="$here/Sources"
failures=0

check_header_guard() {
    local file=$1
    local mode=$2
    local rel=${file#"$src"/}
    local line
    local found=0
    while IFS= read -r line; do
        # Stop at the first import statement.
        if [[ "$line" =~ ^[[:space:]]*(public[[:space:]]+|internal[[:space:]]+|private[[:space:]]+|fileprivate[[:space:]]+|@testable[[:space:]]+)?import[[:space:]] ]]; then
            break
        fi
        if [[ "$mode" == "pad" ]]; then
            if [[ "$line" =~ ^[[:space:]]*#if.*!targetEnvironment\(macCatalyst\) ]]; then
                found=1
                break
            fi
        else
            if [[ "$line" =~ ^[[:space:]]*#if[[:space:]] ]] && [[ "$line" == *"targetEnvironment(macCatalyst)"* ]] && [[ "$line" != *"!targetEnvironment(macCatalyst)"* ]]; then
                found=1
                break
            fi
        fi
    done < "$file"

    if [[ $found -eq 0 ]]; then
        if [[ "$mode" == "pad" ]]; then
            echo "FAIL [Sources/Pad guard]: $rel is missing an #if with !targetEnvironment(macCatalyst) before its first import" >&2
        else
            echo "FAIL [Sources/Still/Mac guard]: $rel is missing an #if targetEnvironment(macCatalyst) before its first import" >&2
        fi
        failures=$((failures + 1))
    fi
}

# 1. Sources/Pad/**/*.swift
if [[ -d "$src/Pad" ]]; then
    while IFS= read -r -d '' file; do
        check_header_guard "$file" "pad"
    done < <(find "$src/Pad" -type f -name '*.swift' -print0 | sort -z)
fi

# 2. Sources/Still/Mac/**/*.swift
if [[ -d "$src/Still/Mac" ]]; then
    while IFS= read -r -d '' file; do
        check_header_guard "$file" "mac"
    done < <(find "$src/Still/Mac" -type f -name '*.swift' -print0 | sort -z)
fi

# 3. Pad* files outside Sources/Pad/
while IFS= read -r -d '' file; do
    rel=${file#"$src"/}
    case "$rel" in
        Pad/*) continue ;;
        # Upstream legacy filename shared by both Mac Catalyst and iPad; keep in place to avoid merge conflicts.
        Features/Develop/PadDevelopPage.swift) continue ;;
    esac
    echo "FAIL [Pad prefix outside Sources/Pad]: $rel" >&2
    failures=$((failures + 1))
done < <(find "$src" -type f -name 'Pad*' -print0 | sort -z)

if [[ $failures -gt 0 ]]; then
    echo "platform_folders_check: FAILED ($failures issue(s))" >&2
    exit 1
fi

echo "platform_folders_check: PASS"
