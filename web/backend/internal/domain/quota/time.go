package quota

import (
	"crypto/rand"
	"encoding/json"
	"fmt"
	"math"
	"strings"
	"time"
)

// AppleReferenceEpoch is 2001-01-01T00:00:00Z, matching Swift's default JSONEncoder Date strategy.
var AppleReferenceEpoch = time.Date(2001, 1, 1, 0, 0, 0, 0, time.UTC)

// AppleTime serializes as Swift Reference Time (float64 seconds since 2001-01-01 UTC)
// and deserializes both Swift Reference Time numbers and RFC3339/ISO-8601 strings.
type AppleTime struct {
	time.Time
	dayOnly string
}

func (a AppleTime) ResolveIn(loc *time.Location) time.Time {
	if a.dayOnly != "" {
		if parsed, ok := ParseDayKey(a.dayOnly, loc); ok {
			return parsed
		}
	}
	return a.Time
}

func NewAppleTime(t time.Time) AppleTime {
	return AppleTime{Time: t}
}

func (a AppleTime) MarshalJSON() ([]byte, error) {
	if a.Time.IsZero() {
		return []byte("0"), nil
	}
	secs := a.Time.UTC().Sub(AppleReferenceEpoch).Seconds()
	return json.Marshal(secs)
}

func (a *AppleTime) UnmarshalJSON(data []byte) error {
	trimmed := strings.TrimSpace(string(data))
	if trimmed == "" || trimmed == "null" {
		a.Time = time.Time{}
		return nil
	}
	if strings.HasPrefix(trimmed, "\"") {
		var s string
		if err := json.Unmarshal(data, &s); err != nil {
			return err
		}
		if parsed, ok := ParseDayKey(s, time.Local); ok {
			a.Time = parsed
			a.dayOnly = s
			return nil
		}
		for _, layout := range []string{time.RFC3339Nano, time.RFC3339} {
			if parsed, err := time.Parse(layout, s); err == nil {
				a.Time = parsed
				a.dayOnly = ""
				return nil
			}
		}
		return fmt.Errorf("invalid time string %q", s)
	}
	var secs float64
	if err := json.Unmarshal(data, &secs); err != nil {
		return err
	}
	whole, frac := math.Modf(secs)
	a.Time = AppleReferenceEpoch.Add(time.Duration(whole)*time.Second + time.Duration(math.Round(frac*1e9))*time.Nanosecond)
	return nil
}

func ResolveLoc(loc *time.Location) *time.Location {
	if loc != nil {
		return loc
	}
	return time.Local
}

func StartOfDay(t time.Time, loc *time.Location) time.Time {
	l := ResolveLoc(loc)
	lt := t.In(l)
	return time.Date(lt.Year(), lt.Month(), lt.Day(), 0, 0, 0, 0, l)
}

func DayKey(t time.Time, loc *time.Location) string {
	lt := t.In(ResolveLoc(loc))
	return fmt.Sprintf("%04d-%02d-%02d", lt.Year(), int(lt.Month()), lt.Day())
}

func ParseDayKey(key string, loc *time.Location) (time.Time, bool) {
	l := ResolveLoc(loc)
	parsed, err := time.ParseInLocation("2006-01-02", key, l)
	if err != nil || DayKey(parsed, l) != key {
		return time.Time{}, false
	}
	return parsed, true
}

func SameDay(a, b time.Time, loc *time.Location) bool {
	return DayKey(a, loc) == DayKey(b, loc)
}

func AddDays(t time.Time, days int, loc *time.Location) time.Time {
	d := StartOfDay(t, loc)
	return time.Date(d.Year(), d.Month(), d.Day()+days, 0, 0, 0, 0, ResolveLoc(loc))
}

func DaysBetween(from, to time.Time, loc *time.Location) int {
	a := StartOfDay(from, loc)
	b := StartOfDay(to, loc)
	// Use UTC midnight delta to avoid DST 23h/25h drift.
	au := time.Date(a.Year(), a.Month(), a.Day(), 0, 0, 0, 0, time.UTC)
	bu := time.Date(b.Year(), b.Month(), b.Day(), 0, 0, 0, 0, time.UTC)
	return int(bu.Sub(au).Hours() / 24)
}

// NewUUID generates an uppercase RFC 4122 v4 UUID matching Swift's UUID.uuidString.
func NewUUID() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%08X-%04X-%04X-%04X-%012X",
		b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}
