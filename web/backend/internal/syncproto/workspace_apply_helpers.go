package syncproto

import "fmt"

func materializeGoalWorkspace(ws map[string]any, goalID string, settings localWorkspaceSettings, forSwift bool) map[string]any {
	if ws == nil {
		return nil
	}
	out := cloneMap(ws)
	convertMillisFieldsToApple(out, "currentDay")
	if forSwift {
		upperKeyIfPresent(out, "activePhaseID")
	}
	if d, ok := settings.restDismissedByGoal[goalID]; ok && d != "" {
		out["restPromptDismissedDay"] = d
	}
	if cats, ok := out["categories"].([]any); ok {
		for i, c := range cats {
			cm := cloneMap(c.(map[string]any))
			if forSwift {
				cm["id"] = upperUUIDIfNeeded(cm["id"])
			}
			cats[i] = cm
		}
	}
	if tasks, ok := out["tasks"].([]any); ok {
		for i, t := range tasks {
			tm := cloneMap(t.(map[string]any))
			tid := normUUID(fmt.Sprint(tm["id"]))
			convertMillisFieldsToApple(tm, "scheduledDate", "createdAt", "stateChangedAt", "advanceDate")
			if sel, ok := settings.selectedOptionByTask[tid]; ok && sel != "" {
				tm["selectedOptionID"] = sel
			}
			if forSwift {
				upperKeyIfPresent(tm, "id", "categoryID", "selectedOptionID")
				if pids, ok := tm["phaseIDs"].([]any); ok {
					for pi := range pids {
						pids[pi] = upperUUIDIfNeeded(pids[pi])
					}
				}
				if opts, ok := tm["options"].([]any); ok {
					for oi, o := range opts {
						om := cloneMap(o.(map[string]any))
						om["id"] = upperUUIDIfNeeded(om["id"])
						opts[oi] = om
					}
				}
				if m, ok := tm["optionCompleted"].(map[string]any); ok {
					tm["optionCompleted"] = mapToSwiftFlatArray(m)
				}
			}
			tasks[i] = tm
		}
	}
	materializeGoalWorkspaceExtras(out, forSwift)
	return out
}

func materializeGoalWorkspaceExtras(out map[string]any, forSwift bool) {
	if leaves, ok := out["leaves"].([]any); ok {
		for i, l := range leaves {
			lm := cloneMap(l.(map[string]any))
			convertMillisFieldsToApple(lm, "start")
			if forSwift {
				lm["id"] = upperUUIDIfNeeded(lm["id"])
			}
			leaves[i] = lm
		}
	}
	if drs, ok := out["dayRecords"].(map[string]any); ok {
		for dk, v := range drs {
			dm := cloneMap(v.(map[string]any))
			convertMillisFieldsToApple(dm, "date", "updatedAt")
			if forSwift {
				if m, ok := dm["legacyCredit"].(map[string]any); ok {
					dm["legacyCredit"] = mapToSwiftFlatArray(m)
				}
				if del, ok := dm["deletedTaskIDs"].([]any); ok {
					for i := range del {
						del[i] = upperUUIDIfNeeded(del[i])
					}
				}
				if rows, ok := dm["tasks"].([]any); ok {
					for ri, r := range rows {
						rm := cloneMap(r.(map[string]any))
						rm["id"] = upperUUIDIfNeeded(rm["id"])
						for _, sub := range []string{"options", "optionProgress"} {
							if arr, ok := rm[sub].([]any); ok {
								for si, it := range arr {
									im := cloneMap(it.(map[string]any))
									im["id"] = upperUUIDIfNeeded(im["id"])
									arr[si] = im
								}
							}
						}
						rows[ri] = rm
					}
				}
			}
			drs[dk] = dm
		}
	}
	materializeGoalWorkspaceAuxLists(out, forSwift)
}

func materializeGoalWorkspaceAuxLists(out map[string]any, forSwift bool) {
	if arr, ok := out["taskLifecycleRecords"].([]any); ok {
		for i, x := range arr {
			m := cloneMap(x.(map[string]any))
			convertMillisFieldsToApple(m, "date")
			if forSwift {
				m["id"], m["taskID"] = upperUUIDIfNeeded(m["id"]), upperUUIDIfNeeded(m["taskID"])
			}
			arr[i] = m
		}
	}
	if arr, ok := out["taskNotes"].([]any); ok {
		for i, x := range arr {
			m := cloneMap(x.(map[string]any))
			convertMillisFieldsToApple(m, "day", "updatedAt")
			if forSwift {
				m["id"], m["taskID"] = upperUUIDIfNeeded(m["id"]), upperUUIDIfNeeded(m["taskID"])
			}
			arr[i] = m
		}
	}
	if arr, ok := out["taskWorkConversions"].([]any); ok {
		for i, x := range arr {
			m := cloneMap(x.(map[string]any))
			convertMillisFieldsToApple(m, "throughDay")
			if forSwift {
				m["taskID"] = upperUUIDIfNeeded(m["taskID"])
			}
			arr[i] = m
		}
	}
	if arr, ok := out["taskOptionAllocations"].([]any); ok && forSwift {
		for i, x := range arr {
			m := cloneMap(x.(map[string]any))
			m["taskID"], m["optionID"] = upperUUIDIfNeeded(m["taskID"]), upperUUIDIfNeeded(m["optionID"])
			arr[i] = m
		}
	}
	if arr, ok := out["goalPhases"].([]any); ok {
		for i, x := range arr {
			m := cloneMap(x.(map[string]any))
			convertMillisFieldsToApple(m, "endedAt")
			if forSwift {
				m["id"] = upperUUIDIfNeeded(m["id"])
			}
			if ivs, ok := m["intervals"].([]any); ok {
				for ii, iv := range ivs {
					ivm := cloneMap(iv.(map[string]any))
					convertMillisFieldsToApple(ivm, "start", "end")
					ivs[ii] = ivm
				}
			}
			arr[i] = m
		}
	}
}
