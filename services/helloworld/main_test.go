package main_test

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	pb "github.com/esurdam/go-grpc-bazel-example/pb/helloworld"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	healthpb "google.golang.org/grpc/health/grpc_health_v1"
)

// gRPC, the REST gateway and healthz all share one TLS port. These tests run
// the real binary and check each of them on that socket.

// writeCert generates the same kind of self-signed CA cert `make certs` does.
func writeCert(t *testing.T, dir string) (certPath, keyPath string) {
	t.Helper()

	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatalf("generate key: %v", err)
	}
	tmpl := x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{Organization: []string{"go-grpc-bazel-example test"}},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(24 * time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
		IsCA:                  true,
		DNSNames:              []string{"localhost"},
		IPAddresses:           []net.IP{net.ParseIP("127.0.0.1")},
	}
	der, err := x509.CreateCertificate(rand.Reader, &tmpl, &tmpl, &key.PublicKey, key)
	if err != nil {
		t.Fatalf("create certificate: %v", err)
	}
	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		t.Fatalf("marshal key: %v", err)
	}

	certPath = filepath.Join(dir, "cert.pem")
	keyPath = filepath.Join(dir, "key.pem")
	writeFile(t, certPath, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
	writeFile(t, keyPath, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}))
	return certPath, keyPath
}

func writeFile(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
}

// startService runs the binary and waits for it to serve, returning its address
// and a TLS config that trusts the generated cert.
func startService(t *testing.T) (string, *tls.Config) {
	t.Helper()

	bin := os.Getenv("HELLOWORLD_BIN")
	if bin == "" {
		t.Skip("HELLOWORLD_BIN not set; run with bazel test")
	}
	// $(rootpath) is relative to the runfiles root, but the test runs from its
	// own package directory inside it.
	if !filepath.IsAbs(bin) {
		bin = filepath.Join(os.Getenv("TEST_SRCDIR"), os.Getenv("TEST_WORKSPACE"), bin)
	}

	// The service builds its gateway dial address from -http-port before
	// listening, so it can't be given port 0.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("reserve port: %v", err)
	}
	port := ln.Addr().(*net.TCPAddr).Port
	ln.Close()
	// Address by IP, verify by name: the sandbox has no resolver for "localhost".
	addr := fmt.Sprintf("127.0.0.1:%d", port)

	certPath, keyPath := writeCert(t, t.TempDir())
	cmd := exec.Command(bin, "-http-port", fmt.Sprint(port), "-cert", certPath, "-key", keyPath)
	cmd.Stdout, cmd.Stderr = os.Stderr, os.Stderr
	if err := cmd.Start(); err != nil {
		t.Fatalf("start service: %v", err)
	}
	t.Cleanup(func() {
		// SIGTERM, not Kill: this exercises the graceful shutdown path.
		if err := cmd.Process.Signal(syscall.SIGTERM); err != nil {
			t.Errorf("signal service: %v", err)
		}
		if err := cmd.Wait(); err != nil {
			t.Errorf("service exited uncleanly: %v", err)
		}
	})

	pemBytes, err := os.ReadFile(certPath)
	if err != nil {
		t.Fatalf("read cert: %v", err)
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(pemBytes) {
		t.Fatal("cert not accepted into pool")
	}
	tlsConf := &tls.Config{RootCAs: pool, ServerName: "localhost", MinVersion: tls.VersionTLS13}

	deadline := time.Now().Add(30 * time.Second)
	for {
		resp, err := httpClient(tlsConf, false).Get("https://" + addr + "/healthz")
		if err == nil {
			resp.Body.Close()
			if resp.StatusCode == http.StatusOK {
				return addr, tlsConf
			}
		}
		if time.Now().After(deadline) {
			t.Fatalf("service never became healthy on %s", addr)
		}
		time.Sleep(50 * time.Millisecond)
	}
}

// httpClient pins the client to HTTP/2 or HTTP/1.1. A custom TLSClientConfig
// disables h2 unless ForceAttemptHTTP2 is set, so be explicit -- and clone,
// because enabling h2 appends "h2" to the config's NextProtos.
func httpClient(tlsConf *tls.Config, http2 bool) *http.Client {
	return &http.Client{
		Timeout: 10 * time.Second,
		Transport: &http.Transport{
			TLSClientConfig:   tlsConf.Clone(),
			ForceAttemptHTTP2: http2,
		},
	}
}

func TestSinglePort(t *testing.T) {
	addr, tlsConf := startService(t)

	tests := []struct {
		name     string
		method   string
		path     string
		body     string
		http2    bool
		contains string
	}{
		{
			name:     "rest gateway greets",
			method:   http.MethodPost,
			path:     "/v1/greeter",
			body:     `{"name": "Bazel"}`,
			http2:    true,
			contains: "Hello Bazel!",
		},
		{
			// The kubelet probes over HTTP/1.1, so check that path explicitly.
			name:     "healthz over http1.1",
			method:   http.MethodGet,
			path:     "/healthz",
			contains: "ok",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			req, err := http.NewRequest(tt.method, "https://"+addr+tt.path, strings.NewReader(tt.body))
			if err != nil {
				t.Fatalf("build request: %v", err)
			}
			resp, err := httpClient(tlsConf, tt.http2).Do(req)
			if err != nil {
				t.Fatalf("%s %s: %v", tt.method, tt.path, err)
			}
			defer resp.Body.Close()

			if resp.StatusCode != http.StatusOK {
				t.Errorf("status = %d, want %d", resp.StatusCode, http.StatusOK)
			}
			if !tt.http2 && resp.ProtoMajor != 1 {
				t.Errorf("proto = HTTP/%d, want HTTP/1.1", resp.ProtoMajor)
			}
			body, err := io.ReadAll(resp.Body)
			if err != nil {
				t.Fatalf("read body: %v", err)
			}
			if !strings.Contains(string(body), tt.contains) {
				t.Errorf("body = %q, want it to contain %q", body, tt.contains)
			}
		})
	}

	conn, err := grpc.NewClient(addr, grpc.WithTransportCredentials(credentials.NewTLS(tlsConf)))
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	t.Run("greeter says hello", func(t *testing.T) {
		resp, err := pb.NewGreeterClient(conn).SayHello(ctx, &pb.HelloRequest{Name: "Bazel"})
		if err != nil {
			t.Fatalf("SayHello: %v", err)
		}
		if got, want := resp.GetMessage(), "Hello Bazel!"; got != want {
			t.Errorf("message = %q, want %q", got, want)
		}
	})

	t.Run("health reports serving", func(t *testing.T) {
		resp, err := healthpb.NewHealthClient(conn).Check(ctx, &healthpb.HealthCheckRequest{})
		if err != nil {
			t.Fatalf("Check: %v", err)
		}
		if got := resp.GetStatus(); got != healthpb.HealthCheckResponse_SERVING {
			t.Errorf("status = %v, want SERVING", got)
		}
	})
}
