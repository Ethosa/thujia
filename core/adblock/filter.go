package main

import (
	"bytes"
	"encoding/json"
	"regexp"
	"strings"
)

const maxRewrite = 16 << 20

var (
	blockPath = regexp.MustCompile(`(?i)(` +
		`/pagead|/ptracking|/api/stats/ads|/api/stats/atr|/get_midroll|/ad_break|` +
		`/pcs/activeview|/ads\b|/adserver|/adframe|/adunit|/adserve|/adclick|` +
		`/prebid|/gpt/pubads|/pagead2|/securepubads|/ddm/activity)`)
	headOpen = regexp.MustCompile(`(?i)<head[^>]*>`)
	adCDN    = regexp.MustCompile(`(?i)(?:` +
		`doubleclick\.|googlesyndication\.|googleadservices\.|googletagservices\.|` +
		`pagead2\.|adservice\.google|2mdn\.net|adnxs\.|adsrvr\.|amazon-adsystem\.|` +
		`yandexadexchange\.|an\.yandex\.|yabs\.yandex\.|adfox\.|adriver\.|` +
		`ads\.vk\.|tns-counter\.|criteo\.|taboola\.|outbrain\.|moatads\.|` +
		`rubiconproject\.|pubmatic\.|casalemedia\.|scorecardresearch\.|` +
		`hotjar\.|bat\.bing\.|ads-twitter\.|facebook\.net/tr)`)
	adOpenTag = regexp.MustCompile(`(?is)<(script|iframe|img|link)\b[^>]*(?:src|href)\s*=\s*["'][^"']+["'][^>]*>`)
)

var deleteKeys = map[string]bool{
	"adBreakHeartbeatParams":       true,
	"adParams":                     true,
	"adSafetyReason":               true,
	"adsService":                   true,
	"attributedAd":                 true,
	"playerAdParams":               true,
	"serializedAdServingDataEntry": true,
}

var emptyArrayKeys = map[string]bool{
	"adBreaks":        true,
	"adPlacements":    true,
	"adSlots":         true,
	"playerAds":       true,
	"preloadAdBreaks": true,
}

const injectMarker = "data-thujia-adblock"

const injectCSS = `<style ` + injectMarker + `>
iframe[src*="doubleclick"],iframe[src*="googlesyndication"],iframe[src*="pagead"],
iframe[src*="yandex"],iframe[src*="adfox"],iframe[src*="adnxs"],
ins.adsbygoogle,.adsbygoogle,[id^="google_ads_"],[id*="div-gpt-ad"],
[class*="ad-banner"],[class*="ad-slot"],[class*="ad_slot"],
[class*="advertisement"],[data-ad],[data-ad-client],
#ads,#ad,#ad-container,.ad-container,.adbox,.ad-box,
.banner-ad,.promo-ad,[aria-label="Ads"],[aria-label="Реклама"]
{display:none!important;visibility:hidden!important;height:0!important;max-height:0!important;overflow:hidden!important;}
</style>`

const injectYT = `<script ` + injectMarker + `-yt>
(()=>{
const K=new Set(["adPlacements","playerAds","adSlots","adBreakHeartbeatParams","preloadAdBreaks","serializedAdServingDataEntry","adBreaks","adsService","playerAdParams","adParams","attributedAd"]);
const A=new Set(["adPlacements","playerAds","adSlots","adBreaks","preloadAdBreaks"]);
const prune=v=>{
  if(!v||typeof v!=="object")return v;
  if(Array.isArray(v)){for(const x of v)prune(x);return v;}
  for(const k of Object.keys(v)){
    if(A.has(k))v[k]=[];
    else if(K.has(k))delete v[k];
    else prune(v[k]);
  }
  return v;
};
try{if(window.ytInitialPlayerResponse)prune(window.ytInitialPlayerResponse);}catch(e){}
try{if(window.ytInitialData)prune(window.ytInitialData);}catch(e){}
const origFetch=window.fetch;
window.fetch=async function(){
  const res=await origFetch.apply(this,arguments);
  const u=String((arguments[0]&&arguments[0].url)||arguments[0]||"");
  if(!String(u).includes("youtubei/v1/"))return res;
  try{
    const j=prune(JSON.parse(await res.clone().text()));
    return new Response(JSON.stringify(j),{status:res.status,statusText:res.statusText,headers:res.headers});
  }catch(e){return res;}
};
})();
</script>`

func shouldBlockPath(path string) bool {
	return blockPath.MatchString(path)
}

func shouldBlockHost(host string) bool {
	h := stripPort(strings.ToLower(host))
	for _, s := range []string{
		"doubleclick.net",
		"googleadservices.com",
		"googlesyndication.com",
		"googletagservices.com",
		"adservice.google.com",
		"2mdn.net",
		"adnxs.com",
		"adsrvr.org",
		"amazon-adsystem.com",
		"criteo.com",
		"criteo.net",
		"taboola.com",
		"outbrain.com",
		"moatads.com",
		"rubiconproject.com",
		"pubmatic.com",
		"casalemedia.com",
		"scorecardresearch.com",
		"an.yandex.ru",
		"yandexadexchange.net",
		"adfox.ru",
		"adriver.ru",
		"ads.vk.com",
		"ads.vk.ru",
		"tns-counter.ru",
		"s.youtube.com",
		"ads.youtube.com",
	} {
		if h == s || strings.HasSuffix(h, "."+s) {
			return true
		}
	}
	return false
}

