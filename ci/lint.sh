#!/bin/bash
# Lint gate: verify Go source and Bazel BUILD files are correctly formatted.

set -eux

env GO111MODULE=on

. "$(dirname "$0")/buildifier.sh"

gocount=$(git ls-files | grep '.go$' | grep -v 'bindata_assetfs.go$' | grep -v 'bindatafs.go$' | grep -v 'pb.go$' | grep -v 'bindata.go$' | grep -v 'pb.gw.go$' | xargs gofmt -e -l -s | wc -l)
if [ "$gocount" -gt 0 ]; then
  echo "Some Go files are not formatted. Check your formatting!"
  exit 1
fi

# Let buildifier's own exit status decide: piping it to wc hid both unformatted
# files and a missing binary.
if ! git ls-files | grep -E '(^|/)BUILD(\.bazel)?$' | xargs "$BUILDIFIER" -mode=check; then
  echo "Some BUILD files are not formatted. Run make fmt"
  exit 1
fi
