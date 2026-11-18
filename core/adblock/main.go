package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"crypto/tls"
	"encoding/binary"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"strings"
	"time"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:18443", "TLS listen address")
	socks := flag.String("socks", "127.0.0.1:10808", "upstream SOCKS5")
	caDir := flag.String("ca-dir", "", "CA directory")
	install := flag.Bool("install-ca", false, "install CA into the OS trust store and exit")
	showVer := flag.Bool("version", false, "print version and exit")
	flag.Parse()
	if *showVer {
		fmt.Println("thujia-adblock")
		return
	}
	if *caDir == "" {
		log.Fatal("-ca-dir is required")
	}
	store, err := loadOrCreateCA(*caDir)
	if err != nil {
		log.Fatal(err)
	}
	if *install {
		if err := installCA(store.certPath()); err != nil {
			log.Fatal(err)
		}
		fmt.Println("ca installed", store.certPath())
		return
	}
	ln, err := net.Listen("tcp", *listen)
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("listen %s socks %s", *listen, *socks)
	cfg := &tls.Config{
		MinVersion: tls.VersionTLS12,
		NextProtos: []string{"http/1.1"},
		GetCertificate: func(chi *tls.ClientHelloInfo) (*tls.Certificate, error) {
			host := chi.ServerName
			if host == "" {
				host = "thujia.local"
			}
			return store.leaf(host)
		},
	}
	for {
		c, err := ln.Accept()
		if err != nil {
			log.Print(err)
			continue
		}
		go serveConn(c, cfg, *socks)
	}
}

func serveConn(raw net.Conn, cfg *tls.Config, socks string) {
	defer raw.Close()
	_ = raw.SetDeadline(time.Now().Add(45 * time.Second))
	tlsConn := tls.Server(raw, cfg)
	if err := tlsConn.Handshake(); err != nil {
		return
	}
	sni := tlsConn.ConnectionState().ServerName
	if sni == "" {
		sni = "invalid.invalid"
	}
	br := bufio.NewReader(tlsConn)
	req, err := http.ReadRequest(br)
	if err != nil {
		return
	}
	host := req.Host
	if host == "" {
		host = sni
	}
	if shouldBlockHost(host) || shouldBlockHost(sni) || shouldBlockPath(req.URL.Path) {
		writeRaw(tlsConn, "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	up, err := dialSocks(socks, sni, 443)
	if err != nil {
		writeRaw(tlsConn, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	defer up.Close()
	tlsUp := tls.Client(up, &tls.Config{ServerName: sni, MinVersion: tls.VersionTLS12})
	if err := tlsUp.Handshake(); err != nil {
		return
	}
	req.Header.Set("Accept-Encoding", "gzip")
	req.Header.Del("If-Range")
	req.RequestURI = ""
	if req.URL.Scheme == "" {
		req.URL.Scheme = "https"
	}
	if req.URL.Host == "" {
		req.URL.Host = req.Host
	}
	if err := req.Write(tlsUp); err != nil {
		return
	}
	resp, err := http.ReadResponse(bufio.NewReader(tlsUp), req)
	if err != nil {
		return
	}
	defer resp.Body.Close()
	if strings.EqualFold(resp.Header.Get("Upgrade"), "websocket") {
		_ = resp.Write(tlsConn)
		_, _ = io.Copy(tlsConn, tlsUp)
		return
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxRewrite+1))
	if err != nil {
		return
	}
	enc := strings.ToLower(resp.Header.Get("Content-Encoding"))
	if enc == "gzip" && len(body) > 0 && len(body) <= maxRewrite {
		if gr, err := gzip.NewReader(bytes.NewReader(body)); err == nil {
			plain, err := io.ReadAll(io.LimitReader(gr, maxRewrite+1))
			_ = gr.Close()
			if err == nil && len(plain) <= maxRewrite {
				body = plain
				resp.Header.Del("Content-Encoding")
			}
		}
	}
	ct := strings.ToLower(resp.Header.Get("Content-Type"))
	yt := isYouTubeHost(sni) || isYouTubeHost(host)
	if len(body) <= maxRewrite {
		switch {
		case strings.Contains(ct, "json") ||
			(len(bytes.TrimSpace(body)) > 0 && bytes.TrimSpace(body)[0] == '{'):
			if yt || strings.Contains(req.URL.Path, "/youtubei/") {
				if out, ok := rewriteJSON(body); ok {
					body = out
				}
			}
		case strings.Contains(ct, "html") || bytes.Contains(body, []byte("<html")) ||
			bytes.Contains(body, []byte("ytInitial")):
			body = rewriteHTML(body, yt)
		}
	}
	resp.Header.Del("Content-Length")
	resp.Header.Del("Transfer-Encoding")
	resp.ContentLength = int64(len(body))
	resp.Header.Set("Content-Length", fmt.Sprintf("%d", len(body)))
	resp.Header.Set("Connection", "close")
	resp.Body = io.NopCloser(bytes.NewReader(body))
	_ = resp.Write(tlsConn)
}

func writeRaw(w io.Writer, s string) {
	_, _ = io.WriteString(w, s)
}

func dialSocks(addr, host string, port uint16) (net.Conn, error) {
	c, err := net.DialTimeout("tcp", addr, 8*time.Second)
	if err != nil {
		return nil, err
	}
	_ = c.SetDeadline(time.Now().Add(12 * time.Second))
	if _, err := c.Write([]byte{0x05, 0x01, 0x00}); err != nil {
		c.Close()
		return nil, err
	}
	greet := make([]byte, 2)
	if _, err := io.ReadFull(c, greet); err != nil || greet[0] != 5 || greet[1] != 0 {
		c.Close()
		return nil, fmt.Errorf("socks greet")
	}
	name := []byte(host)
	if len(name) > 255 {
		c.Close()
		return nil, fmt.Errorf("host too long")
	}
	req := make([]byte, 0, 7+len(name))
	req = append(req, 0x05, 0x01, 0x00, 0x03, byte(len(name)))
	req = append(req, name...)
	var p [2]byte
	binary.BigEndian.PutUint16(p[:], port)
	req = append(req, p[:]...)
	if _, err := c.Write(req); err != nil {
		c.Close()
		return nil, err
	}
	hdr := make([]byte, 4)
	if _, err := io.ReadFull(c, hdr); err != nil {
		c.Close()
		return nil, err
	}
	if hdr[0] != 5 || hdr[1] != 0 {
		c.Close()
		return nil, fmt.Errorf("socks status %d", hdr[1])
	}
	switch hdr[3] {
	case 0x01:
		_, err = io.ReadFull(c, make([]byte, 4+2))
	case 0x04:
		_, err = io.ReadFull(c, make([]byte, 16+2))
	case 0x03:
		l := make([]byte, 1)
		if _, err = io.ReadFull(c, l); err == nil {
			_, err = io.ReadFull(c, make([]byte, int(l[0])+2))
		}
	default:
		err = fmt.Errorf("socks atyp")
	}
	if err != nil {
		c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Now().Add(45 * time.Second))
	return c, nil
}
