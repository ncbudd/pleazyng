package main

import (
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
)

var errUnexpectedPrivateDestination = errors.New("unexpected private destination")

func TestLoopbackProxyUsesOnlyConfiguredRoute(t *testing.T) {
	var routed atomic.Int64
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/Videos/item/stream" {
			http.NotFound(w, r)
			return
		}
		if r.Header.Get("Range") != "bytes=4-7" {
			http.Error(w, "missing range", http.StatusBadRequest)
			return
		}
		w.Header().Set("Content-Type", "video/mp4")
		w.Header().Set("Content-Range", "bytes 4-7/12")
		w.WriteHeader(http.StatusPartialContent)
		_, _ = w.Write([]byte("data"))
	}))
	defer target.Close()
	remote, err := url.Parse(target.URL)
	if err != nil {
		t.Fatal(err)
	}
	s := &session{
		host: remote.Hostname(), addr: remote.Host, token: "capability-test", scheme: remote.Scheme,
		dial: func(ctx context.Context, network, addr string) (net.Conn, error) {
			if addr != remote.Host {
				return nil, errUnexpectedPrivateDestination
			}
			routed.Add(1)
			return (&net.Dialer{}).DialContext(ctx, network, addr)
		},
	}
	port, err := s.startProxy()
	if err != nil {
		t.Fatal(err)
	}
	defer s.proxyServer.Close()
	defer s.proxyListener.Close()
	local := "http://127.0.0.1:" + strconv.Itoa(port)
	client := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

	unauthorized, err := client.Get(local + "/wrong/Videos/item/stream")
	if err != nil {
		t.Fatal(err)
	}
	unauthorized.Body.Close()
	if unauthorized.StatusCode != http.StatusNotFound || routed.Load() != 0 {
		t.Fatalf("unauthorized route status=%d dials=%d", unauthorized.StatusCode, routed.Load())
	}

	req, err := http.NewRequest(http.MethodGet, local+"/"+s.token+"/Videos/item/stream", nil)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Range", "bytes=4-7")
	response, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	body := new(strings.Builder)
	if _, err := io.Copy(body, response.Body); err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != http.StatusPartialContent || response.Header.Get("Content-Range") != "bytes 4-7/12" || body.String() != "data" {
		t.Fatalf("response status=%d range=%q body=%q", response.StatusCode, response.Header.Get("Content-Range"), body.String())
	}
	if response.Header.Get("Access-Control-Allow-Origin") != "*" || routed.Load() != 1 {
		t.Fatalf("CORS=%q routed dials=%d", response.Header.Get("Access-Control-Allow-Origin"), routed.Load())
	}
}

func TestLoopbackProxyRejectsCrossOriginRedirect(t *testing.T) {
	redirect := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Location", "http://example.invalid/private")
		w.WriteHeader(http.StatusFound)
	}))
	defer redirect.Close()
	remote, err := url.Parse(redirect.URL)
	if err != nil {
		t.Fatal(err)
	}
	s := &session{
		host: remote.Hostname(), addr: remote.Host, token: "redirect-test", scheme: remote.Scheme,
		dial: func(ctx context.Context, network, addr string) (net.Conn, error) {
			if addr != remote.Host {
				return nil, errUnexpectedPrivateDestination
			}
			return (&net.Dialer{}).DialContext(ctx, network, addr)
		},
	}
	port, err := s.startProxy()
	if err != nil {
		t.Fatal(err)
	}
	defer s.proxyServer.Close()
	defer s.proxyListener.Close()
	response, err := http.Get("http://127.0.0.1:" + strconv.Itoa(port) + "/" + s.token + "/")
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusBadGateway {
		t.Fatalf("cross-origin redirect returned %d", response.StatusCode)
	}
}