func pruneAds(v any) any {
	switch t := v.(type) {
	case map[string]any:
		for k, child := range t {
			if emptyArrayKeys[k] {
				t[k] = []any{}
				continue
			}
			if deleteKeys[k] {
				delete(t, k)
				continue
			}
			t[k] = pruneAds(child)
		}
		return t
	case []any:
		for i, child := range t {
			t[i] = pruneAds(child)
		}
		return t
	default:
		return v
	}
}

func rewriteJSON(body []byte) ([]byte, bool) {
	if len(body) == 0 || len(body) > maxRewrite {
		return body, false
	}
	trim := bytes.TrimSpace(body)
	if len(trim) == 0 || (trim[0] != '{' && trim[0] != '[') {
		return body, false
	}
	var v any
	if err := json.Unmarshal(body, &v); err != nil {
		return body, false
	}
	out, err := json.Marshal(pruneAds(v))
	if err != nil {
		return body, false
	}
	return out, true
}

func rewriteAssignedJSON(html []byte, ident string) []byte {
	keys := [][]byte{
		[]byte(ident + " ="),
		[]byte(ident + "="),
	}
	for _, key := range keys {
		idx := bytes.Index(html, key)
		if idx < 0 {
			continue
		}
		brace := bytes.IndexByte(html[idx:], '{')
		if brace < 0 {
			continue
		}
		start := idx + brace
		dec := json.NewDecoder(bytes.NewReader(html[start:]))
		var v any
		if err := dec.Decode(&v); err != nil {
			continue
		}
		out, err := json.Marshal(pruneAds(v))
		if err != nil {
			continue
		}
		end := start + int(dec.InputOffset())
		if end > len(html) {
			continue
		}
		var buf bytes.Buffer
		buf.Grow(len(html) - (end - start) + len(out))
		buf.Write(html[:start])
		buf.Write(out)
		buf.Write(html[end:])
		html = buf.Bytes()
	}
	return html
}

func rewriteHTML(body []byte, youtube bool) []byte {
	if len(body) == 0 || len(body) > maxRewrite {
		return body
	}
	body = stripAdEmbeds(body)
	if youtube || bytes.Contains(body, []byte("ytInitial")) {
		body = rewriteAssignedJSON(body, "ytInitialPlayerResponse")
		body = rewriteAssignedJSON(body, "ytInitialData")
	}
	if bytes.Contains(body, []byte(injectMarker)) {
		return body
	}
	loc := headOpen.FindIndex(body)
	if loc == nil {
		return body
	}
	var inject strings.Builder
	inject.WriteString(injectCSS)
	if youtube || bytes.Contains(body, []byte("ytInitial")) {
		inject.WriteString(injectYT)
	}
	var buf bytes.Buffer
	buf.Grow(len(body) + inject.Len())
	buf.Write(body[:loc[1]])
	buf.WriteString(inject.String())
	buf.Write(body[loc[1]:])
	return buf.Bytes()
}

// Drop script/iframe/img/link tags whose src/href hits a known ad CDN.
func stripAdEmbeds(html []byte) []byte {
	var out bytes.Buffer
	out.Grow(len(html))
	rest := html
	for {
		loc := adOpenTag.FindIndex(rest)
		if loc == nil {
			out.Write(rest)
			break
		}
		out.Write(rest[:loc[0]])
		tag := rest[loc[0]:loc[1]]
		rest = rest[loc[1]:]
		if !adCDN.Match(tag) {
			out.Write(tag)
			continue
		}
		lower := bytes.ToLower(tag)
		switch {
		case bytes.HasPrefix(lower, []byte("<script")) && !bytes.HasSuffix(bytes.TrimSpace(lower), []byte("/>")):
			if end := bytes.Index(bytes.ToLower(rest), []byte("</script>")); end >= 0 {
				rest = rest[end+len("</script>"):]
			}
		case bytes.HasPrefix(lower, []byte("<iframe")) && !bytes.HasSuffix(bytes.TrimSpace(lower), []byte("/>")):
			if end := bytes.Index(bytes.ToLower(rest), []byte("</iframe>")); end >= 0 {
				rest = rest[end+len("</iframe>"):]
			}
		case bytes.HasPrefix(lower, []byte("<link")) && !bytes.HasSuffix(bytes.TrimSpace(lower), []byte("/>")):
			if end := bytes.Index(bytes.ToLower(rest), []byte("</link>")); end >= 0 {
				rest = rest[end+len("</link>"):]
			}
		}
	}
	return out.Bytes()
}

func stripPort(host string) string {
	if i := strings.IndexByte(host, ':'); i >= 0 {
		return host[:i]
	}
	return host
}

func isYouTubeHost(host string) bool {
	h := stripPort(strings.ToLower(host))
	for _, s := range []string{
		"youtube.com",
		"youtu.be",
		"youtube-nocookie.com",
		"youtubei.googleapis.com",
		"youtube.googleapis.com",
		"youtubekids.com",
	} {
		if h == s || strings.HasSuffix(h, "."+s) {
			return true
		}
	}
	return false
}
