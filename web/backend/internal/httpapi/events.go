package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"sync"
	"time"
)

const changeRingLimit = 512

type ChangeEvent struct {
	Revision string   `json:"revision"`
	Scopes   []string `json:"scopes"`
	IDs      []string `json:"ids,omitempty"`
	AtMs     int64    `json:"atMs"`
}

type changeBroker struct {
	mu      sync.Mutex
	rev     uint64
	baseRev uint64
	ring    []ChangeEvent
	subs    map[int]chan ChangeEvent
	nextSub int
}

func newChangeBroker() *changeBroker {
	return &changeBroker{
		rev:     1,
		baseRev: 1,
		ring:    make([]ChangeEvent, 0, 64),
		subs:    map[int]chan ChangeEvent{},
	}
}

func (b *changeBroker) CurrentRevision() uint64 {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.rev
}

func (b *changeBroker) Publish(scopes, ids []string) uint64 {
	b.mu.Lock()
	b.rev++
	ev := ChangeEvent{
		Revision: strconv.FormatUint(b.rev, 10),
		Scopes:   scopes,
		IDs:      ids,
		AtMs:     time.Now().UTC().UnixMilli(),
	}
	b.ring = append(b.ring, ev)
	if len(b.ring) > changeRingLimit {
		drop := len(b.ring) - changeRingLimit
		b.ring = append([]ChangeEvent(nil), b.ring[drop:]...)
		if first, err := strconv.ParseUint(b.ring[0].Revision, 10, 64); err == nil {
			b.baseRev = first - 1
		}
	}
	for _, ch := range b.subs {
		select {
		case ch <- ev:
		default:
		}
	}
	rev := b.rev
	b.mu.Unlock()
	return rev
}

func (b *changeBroker) ChangesAfter(after uint64) ([]ChangeEvent, uint64, bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if after > b.rev {
		return []ChangeEvent{}, b.rev, false
	}
	if after < b.baseRev {
		return nil, b.rev, true
	}
	out := make([]ChangeEvent, 0)
	for _, ev := range b.ring {
		r, _ := strconv.ParseUint(ev.Revision, 10, 64)
		if r > after {
			out = append(out, ev)
		}
	}
	return out, b.rev, false
}

func (b *changeBroker) Subscribe() (chan ChangeEvent, func()) {
	b.mu.Lock()
	id := b.nextSub
	b.nextSub++
	ch := make(chan ChangeEvent, 32)
	b.subs[id] = ch
	b.mu.Unlock()
	return ch, func() {
		b.mu.Lock()
		delete(b.subs, id)
		close(ch)
		b.mu.Unlock()
	}
}

func (s *Server) handleChanges(w http.ResponseWriter, r *http.Request) {
	afterStr := r.URL.Query().Get("after")
	after, _ := strconv.ParseUint(afterStr, 10, 64)
	events, cur, expired := s.events.ChangesAfter(after)
	if expired {
		writeJSON(w, http.StatusGone, map[string]any{
			"error":           "change cursor expired",
			"currentRevision": strconv.FormatUint(cur, 10),
			"reloadScopes":    []string{"tasks", "history", "quick_notes", "library", "interview"},
		})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"currentRevision": strconv.FormatUint(cur, 10),
		"changes":         events,
	})
}

func (s *Server) handleEvents(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "streaming unsupported"})
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")

	ch, unsub := s.events.Subscribe()
	defer unsub()

	lastStr := r.Header.Get("Last-Event-ID")
	if lastStr == "" {
		lastStr = r.URL.Query().Get("after")
	}
	if lastStr != "" {
		if after, err := strconv.ParseUint(lastStr, 10, 64); err == nil {
			missed, cur, expired := s.events.ChangesAfter(after)
			if expired {
				fmt.Fprintf(w, "id: %d\nevent: resync.required\ndata: {\"revision\":\"%d\",\"scopes\":[\"tasks\",\"history\",\"quick_notes\",\"library\",\"interview\"]}\n\n", cur, cur)
				flusher.Flush()
			} else {
				for _, ev := range missed {
					writeChangeSSE(w, ev)
				}
				flusher.Flush()
			}
		}
	} else {
		cur := s.events.CurrentRevision()
		fmt.Fprintf(w, "id: %d\nevent: connected\ndata: {\"revision\":\"%d\"}\n\n", cur, cur)
		flusher.Flush()
	}

	ticker := time.NewTicker(25 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-r.Context().Done():
			return
		case ev, ok := <-ch:
			if !ok {
				return
			}
			writeChangeSSE(w, ev)
			flusher.Flush()
		case <-ticker.C:
			_, _ = fmt.Fprint(w, ": keepalive\n\n")
			flusher.Flush()
		}
	}
}

func writeChangeSSE(w http.ResponseWriter, ev ChangeEvent) {
	raw, _ := json.Marshal(ev)
	fmt.Fprintf(w, "id: %s\nevent: data.changed\ndata: %s\n\n", ev.Revision, raw)
}
