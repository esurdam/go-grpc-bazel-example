#!/bin/bash
# Formats all Go and Bazel files in place. Run it before pushing; ci/lint.sh
# checks the same things and fails if this was skipped.

set -eu
. "$(dirname "$0")/buildifier.sh"

echo "Checking go formatting..."
gofiles=$(git ls-files | grep '.go$' | grep -v 'pb.go$' | grep -v 'pb.gw.go$')
gofmtfiles=$(echo $gofiles | xargs gofmt -e -l -s )
for i in ${gofmtfiles[@]}; do
    echo "formatting $i"
    gofmt -w -s "${i}"
done

echo "Checking goimports formatting..."
goimpfiles=$(echo $gofiles | xargs goimports -e -l )
for i in ${goimpfiles[@]}; do
    echo "formatting $i"
    goimports -w "${i}"
done

git ls-files | grep -E '(^|/)(BUILD(\.bazel)?|WORKSPACE|.*\.bzl)$' | xargs "$BUILDIFIER" -mode=fix --lint=fix
