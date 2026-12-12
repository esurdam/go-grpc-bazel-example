#!/bin/bash
# Prints the path to buildifier, installing it first if it isn't already there.
# Sourced by ci/lint.sh and ci/build-fmt.sh so both agree on the version.

set -eu

# Upstream moved to bazel-contrib; keep the /vN in the path matching the tag.
BUILDIFIER_VERSION="v10.2.0"

BUILDIFIER="$(command -v buildifier || true)"
if [ -z "$BUILDIFIER" ]; then
  # Pin GOBIN so we know where it landed, whatever the environment sets.
  GOBIN="$(go env GOPATH)/bin" go install "github.com/bazel-contrib/buildtools/v10/buildifier@${BUILDIFIER_VERSION}"
  BUILDIFIER="$(go env GOPATH)/bin/buildifier"
fi
