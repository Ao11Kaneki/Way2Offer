package interview

import (
	"math"
	"sort"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

type DailyQuizSectionMastery struct {
	Section   string `json:"section"`
	Total     int    `json:"total"`
	Mastered  int    `json:"mastered"`
	Learning  int    `json:"learning"`
	Attention int    `json:"attention"`
	Unseen    int    `json:"unseen"`
}

type DailyQuizDayStat struct {
	Day         string `json:"day"`
	Answered    int    `json:"answered"`
	Known       int    `json:"known"`
	Vague       int    `json:"vague"`
	Unknown     int    `json:"unknown"`
	MasteryRate int    `json:"masteryRate"`
}

type DailyQuizWeakTopic struct {
	Section     string   `json:"section"`
	Topic       string   `json:"topic"`
	WeakCount   int      `json:"weakCount"`
	TotalCount  int      `json:"totalCount"`
	QuestionIDs []string `json:"questionIds"`
}

type DailyQuizAnalytics struct {
	UsingMemorizationBank bool                      `json:"usingMemorizationBank"`
	AvailableBySection    map[string]int            `json:"availableBySection"`
	StreakDays            int                       `json:"streakDays"`
	TotalQuizDays         int                       `json:"totalQuizDays"`
	TotalAnswered         int                       `json:"totalAnswered"`
	Sections              []DailyQuizSectionMastery `json:"sections"`
	RecentDays            []DailyQuizDayStat        `json:"recentDays"`
	WeakTopics            []DailyQuizWeakTopic      `json:"weakTopics"`
}

func BuildDailyQuizAnalytics(bank library.Record, sessions []library.Record, spec quota.DailyQuizSpec, now time.Time, loc *time.Location) DailyQuizAnalytics {
	pools, usedFallback := eligibleQuizPools(bank, spec, nil)
	hist := ComputeHistory(sessions)
	today := quota.StartOfDay(now, loc)
	todayKey := quota.DayKey(today, loc)
	topicCat := library.TopicCatalog(bank)

	avail := make(map[string]int, 4)
	secRows := make([]DailyQuizSectionMastery, 0, 4)
	type topicAgg struct {
		sec   string
		topic string
		weak  int
		total int
		qids  []string
	}
	topicMap := map[string]*topicAgg{}

	for _, sec := range quota.DailyQuizSectionOrder {
		qs := pools[sec]
		avail[sec] = len(qs)
		row := DailyQuizSectionMastery{Section: sec, Total: len(qs)}
		for _, q := range qs {
			id := q.Str("id")
			tLabel := q.StrFallback("topic", "未分类")
			if sec == "八股" || sec == "算法" {
				tLabel = library.TopicSubcategory(tLabel, topicCat)
			}
			tKey := sec + "|" + tLabel
			ta := topicMap[tKey]
			if ta == nil {
				ta = &topicAgg{sec: sec, topic: tLabel}
				topicMap[tKey] = ta
			}
			ta.total++

			ph, ok := hist[id]
			if !ok || len(ph.Records) == 0 {
				row.Unseen++
				continue
			}
			last := ph.Records[len(ph.Records)-1]
			sc := 0
			if last.ReviewScore != nil {
				sc = *last.ReviewScore
			}
			iv := Interval(ph.Records)
			nd := quota.AddDays(quota.StartOfDay(last.Date, loc), iv, loc)
			if sc < 75 || !nd.After(today) {
				row.Attention++
				if sc < 75 {
					ta.weak++
					ta.qids = append(ta.qids, id)
				}
			} else if iv >= 7 {
				row.Mastered++
			} else {
				row.Learning++
			}
		}
		secRows = append(secRows, row)
	}

	dayStats := map[string]*DailyQuizDayStat{}
	quizDays := map[string]bool{}
	totalAns := 0
	for _, sess := range sessions {
		if !IsDailyQuizSession(sess) {
			continue
		}
		dk := SessionQuizDay(sess, loc)
		if dk == "" {
			continue
		}
		st := dayStats[dk]
		if st == nil {
			st = &DailyQuizDayStat{Day: dk}
			dayStats[dk] = st
		}
		for _, ev := range sess.Records("events") {
			if ev.Str("section") == "追问" {
				continue
			}
			disp := ev.Str("disposition")
			if disp == "" || disp == "skipped" {
				continue
			}
			st.Answered++
			totalAns++
			quizDays[dk] = true
			switch disp {
			case "known":
				st.Known++
			case "vague":
				st.Vague++
			case "unknown":
				st.Unknown++
			case "answered":
				if sc, ok := ev.Int("score"); ok {
					if sc >= 80 {
						st.Known++
					} else if sc >= 60 {
						st.Vague++
					} else {
						st.Unknown++
					}
				} else {
					st.Known++
				}
			}
		}
	}

	recent := make([]DailyQuizDayStat, 0, 14)
	for offset := -13; offset <= 0; offset++ {
		dk := quota.DayKey(quota.AddDays(today, offset, loc), loc)
		st := dayStats[dk]
		if st == nil {
			recent = append(recent, DailyQuizDayStat{Day: dk})
			continue
		}
		if st.Answered > 0 {
			st.MasteryRate = int(math.Round(float64(st.Known) * 100 / float64(st.Answered)))
		}
		recent = append(recent, *st)
	}

	streak := 0
	cursor := today
	if !quizDays[todayKey] {
		cursor = quota.AddDays(today, -1, loc)
	}
	for quizDays[quota.DayKey(cursor, loc)] {
		streak++
		cursor = quota.AddDays(cursor, -1, loc)
	}

	var weakTopics []DailyQuizWeakTopic
	for _, ta := range topicMap {
		if ta.weak > 0 {
			weakTopics = append(weakTopics, DailyQuizWeakTopic{
				Section: ta.sec, Topic: ta.topic, WeakCount: ta.weak, TotalCount: ta.total, QuestionIDs: ta.qids,
			})
		}
	}
	sort.Slice(weakTopics, func(i, j int) bool {
		if weakTopics[i].WeakCount != weakTopics[j].WeakCount {
			return weakTopics[i].WeakCount > weakTopics[j].WeakCount
		}
		return weakTopics[i].Topic < weakTopics[j].Topic
	})
	if len(weakTopics) > 8 {
		weakTopics = weakTopics[:8]
	}
	if weakTopics == nil {
		weakTopics = []DailyQuizWeakTopic{}
	}

	return DailyQuizAnalytics{
		UsingMemorizationBank: spec.OnlyMemorizationBank && !usedFallback,
		AvailableBySection:    avail,
		StreakDays:            streak,
		TotalQuizDays:         len(quizDays),
		TotalAnswered:         totalAns,
		Sections:              secRows,
		RecentDays:            recent,
		WeakTopics:            weakTopics,
	}
}
