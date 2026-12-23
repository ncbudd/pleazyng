package main

import (
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"
)

const maxProxyRequestBody = 8 << 20

// startProxy exposes one fixed media origin to an embedded WebView. The
// capability is scoped to this session and the route never falls back to the
// device network.
func (s *session) startProxy() (int, error) {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	s.proxyListener = listener
	s.proxyServer = &http.Server{
		Handler:           http.HandlerFunc(s.proxyRequest),
		ReadHeaderTimeout: 5 * time.Second,
		IdleTimeout:       30 * time.Second,
		MaxHeaderBytes:    32 << 10,
	}
	go func() { _ = s.proxyServer.Serve(listener) }()
	return listener.Addr().(*net.TCPAddr).Port, nil
}

func (s *session) proxyRequest(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Access-Control-Allow-Origin", "*")
	w.Header().Set("Access-Control-Allow-Methods", "GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Accept, Content-Type, Authorization, Range, X-Emby-Authorization, X-Emby-Token, X-Plex-Token, X-Plex-Client-Identifier, X-Plex-Product")
	w.Header().Set("Access-Control-Expose-Headers", "Accept-Ranges, Content-Length, Content-Range, ETag, Last-Modified")
	w.Header().Set("Cache-Control", "no-store")
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if !strings.HasPrefix(r.URL.Path, "/"+s.token+"/") {
		http.NotFound(w, r)
		return
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead && r.Method != http.MethodPost && r.Method != http.MethodPut && r.Method != http.MethodPatch && r.Method != http.MethodDelete {
		http.Error(w, "Unsupported request method.", http.StatusMethodNotAllowed)
		return
	}
	path := strings.TrimPrefix(r.URL.Path, "/"+s.token)
	if path == "" {
		path = "/"
	}
	if strings.ContainsAny(path, "\r\n\x00") || r.ContentLength > maxProxyRequestBody {
		http.Error(w, "Invalid request.", http.StatusBadRequest)
		return
	}
	u := &url.URL{Scheme: s.scheme, Host: s.addr, Path: path, RawQuery: r.URL.RawQuery}
	var body io.Reader
	if r.Body != nil {
		body = http.MaxBytesReader(w, r.Body, maxProxyRequestBody)
	}
	req, err := http.NewRequestWithContext(r.Context(), r.Method, u.String(), body)
	if err != nil {
		http.Error(w, "Invalid request.", http.StatusBadRequest)
		return
	}
	for name, values := range r.Header {
		if blockedProxyHeader(name) {
			continue
		}
		for _, value := range values {
			req.Header.Add(name, value)
		}
	}
	req.Host = s.addr
	transport := &http.Transport{
		DialContext:           s.dial,
		DisableKeepAlives:     true,
		ResponseHeaderTimeout: 15 * time.Second,
		TLSHandshakeTimeout:   10 * time.Second,
	}
	client := &http.Client{
		Transport: transport,
		Timeout:   0,
		CheckRedirect: func(next *http.Request, previous []*http.Request) error {
			if len(previous) >= 5 || next.URL.Scheme != s.scheme || !strings.EqualFold(next.URL.Host, s.addr) {
				return errors.New("Private server redirected outside its configured origin.")
			}
			return nil
		},
	}
	response, err := client.Do(req)
	if err != nil {
		transport.CloseIdleConnections()
		http.Error(w, "The private media server could not be reached.", http.StatusBadGateway)
		return
	}
	defer response.Body.Close()
	defer transport.CloseIdleConnections()
	for _, name := range []string{"Accept-Ranges", "Content-Length", "Content-Range", "Content-Type", "ETag", "Last-Modified", "Cache-Control", "Content-Encoding"} {
		if value := response.Header.Get(name); value != "" {
			w.Header().Set(name, value)
		}
	}
	w.WriteHeader(response.StatusCode)
	if r.Method != http.MethodHead {
		_, _ = io.Copy(w, response.Body)
	}
}

func blockedProxyHeader(name string) bool {
	switch strings.ToLower(name) {
	case "host", "connection", "proxy-connection", "proxy-authorization", "proxy-authenticate", "keep-alive", "te", "trailer", "transfer-encoding", "upgrade", "origin", "cookie":
		return true
	default:
		return false
	}
}
