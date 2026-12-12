# AGENTS.md

Guidance for AI coding agents (Claude Code, Cursor, etc.) working in this repository.

## Repository Structure

Monorepo — all microservices, protobufs, and shared code live in a single repository.

- `pb/` — All protobuf definitions and generated code.
- `pkg/` — Go implementations of proto services.
- `services/` — Entrypoints for deployable microservices.
- `cmd/` — Standalone command-line tools.
- `ci/` — CI/CD scripts.
- `deploy/` — Kubernetes manifests (Kustomize bases/overlays).
- `tools/` — Tool versioning and helper scripts.
- `ssl/` — Local self-signed certificates (never commit private keys).

## Build, Test & Lint Commands

- **Build all services**: `make build` or `bazel build :build_all`
- **Run all tests**: `make test` or `bazel test //...`
- **Run single test**: `bazel test --config=race --verbose_failures --test_output=errors //pkg/path:target_test`
- **Format code**: `make fmt`
- **Generate protos**: `make link`
- **Update BUILD files**: `make gazelle`
- **Push images**: `make push`
- **Deploy to k8s**: `make deploy`

## Protobufs

- Place all proto files under `pb/`.
- Generated code is **not** checked in — Bazel builds it, and only the `.proto`
  and `BUILD.bazel` are tracked. Never edit generated files.
- `make link` copies the Bazel-generated Go into `pb/` so editors and plain `go`
  tooling can resolve it; `make unlink` removes the copies again. `make tidy`
  wraps both around `go mod tidy`.

## Bazel

- Use `make gazelle` to generate/update all `BUILD.bazel` files.
- Every new service and package must have corresponding Bazel build rules.
- Prefer auto-generation; do not check in hand-written `BUILD.bazel` files unless necessary.

## Services

Each new service must have:

- Proto definition in `pb/<service>/<service>.proto`
- Implementation in `pkg/<service>/server/server.go`
- Entrypoint in `services/<service>/main.go`
- Kubernetes manifests in `deploy/<service>/base/`
- Aggregation in the root `BUILD` file

See the scaffold pattern in `README.md` for full details.

## Testing

- All code must have tests. Use table-driven tests with descriptive names.
- Write comprehensive unit tests for all implementations.
- Run `make test` before submitting changes.
- Run an individual package test with `bazel test --config=race --verbose_failures --test_output=errors //pkg/path:target_test`.

## Code Style

- Follow Go standard formatting with `gofmt -s`.
- Organize imports with `goimports`.
- Format Bazel files with `buildifier`.
- Error handling: return typed gRPC errors (`status.Error(codes.InvalidArgument, ...)`) for validation.
- Package naming: use domain-oriented packages under `pkg/`.
- Proto implementation: shared services in `pkg/`, service-specific in `services/{name}/pkg/`.

## Certificates

- Run `make certs` to generate a self-signed cert into `ssl/` for local use.
- `ssl/` is gitignored — never commit private keys.

## Docker & Deployment

- Use Bazel rules (`oci_push`, etc.) for building and pushing images.
- Do not use the deprecated `rules_docker` for new code.
- Use `make push` and `make deploy` for CI/CD flows.

## Swagger / OpenAPI

- Expose Swagger JSON at `/swagger.json` for each service.
- Expose interactive Scalar docs at `/docs/` via `pkg/openapi.Mount` (CDN-backed; air-gapped envs should embed assets).
- Prefer `openapi_naming_strategy=simple` and explicit `openapiv2_schema` / field options so model names stay readable.
- Use the `gateway_grpc_library` and `gateway_openapiv2_compile` Bazel rules for OpenAPI generation.
