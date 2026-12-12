# go-grpc-bazel-example

[![Go Reference](https://pkg.go.dev/badge/github.com/esurdam/go-grpc-bazel-example.svg)](https://pkg.go.dev/github.com/esurdam/go-grpc-bazel-example)
[![Go Report Card](https://goreportcard.com/badge/github.com/esurdam/go-grpc-bazel-example)](https://goreportcard.com/report/github.com/esurdam/go-grpc-bazel-example)
[![codecov](https://codecov.io/gh/esurdam/go-grpc-bazel-example/branch/main/graph/badge.svg)](https://codecov.io/gh/esurdam/go-grpc-bazel-example)
[![test](https://github.com/esurdam/go-grpc-bazel-example/actions/workflows/go.yml/badge.svg)](https://github.com/esurdam/go-grpc-bazel-example/actions/workflows/go.yml)
[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/esurdam/go-grpc-bazel-example/blob/main/LICENSE)

## Project Overview

This repository demonstrates a modern monorepo setup for building scalable gRPC microservices in Go, using Bazel for reproducible builds and dependency management. It provides a reference architecture for teams looking to:
- Share protobuf definitions and implementations across services
- Use Bazel for fast, hermetic builds and CI/CD
- Integrate gRPC, REST (via grpc-gateway), and OpenAPI/Swagger documentation
- Deploy services to Kubernetes and container registries

The example service, `helloworld`, showcases the recommended project structure, build rules, and development workflow.

## Features

- **Monorepo structure** for multiple Go microservices
- **gRPC** and **grpc-gateway** for both gRPC and RESTful APIs
- **Bazel** for fast, reproducible builds and dependency management
- **Protobuf** definitions and code generation
- **OpenAPI/Swagger** documentation generation
- **Docker/OCI** image builds and publishing
- **Kubernetes** deployment manifests and scripts
- **CI/CD** with GitHub Actions

## Quickstart

Follow these steps to get the example service running locally:

1. **Install Prerequisites**
   - [Go](https://golang.org/doc/install) (>= 1.27)
   - [Bazel](https://docs.bazel.build/versions/master/install.html) (tested with 9.3.3)
   - [Docker](https://www.docker.com/) (optional, for container builds)

2. **Clone the Repository**
   ```bash
   git clone https://github.com/esurdam/go-grpc-bazel-example.git
   cd go-grpc-bazel-example
   ```

3. **Generate Protobuf and Build Files**
   ```bash
   make link      # Generates protobuf Go code for local development (optional)
   ```

4. **Run Tests**
   ```bash
   make test
   ```

5. **Run the Example Service Locally**
   - Generate self-signed TLS certificates into `ssl/` (gitignored):
     ```bash
     make certs
     ```
   - Start the service:
     ```bash
     bazel run //services/helloworld:helloworld -- -http-port 4443 -cert $(pwd)/ssl/cert.pem -key $(pwd)/ssl/key.pem
     ```
   - Test with cURL:
     ```bash
     curl -X POST -k https://localhost:4443/v1/greeter -d '{"name": "TestName"}'
     ```

6. **View Swagger/OpenAPI Docs**
   - Interactive UI: [https://localhost:4443/docs/](https://localhost:4443/docs/)
   - Raw spec: [https://localhost:4443/swagger.json](https://localhost:4443/swagger.json)

_For more details, see the sections below._

## Project Layout

```
.github/     # github Action CI configs
ci/          # contains ci/automation scripts
cmd/         # command line tool entrypoints
deploy/      # kustomize manifests for kubernetes deployment
pb/          # contains all proto definitions and gen output
pkg/         # contains proto implementations
services/    # entrypoints for kubernetes defined microservices
tools/       # tool versioning
BUILD        # root bazel BUILD definitions; aggregates services
MODULE.bazel # bazel module + external deps (bzlmod)
```

## Requirements

- Go (>= 1.27)
- Bazel (tested with 9.3.3)

## Development Workflow

### Creating a New Service

1. Create proto file and define types/service:
   ```bash
   touch pb/helloworld/helloworld.proto # Add definitions to this file
   ```
2. Generate `BUILD.bazel` files and add generated files locally:
   ```bash
   make gazelle
   make link
   ```
3. Implement proto service in `pkg`:
   ```bash
   mkdir -p pkg/helloworld/server
   touch pkg/helloworld/server/server.go
   ```
4. Create service entrypoint in `services`:
   ```bash
   mkdir services/helloworld
   touch services/helloworld/main.go
   ```
5. Define the kubernetes manifests in `deploy/<service>/base`:
   ```bash
   mkdir -p deploy/helloworld/base
   # add deployment.yaml, service.yaml and kustomization.yaml
   ```
6. Add the service definition to aggregate rule in `BUILD`.

Example service scaffold:
```
project   
│
└───deploy
│   └───helloworld
│       └───base
│           │   deployment.yaml
│           │   service.yaml
│           │   kustomization.yaml
│
└───pb
│   └───helloworld
│       │   helloworld.proto
│   
└───pkg
│   └───helloworld
│       └───server
│           │   server.go
|
└───services
│   └───helloworld
│       │   main.go
|
```

### Generating BUILD Files

Run `make gazelle` to generate/update BUILD files (which include test and binaries). This also updates `MODULE.bazel` with required deps. BUILD.bazel files located in pb directory will contain grpc rules.

### Generating Proto Files

Use JetBrains/VSCode plugin to handle the Bazel workspace to not require local files for development. 

Generated files don't necessarily need to be checked in to repo. Bazel will handle generating the pb file during build. 

It is generally a good idea to track changes to pb in repo.

```bash
make link
```

### Testing

To run all tests:

```bash
make test
```

Test individual package:

```bash
bazel test --@rules_go//go/config:race \
  --verbose_failures \
  --test_output=errors \
  //pkg/helloworld/server:server_test
```

Tests can also be aggregated into test groups to be tested at once.

### Running Locally

Generate a self-signed certificate (cert.pem & key.pem) to run services locally. Required for multiplexing grpc/http2 over single port.

```bash
make certs
```

The cert is ECDSA P-256 and the server requires TLS 1.3, which is what puts Go's
hybrid post-quantum key exchange (X25519MLKEM768) on the wire by default. Check
it with:

```bash
openssl s_client -connect localhost:4443 -CAfile ssl/cert.pem </dev/null 2>/dev/null | grep "Negotiated TLS1.3 group"
```

Use bazel to run the service
```bash
bazel run //services/helloworld:helloworld -- -http-port 4443 -cert $(pwd)/ssl/cert.pem -key $(pwd)/ssl/key.pem
```

Then we use cURL to send HTTP requests

```bash
curl -X POST -k https://localhost:4443/v1/greeter -d '{"name": "TestName"}'
```

The gRPC side is registered for server reflection, so `grpcurl` needs no local
copy of the `.proto`:

```bash
grpcurl -cacert ssl/cert.pem localhost:4443 list
grpcurl -cacert ssl/cert.pem -d '{"name": "TestName"}' localhost:4443 helloworld.Greeter/SayHello
```

You can view the interactive docs at [https://localhost:4443/docs/](https://localhost:4443/docs/) or the raw swagger at [https://localhost:4443/swagger.json](https://localhost:4443/swagger.json)

Or use the client:
With the server running, you can test command line tools from `cmd`.
```bash
$ bazel run //cmd/helloworld-client -- \
    --name "Beutiful" \
    --server-addr localhost:4443 \
    --ca-cert $(pwd)/ssl/cert.pem

INFO: Analyzed target //cmd/helloworld-client:helloworld-client (0 packages loaded, 0 targets configured).
INFO: Found 1 target...
Target //cmd/helloworld-client:helloworld-client up-to-date:
  bazel-bin/cmd/helloworld-client/helloworld-client_/helloworld-client
INFO: Elapsed time: 0.365s, Critical Path: 0.00s
INFO: 1 process: 1 internal.
INFO: Build completed successfully, 1 total action
INFO: Running command line: bazel-bin/cmd/helloworld-client/helloworld-client_/helloworld-client --name 'Beutiful' --server-addr localhost:4443 --cert ...
INFO: Build completed successfully, 1 total action

2022/10/22 18:03:59 message:"Hello Beutiful!"
```

### Running with Docker

```
oci_load(
    name = "load",
    # Use the image built for the target platform
    image = ":transitioned_image",
    repo_tags = ["ghcr.io/esurdam/go-grpc-bazel-example/cmd/helloworld-client:latest"],
)
```

For example, to load tarball with current architecture:
```bash
bazel run //services/helloworld:load

# Run the loaded image
docker run --rm -v $(pwd)/ssl:/ssl -p 4443:4443 ghcr.io/esurdam/go-grpc-bazel-example/services/helloworld:latest --http-port 4443 --cert /ssl/cert.pem --key /ssl/key.pem
```

arch example:
```bash
 bazel run \
  --platforms=@rules_go//go/toolchain:linux_amd64 \
  --cpu=k8 \
  //services/helloworld:load
```

## Swagger + JSON Gateway

Services may utilize `grpc-gateway` for a JSON-to-GRPC proxy. This is autogenerated with the `gateway_grpc_library` rule. Swagger json is autogenerated via the `gateway_openapiv2_compile` rule.

```
load("@rules_proto_grpc_grpc_gateway//:defs.bzl", "gateway_grpc_library", "gateway_openapiv2_compile")

gateway_grpc_library(
    name = "helloworld_gateway_proto",
    importpath = "github.com/esurdam/go-grpc-bazel-example/pb/helloworld",
    protos = [":helloworld_proto"],
    visibility = ["//visibility:public"],
)

gateway_openapiv2_compile(
    name = "helloworld_openapi_swagger",
    protos = [":helloworld_proto"],
    visibility = ["//visibility:public"],
)
```

Services can then use the `embed` rule to embed the `swagger.json` compiled output.

View the `genrule` in [BUILD.bazel](services/helloworld/BUILD.bazel)

```
//go:embed helloworld_openapi_swagger.json
var Data []byte
```

Services can then expose the `swagger.json` file and an interactive docs UI:

```go
openapi.Mount(mux, Data, "Helloworld API")
```

`pkg/openapi` serves Scalar API Reference at `/docs/` (CDN-backed, pinned jsDelivr
build) pointed at your embedded spec. `/docs` redirects to `/docs/`. The CDN keeps
binaries small; air-gapped deployments should vendor Scalar assets instead.

## Deployment

### Pushing to Container Registry

Used to deploy a service to the container registry.

Each service contains an `oci_push` rule. It pushes `:image_index` — a multi-arch image index (manifest list covering `linux/amd64` and `linux/arm64`) — tagged by git commit via `:stamped`.

```
oci_push(
    name = "push",
    image = ":image_index",
    remote_tags = ":stamped",
    repository = "ghcr.io/esurdam/go-grpc-bazel-example/cmd/helloworld-client",
    visibility = ["//visibility:public"],
)
```

To push an individual service (where version is the container label):

Iterates through all `:push` targets and pushes to the container registry.
```bash
make push
```

e.g.
```bash
bazel run \
  --cpu=k8 \
  //services/helloworld:push
```

See [ci/push-service.sh](ci/push-service.sh)

### Kubernetes Deployment

Both [rules_docker](https://github.com/bazelbuild/rules_docker) and [rules_k8s](https://github.com/bazelbuild/rules_k8s) are deprecated/archived with no official successor, so there is no `k8s_deploy` rule. The pattern that replaced them is Bazel builds and pushes the image while Kustomize applies the manifests: `make deploy` pushes the multi-arch index, reads its immutable `@sha256` digest from the `:image_index.digest` target rules_oci generates, renders a [Kustomize](https://kustomize.io/) overlay pinned to that digest, and applies it with `kubectl apply -k`. Deploying by digest (rather than a moving tag) keeps rollouts reproducible. For larger fleets, [rules_gitops](https://github.com/adobe/rules_gitops) is the maintained ruleset in this space, though it integrates with [rules_img](https://github.com/bazel-contrib/rules_img) rather than rules_oci.

Manifests live in `deploy/<service>/base`; the digest-pinned overlay is generated at deploy time. Requires `kubectl`.

Create a TLS secret before the first deploy (the Deployment mounts `helloworld-tls` at `/etc/tls` and probes `HTTPS /healthz`):

```bash
kubectl create secret tls helloworld-tls --cert=ssl/cert.pem --key=ssl/key.pem
make deploy
```

See [ci/deploy.sh](ci/deploy.sh) and [deploy/helloworld/base](deploy/helloworld/base)

## Useful Links

**Quality reports**

- [pkg.go.dev](https://pkg.go.dev/github.com/esurdam/go-grpc-bazel-example)
- [Go Report Card](https://goreportcard.com/report/github.com/esurdam/go-grpc-bazel-example)
- [Codecov](https://app.codecov.io/gh/esurdam/go-grpc-bazel-example)

**GRPC**

- [grpc-gateway](https://github.com/grpc-ecosystem/grpc-gateway)

**Bazelbuild rules**

- [bazel central registry](https://registry.bazel.build)
- [rules_oci](https://github.com/bazel-contrib/rules_oci/tree/main)
- [rules_docker](https://github.com/bazelbuild/rules_docker)
- [rules_go](https://github.com/bazelbuild/rules_go)
- [rules_k8s](https://github.com/bazelbuild/rules_k8s)
- [rules_proto](https://github.com/bazelbuild/rules_proto)
