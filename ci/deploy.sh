#!/bin/bash
# Deploy the helloworld service to Kubernetes.
#
# Pushes the multi-arch image index and applies a Kustomize overlay pinned to
# its @sha256 digest, so rollouts are reproducible.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PUSH_TARGET="//services/helloworld:push"
IMAGE_INDEX="//services/helloworld:image_index"
DIGEST_TARGET="${IMAGE_INDEX}.digest"  # rules_oci derives this from the index
IMAGE_REPO="ghcr.io/esurdam/go-grpc-bazel-example/services/helloworld"
OVERLAY_DIR="deploy/helloworld/overlays/live"

command -v kubectl >/dev/null || { echo "deploy: kubectl not found on PATH" >&2; exit 1; }

# 1. Build the index and read its digest. Content-addressed, so it matches
#    what gets pushed.
bazel build "$IMAGE_INDEX" "$DIGEST_TARGET"
DIGEST_FILE="$(bazel cquery --output=files "$DIGEST_TARGET" 2>/dev/null | head -1)"
if [ ! -s "${DIGEST_FILE:-}" ]; then
  echo "deploy: could not locate the digest file for $DIGEST_TARGET" >&2
  exit 1
fi
DIGEST="$(cat "$DIGEST_FILE")"
if [[ "$DIGEST" != sha256:* ]]; then
  echo "deploy: unexpected digest '$DIGEST' in $DIGEST_FILE" >&2
  exit 1
fi

# 2. Push the multi-arch index (SHA-tagged via :stamped).
bazel run "$PUSH_TARGET"

# 3. Generate the (gitignored) overlay pinned to the digest, with the git commit
#    recorded as an annotation for traceability.
GIT_SHA="$(git rev-parse --short HEAD)"
mkdir -p "$OVERLAY_DIR"
cat > "$OVERLAY_DIR/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

resources:
  - ../../base

images:
  - name: ${IMAGE_REPO}
    digest: ${DIGEST}

commonAnnotations:
  app.kubernetes.io/version: "${GIT_SHA}"
EOF

# 4. Render as a self-check (fails fast if the overlay is invalid), then apply.
echo "deploy: rendering ${IMAGE_REPO}@${DIGEST} (commit ${GIT_SHA})"
kubectl kustomize "$OVERLAY_DIR"
kubectl apply -k "$OVERLAY_DIR"
