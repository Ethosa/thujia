package main

import (
	"bytes"
	"strings"
	"testing"
)

func TestPruneAdsRemovesPlayerAds(t *testing.T) {
	in := []byte(`{"videoDetails":{"videoId":"x"},"adPlacements":[{"foo":1}],"playerAds":[{"bar":2}],"adBreakHeartbeatParams":"z"}`)
	out, ok := rewriteJSON(in)
	if !ok {
		t.Fatal("rewriteJSON failed")
	}
	s := string(out)
	if strings.Contains(s, `"foo"`) || strings.Contains(s, `"bar"`) || strings.Contains(s, "adBreakHeartbeatParams") {
		t.Fatalf("ads left in %s", s)
	}
	if !strings.Contains(s, `"adPlacements":[]`) {
		t.Fatalf("adPlacements not emptied: %s", s)
	}
	if !strings.Contains(s, `"videoId":"x"`) {
		t.Fatalf("video details dropped: %s", s)
	}
}

func TestRewriteHTMLInjectsAndPrunes(t *testing.T) {
	html := []byte(`<!doctype html><head><title>YouTube</title></head><body><script>var ytInitialPlayerResponse = {"adPlacements":[{"id":1}],"videoDetails":{"videoId":"abc"}};</script></body>`)
	out := rewriteHTML(html, true)
	if !bytes.Contains(out, []byte(injectMarker)) {
		t.Fatal("missing inject")
	}
	if bytes.Contains(out, []byte(`"id":1`)) {
		t.Fatalf("ad placement still in html: %s", out)
	}
	if !bytes.Contains(out, []byte(`"videoId":"abc"`)) {
		t.Fatal("video json lost")
	}
}

func TestStripAdEmbeds(t *testing.T) {
	html := []byte(`<!doctype html><head></head><body>
<script src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js"></script>
<script src="/app.js"></script>
<iframe src="https://doubleclick.net/foo"></iframe>
<img src="/logo.png">
</body>`)
	out := rewriteHTML(html, false)
	if bytes.Contains(out, []byte("pagead2.googlesyndication")) ||
		bytes.Contains(out, []byte("doubleclick.net/foo")) {
		t.Fatalf("ad embeds left: %s", out)
	}
	if bytes.Contains(out, []byte("</iframe>")) {
		t.Fatalf("orphan iframe close: %s", out)
	}
	if !bytes.Contains(out, []byte("/app.js")) || !bytes.Contains(out, []byte("/logo.png")) {
		t.Fatalf("legit assets removed: %s", out)
	}
	if !bytes.Contains(out, []byte(injectMarker)) {
		t.Fatal("missing css inject")
	}
}

func TestBlockHost(t *testing.T) {
	if !shouldBlockHost("pagead2.googlesyndication.com") || !shouldBlockHost("an.yandex.ru") {
		t.Fatal("expected host block")
	}
	if shouldBlockHost("www.google.com") || shouldBlockHost("example.com") {
		t.Fatal("must not block normal hosts")
	}
}

func TestBlockPath(t *testing.T) {
	if !shouldBlockPath("/pagead/adview") || !shouldBlockPath("/api/stats/ads") {
		t.Fatal("expected block")
	}
	if shouldBlockPath("/watch") || shouldBlockPath("/youtubei/v1/player") {
		t.Fatal("must not block player")
	}
}

func TestYouTubeHost(t *testing.T) {
	if !isYouTubeHost("www.youtube.com") || !isYouTubeHost("youtubei.googleapis.com:443") {
		t.Fatal("host")
	}
	if isYouTubeHost("googleapis.com") || isYouTubeHost("doubleclick.net") {
		t.Fatal("too broad")
	}
}
