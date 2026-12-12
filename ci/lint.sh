#!/bin/bash
# Lint gate: verify Go source and Bazel files are correctly formatted.

set -eux

env GO111MODULE=on

gocount=$(git ls-files | grep '.go$' | grep -v 'bindata_assetfs.go$' | grep -v 'bindatafs.go$' | grep -v 'pb.go$' | grep -v 'bindata.go$' | grep -v 'pb.gw.go$' | xargs gofmt -e -l -s | wc -l)
if [ "$gocount" -gt 0 ]; then
  echo "Some Go files are not formatted. Check your formatting!"
  exit 1
fi

# buildifier comes from the buildifier_prebuilt module, so the version is pinned
# in MODULE.bazel and nothing has to be installed first.
if ! bazel run //:buildifier.check; then
  echo "Some Bazel files are not formatted. Run make fmt"
  exit 1
fi
