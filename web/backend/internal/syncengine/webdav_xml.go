package syncengine

import (
	"encoding/xml"
	"net/url"
	"path"
	"strconv"
	"strings"
)

type davMultistatus struct {
	Responses []davResponse `xml:"response"`
}

type davResponse struct {
	Href      string        `xml:"href"`
	Propstats []davPropstat `xml:"propstat"`
}

type davPropstat struct {
	Status string  `xml:"status"`
	Prop   davProp `xml:"prop"`
}

type davProp struct {
	GetETag          string           `xml:"getetag"`
	GetContentLength string           `xml:"getcontentlength"`
	ResourceType     davResourceType  `xml:"resourcetype"`
}

type davResourceType struct {
	Collection *struct{} `xml:"collection"`
}

func parsePropfindResponse(body []byte, baseURLPath, prefix string) ([]RemoteEntry, error) {
	var ms davMultistatus
	if err := xml.Unmarshal(body, &ms); err != nil {
		return nil, err
	}
	normBase := "/" + strings.Trim(baseURLPath, "/")
	if normBase == "/" {
		normBase = ""
	}
	cleanPrefix := strings.TrimPrefix(prefix, "/")
	var out []RemoteEntry
	for _, resp := range ms.Responses {
		var prop davProp
		foundOK := false
		for _, ps := range resp.Propstats {
			if strings.Contains(ps.Status, " 200 ") || ps.Status == "" {
				prop = ps.Prop
				foundOK = true
				break
			}
		}
		if !foundOK || prop.ResourceType.Collection != nil {
			continue
		}
		hrefPath := resp.Href
		if u, err := url.Parse(resp.Href); err == nil && u.Path != "" {
			hrefPath = u.Path
		}
		if unescaped, err := url.PathUnescape(hrefPath); err == nil {
			hrefPath = unescaped
		}
		hrefPath = path.Clean("/" + strings.TrimPrefix(hrefPath, "/"))
		rel := strings.TrimPrefix(hrefPath, normBase)
		rel = strings.TrimPrefix(rel, "/")
		if rel == "" || strings.HasSuffix(resp.Href, "/") {
			continue
		}
		if cleanPrefix != "" && !strings.HasPrefix(rel, cleanPrefix) {
			continue
		}
		size, _ := strconv.ParseInt(strings.TrimSpace(prop.GetContentLength), 10, 64)
		out = append(out, RemoteEntry{
			Path: rel,
			Size: size,
			ETag: strings.TrimSpace(prop.GetETag),
		})
	}
	return out, nil
}

func propfindHasCollection(body []byte) bool {
	var ms davMultistatus
	if err := xml.Unmarshal(body, &ms); err != nil {
		return false
	}
	for _, resp := range ms.Responses {
		for _, ps := range resp.Propstats {
			if (strings.Contains(ps.Status, " 200 ") || ps.Status == "") && ps.Prop.ResourceType.Collection != nil {
				return true
			}
		}
	}
	return false
}

func parsePropfindCollections(body []byte, baseURLPath string) ([]string, error) {
	var ms davMultistatus
	if err := xml.Unmarshal(body, &ms); err != nil {
		return nil, err
	}
	normBase := "/" + strings.Trim(baseURLPath, "/")
	if normBase == "/" {
		normBase = ""
	}
	var out []string
	for _, resp := range ms.Responses {
		isCol := false
		for _, ps := range resp.Propstats {
			if (strings.Contains(ps.Status, " 200 ") || ps.Status == "") && ps.Prop.ResourceType.Collection != nil {
				isCol = true
				break
			}
		}
		if !isCol {
			continue
		}
		hrefPath := resp.Href
		if u, err := url.Parse(resp.Href); err == nil && u.Path != "" {
			hrefPath = u.Path
		}
		if unescaped, err := url.PathUnescape(hrefPath); err == nil {
			hrefPath = unescaped
		}
		hrefPath = path.Clean("/" + strings.TrimPrefix(hrefPath, "/"))
		rel := strings.Trim(strings.TrimPrefix(hrefPath, normBase), "/")
		if rel != "" {
			out = append(out, rel)
		}
	}
	return out, nil
}
