package interview

import (
	"fmt"
	"math"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

type DailyQuizPlanResult struct {
	Plan                 Plan           `json:"plan"`
	RequestedBySection   map[string]int `json:"requestedBySection"`
	ActualBySection      map[string]int `json:"actualBySection"`
	AvailableBySection   map[string]int `json:"availableBySection"`
	ToppedUpCount        int            `json:"toppedUpCount"`
	UsedFullBankFallback bool           `json:"usedFullBankFallback"`
}

func IsDailyQuizSession(sess library.Record) bool {
	m := sess.Str("mode")
	return m == "daily_quiz" || m == "daily_quiz_extra"
}

func SessionQuizDay(sess library.Record, loc *time.Location) string {
	if d := strings.TrimSpace(sess.Str("quiz_day")); len(d) == 10 {
		return d
	}
	ts := parseISO(sess.Str("created_at"))
	if ts.IsZero() {
		return ""
	}
	return quota.DayKey(ts, loc)
}

func eligibleQuizPools(bank library.Record, spec quota.DailyQuizSpec, exclude map[string]bool) (map[string][]library.Record, bool) {
	memoIDs := bank.Strings("memorization_bank_ids")
	memoSet := make(map[string]bool, len(memoIDs))
	for _, id := range memoIDs {
		memoSet[id] = true
	}
	restrictMemo := spec.OnlyMemorizationBank && len(memoSet) > 0
	usedFallback := spec.OnlyMemorizationBank && len(memoSet) == 0

	projSet := make(map[string]bool, len(spec.ProjectIDs))
	for _, id := range spec.ProjectIDs {
		projSet[id] = true
	}
	expSet := make(map[string]bool, len(spec.ExperienceIDs))
	for _, id := range spec.ExperienceIDs {
		expSet[id] = true
	}

	pools := map[string][]library.Record{
		"项目": {}, "八股": {}, "算法": {}, "实习/正职": {},
	}
	for _, q := range bank.Records("questions") {
		id := q.Str("id")
		if id == "" || exclude[id] || !questionPrepared(q) {
			continue
		}
		if restrictMemo && !memoSet[id] {
			continue
		}
		sec := q.Str("section")
		if _, known := pools[sec]; !known {
			continue
		}
		if sec == "项目" && len(projSet) > 0 && !projSet[q.Str("project_id")] {
			continue
		}
		if sec == "实习/正职" && len(expSet) > 0 && !expSet[q.Str("experience_id")] {
			continue
		}
		pools[sec] = append(pools[sec], q)
	}
	return pools, usedFallback
}

func allocateQuizQuotas(requested, available map[string]int) (map[string]int, int) {
	desired := 0
	alloc := make(map[string]int, len(quota.DailyQuizSectionOrder))
	direct := 0
	for _, sec := range quota.DailyQuizSectionOrder {
		req := max(0, requested[sec])
		desired += req
		take := min(req, available[sec])
		alloc[sec] = take
		direct += take
	}
	deficit := desired - direct
	topped := 0
	topUpFrom := func(onlyEnabled bool) {
		for deficit > 0 {
			progressed := false
			order := append([]string(nil), quota.DailyQuizSectionOrder...)
			sort.SliceStable(order, func(i, j int) bool {
				wi, wj := requested[order[i]], requested[order[j]]
				if wi != wj {
					return wi > wj
				}
				return (available[order[i]] - alloc[order[i]]) > (available[order[j]] - alloc[order[j]])
			})
			for _, sec := range order {
				if deficit <= 0 {
					break
				}
				if onlyEnabled && requested[sec] <= 0 {
					continue
				}
				if available[sec] > alloc[sec] {
					alloc[sec]++
					deficit--
					topped++
					progressed = true
				}
			}
			if !progressed {
				break
			}
		}
	}
	topUpFrom(true)
	topUpFrom(false)
	return alloc, topped
}

func MakeDailyQuizPlan(bank library.Record, sessions []library.Record, spec quota.DailyQuizSpec, now time.Time, loc *time.Location, exclude map[string]bool) DailyQuizPlanResult {
	pools, usedFallback := eligibleQuizPools(bank, spec, exclude)
	requested := map[string]int{
		"项目": spec.ProjectQuota, "八股": spec.KnowledgeQuota,
		"算法": spec.AlgorithmQuota, "实习/正职": spec.ExperienceQuota,
	}
	available := make(map[string]int, 4)
	for _, sec := range quota.DailyQuizSectionOrder {
		available[sec] = len(pools[sec])
	}
	alloc, topped := allocateQuizQuotas(requested, available)

	hist := ComputeHistory(sessions)
	today := quota.StartOfDay(now, loc)
	recentCutoff := quota.AddDays(today, -3, loc)

	var chosen []library.Record
	var reviewIDs []string
	actual := map[string]int{"项目": 0, "八股": 0, "算法": 0, "实习/正职": 0}

	for _, sec := range quota.DailyQuizSectionOrder {
		want := alloc[sec]
		if want <= 0 {
			continue
		}
		type cand struct {
			q        library.Record
			lastSc   int
			nextDue  time.Time
			lastDate time.Time
		}
		var attention, fresh, recycle []cand
		for _, q := range pools[sec] {
			id := q.Str("id")
			ph, ok := hist[id]
			if !ok || len(ph.Records) == 0 {
				fresh = append(fresh, cand{q: q})
				continue
			}
			last := ph.Records[len(ph.Records)-1]
			sc := 0
			if last.ReviewScore != nil {
				sc = *last.ReviewScore
			}
			nd := quota.AddDays(quota.StartOfDay(last.Date, loc), Interval(ph.Records), loc)
			c := cand{q: q, lastSc: sc, nextDue: nd, lastDate: last.Date}
			if !nd.After(today) || sc < 75 {
				attention = append(attention, c)
			} else {
				recycle = append(recycle, c)
			}
		}
		sort.Slice(attention, func(i, j int) bool {
			if attention[i].lastSc != attention[j].lastSc {
				return attention[i].lastSc < attention[j].lastSc
			}
			if !attention[i].nextDue.Equal(attention[j].nextDue) {
				return attention[i].nextDue.Before(attention[j].nextDue)
			}
			return attention[i].q.Str("id") < attention[j].q.Str("id")
		})
		freshRecs := make([]library.Record, len(fresh))
		for i := range fresh {
			freshRecs[i] = fresh[i].q
		}
		freshRecs = library.RankQuestions(freshRecs)
		sort.Slice(recycle, func(i, j int) bool {
			ri := !recycle[i].lastDate.Before(recentCutoff) && recycle[i].lastSc >= 80
			rj := !recycle[j].lastDate.Before(recentCutoff) && recycle[j].lastSc >= 80
			if ri != rj {
				return !ri
			}
			if !recycle[i].lastDate.Equal(recycle[j].lastDate) {
				return recycle[i].lastDate.Before(recycle[j].lastDate)
			}
			if recycle[i].lastSc != recycle[j].lastSc {
				return recycle[i].lastSc < recycle[j].lastSc
			}
			return recycle[i].q.Str("id") < recycle[j].q.Str("id")
		})

		revCap := int(math.Round(float64(want) * min(1, max(0, spec.ReviewRatioCap))))
		if spec.ReviewRatioCap > 0 && want > 0 && revCap == 0 {
			revCap = 1
		}
		takeRev := min(revCap, min(want, len(attention)))
		for i := 0; i < takeRev; i++ {
			chosen = append(chosen, attention[i].q)
			reviewIDs = append(reviewIDs, attention[i].q.Str("id"))
			actual[sec]++
		}
		rem := want - takeRev
		takeFresh := min(rem, len(freshRecs))
		chosen = append(chosen, freshRecs[:takeFresh]...)
		actual[sec] += takeFresh
		rem -= takeFresh
		if rem > 0 && takeRev < len(attention) {
			extraRev := min(rem, len(attention)-takeRev)
			for i := takeRev; i < takeRev+extraRev; i++ {
				chosen = append(chosen, attention[i].q)
				reviewIDs = append(reviewIDs, attention[i].q.Str("id"))
				actual[sec]++
			}
			rem -= extraRev
		}
		if rem > 0 && len(recycle) > 0 {
			takeRec := min(rem, len(recycle))
			for i := 0; i < takeRec; i++ {
				chosen = append(chosen, recycle[i].q)
				actual[sec]++
			}
		}
	}

	ordered := ArrangeRealisticOrder(chosen)
	items := make([]string, len(ordered))
	for i, q := range ordered {
		items[i] = q.Str("id")
	}
	if reviewIDs == nil {
		reviewIDs = []string{}
	}
	dayStr := quota.DayKey(today, loc)
	title := fmt.Sprintf("%s 每日小测 · %d 题", dayStr, len(items))
	return DailyQuizPlanResult{
		Plan:                 Plan{Title: title, Items: items, Reviews: reviewIDs},
		RequestedBySection:   requested,
		ActualBySection:      actual,
		AvailableBySection:   available,
		ToppedUpCount:        topped,
		UsedFullBankFallback: usedFallback,
	}
}
