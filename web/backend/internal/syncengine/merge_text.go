package syncengine

import "strings"

// tryDisjointTextMerge performs a deterministic line-based 3-way merge when two
// concurrent edits touch strictly disjoint regions of base. Overlapping edits
// return ("", false) so both variants are preserved in the conflict list.
func tryDisjointTextMerge(base, a, b string) (string, bool) {
	if a == b {
		return a, true
	}
	if a == base {
		return b, true
	}
	if b == base {
		return a, true
	}
	baseL := strings.Split(base, "\n")
	aL := strings.Split(a, "\n")
	bL := strings.Split(b, "\n")

	aStart, aEnd, aMid := lineEditSpan(baseL, aL)
	bStart, bEnd, bMid := lineEditSpan(baseL, bL)

	if aEnd <= bStart && (aStart != bStart || aEnd != bEnd) {
		out := make([]string, 0, len(baseL)+len(aMid)+len(bMid))
		out = append(out, baseL[:aStart]...)
		out = append(out, aMid...)
		out = append(out, baseL[aEnd:bStart]...)
		out = append(out, bMid...)
		out = append(out, baseL[bEnd:]...)
		return strings.Join(out, "\n"), true
	}
	if bEnd <= aStart && (aStart != bStart || aEnd != bEnd) {
		out := make([]string, 0, len(baseL)+len(aMid)+len(bMid))
		out = append(out, baseL[:bStart]...)
		out = append(out, bMid...)
		out = append(out, baseL[bEnd:aStart]...)
		out = append(out, aMid...)
		out = append(out, baseL[aEnd:]...)
		return strings.Join(out, "\n"), true
	}
	return "", false
}

func lineEditSpan(base, edited []string) (start, end int, mid []string) {
	p := 0
	for p < len(base) && p < len(edited) && base[p] == edited[p] {
		p++
	}
	s := 0
	for s < len(base)-p && s < len(edited)-p && base[len(base)-1-s] == edited[len(edited)-1-s] {
		s++
	}
	return p, len(base) - s, edited[p : len(edited)-s]
}

// commonAncestorStringBase returns the latest string write causally seen by both a and b,
// falling back to initialBase when the concurrent writes branched directly from initial state.
func commonAncestorStringBase(initialBase any, writes []fieldWrite, a, b opOrigin) string {
	var anc []fieldWrite
	for _, w := range writes {
		if a.dominates(w.opOrigin) && b.dominates(w.opOrigin) {
			if _, ok := w.Value.(string); ok {
				anc = append(anc, w)
			}
		}
	}
	if len(anc) > 0 {
		var maxAnc []fieldWrite
		for _, w := range anc {
			dom := false
			for _, other := range anc {
				if other.dominates(w.opOrigin) {
					dom = true
					break
				}
			}
			if !dom {
				maxAnc = append(maxAnc, w)
			}
		}
		if len(maxAnc) == 1 {
			return maxAnc[0].Value.(string)
		}
		if len(maxAnc) == 2 {
			prevBase := commonAncestorStringBase(initialBase, writes, maxAnc[0].opOrigin, maxAnc[1].opOrigin)
			if merged, ok := tryDisjointTextMerge(prevBase, maxAnc[0].Value.(string), maxAnc[1].Value.(string)); ok {
				return merged
			}
		}
	}
	s, _ := initialBase.(string)
	return s
}
