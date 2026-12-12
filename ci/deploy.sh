#!/bin/bash
# Deploy the helloworld service to Kubernetes.
#
# Pushes the multi-arch image index, reads its immutable @sha256 digest from the
# digest target rules_oci generates, writes a Kustomize overlay pinned to that
# digest, and applies it. Deploying by digest (not a mutable tag) makes rollouts
# reproducible.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PUSH_TARGET="//services/helloworld:push"
IMAGE_INDEX="//services/helloworld:image_index"
# rules_oci derives [name].digest from every oci_image/oci_image_index target.
DIGEST_TARGET="${IMAGE_INDEX}.digest"
IMAGE_REPO="ghcr.io/esurdam/go-grpc-bazel-example/services/helloworld"
OVERLAY_DIR="deploy/helloworld/overlays/live"

command -v kubectl >/dev/null || { echo "deploy: kubectl not found on PATH" >&2; exit 1; }

# 1. Build the multi-arch index and read its digest.
#    rules_oci exposes the index digest as its own target, so ask Bazel for the
#    value instead of parsing the OCI layout's index.json by hand. The digest is
#    content-addressed, so it is identical to what gets pushed.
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
