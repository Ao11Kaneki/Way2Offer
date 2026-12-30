import { create } from 'zustand'
import { libraryApi } from '@/lib/libraryApi'
import type {
  CodeTopCatalog,
  ExternalInterviewDetail,
  ExternalInterviewSummary,
  LibrarySnapshot,
} from '@/lib/libraryTypes'
import { useAppStore } from './useAppStore'

export type LibraryScope =
  | { kind: 'all' }
  | { kind: 'memorization' }
  | { kind: 'company' }
  | { kind: 'personalInterviews' }
  | { kind: 'externalInterviews' }
  | { kind: 'resumes' }
  | { kind: 'algorithms' }
  | { kind: 'hot100' }
  | { kind: 'group'; id: string }

export type DetailTab =
  | { kind: 'question'; id: string }
  | { kind: 'projectDoc'; id: string }
  | { kind: 'experienceDoc'; id: string }
  | { kind: 'personalInterview'; id: string }
  | { kind: 'externalInterview'; id: string }
  | { kind: 'resume'; id: string }

export function detailTabKey(tab: DetailTab): string {
  return `${tab.kind}:${tab.id}`
}

export type LibraryModal =
  | {
      kind: 'newQuestion'
      defaultSection?: string
      defaultEntityId?: string
      defaultTopic?: string
      defaultTitle?: string
      defaultAnswer?: string
      onCreated?: (questionId: string) => void
    }
  | { kind: 'editQuestion'; questionId: string }
  | { kind: 'topicManager' }
  | { kind: 'newProject' }
  | { kind: 'newExperience' }
  | { kind: 'newDoc'; docKind: 'project' | 'experience'; defaultEntityId?: string }
  | { kind: 'newPersonalInterview'; previousInterviewId?: string }
  | {
      kind: 'importWorkbench'
      optimize?: boolean
      scenario?: 'project' | 'experience' | 'knowledge' | 'interview'
      personal?: boolean
    }
  | null

interface LibraryStoreState {
  snapshot: LibrarySnapshot | null
  loading: boolean
  defaultScopeApplied: boolean
  scope: LibraryScope
  selectedSubtopic: string | null
  expandedKnowledgeFamilies: Record<string, boolean>
  memorizationOnly: boolean
  starredOnly: boolean
  algoSolvedFilter: 'all' | 'solved' | 'unsolved'
  memoSectionFilter: string
  search: string
  companyQuery: string
  companyGroupFilter: string | null
  editMode: boolean
  focusDetail: boolean
  tabs: DetailTab[]
  activeTabKey: string | null
  dirtyTabKey: string | null
  tabScrollPositions: Record<string, number>
  lastReplaced: { prevTab: DetailTab; replacedKey: string; index: number; at: number } | null
  selectedResumeId: string | null
  selectedPersonalInterviewId: string | null
  selectedExternalInterviewId: string | null
  externalInterviews: ExternalInterviewSummary[]
  externalInterviewsLoaded: boolean
  externalInterviewDetails: Record<string, ExternalInterviewDetail>
  activeCodeTopCompanyId: number | null
  companyCatalogs: Record<number, CodeTopCatalog>
  companyTopN: Record<number, number>
  modal: LibraryModal

  load: () => Promise<void>
  loadExternalInterviews: (force?: boolean) => Promise<void>
  loadExternalInterviewDetail: (id: string) => Promise<ExternalInterviewDetail | null>
  adjustExternalInterviewPracticeCount: (id: string, delta: number) => Promise<number | null>
  applySnapshot: (snap: LibrarySnapshot) => void
  run: (op: () => Promise<LibrarySnapshot>, toast?: string) => Promise<LibrarySnapshot | null>
  setScope: (scope: LibraryScope) => void
  setSelectedSubtopic: (sub: string | null) => void
  selectSubtopic: (groupId: string, sub: string) => void
  toggleKnowledgeFamily: (groupId: string) => void
  setMemorizationOnly: (v: boolean) => void
  setStarredOnly: (v: boolean) => void
  setAlgoSolvedFilter: (v: 'all' | 'solved' | 'unsolved') => void
  setMemoSectionFilter: (sec: string) => void
  setSearch: (q: string) => void
  setCompanyQuery: (q: string) => void
  setCompanyGroupFilter: (gid: string | null) => void
  setEditMode: (v: boolean) => void
  setFocusDetail: (v: boolean) => void
  setDirtyTabKey: (key: string | null) => void
  setTabScrollPosition: (key: string, top: number) => void
  setModal: (m: LibraryModal) => void
  setSelectedResumeId: (id: string | null) => void
  setSelectedPersonalInterviewId: (id: string | null) => void
  setSelectedExternalInterviewId: (id: string | null) => void
  setActiveCodeTopCompany: (companyId: number | null) => Promise<void>
  setCompanyTopN: (companyId: number, topN: number) => void

  openTab: (tab: DetailTab, options?: { newTab?: boolean }) => void
  selectTab: (key: string) => void
  closeTab: (key: string) => void
  closeOtherTabs: (key: string) => void
  closeRightTabs: (key: string) => void
  closeAllTabs: () => void
  moveTab: (from: number, to: number) => void
  openQuestionByDisplayID: (displayID: string) => void
}

export const useLibraryStore = create<LibraryStoreState>((set, get) => ({
  snapshot: null,
  loading: false,
  defaultScopeApplied: false,
  scope: { kind: 'all' },
  selectedSubtopic: null,
  expandedKnowledgeFamilies: {},
  memorizationOnly: false,
  starredOnly: false,
  algoSolvedFilter: 'all',
  memoSectionFilter: '全部',
  search: '',
  companyQuery: '',
  companyGroupFilter: null,
  editMode: false,
  focusDetail: false,
  tabs: [],
  activeTabKey: null,
  dirtyTabKey: null,
  tabScrollPositions: {},
  lastReplaced: null,
  selectedResumeId: null,
  selectedPersonalInterviewId: null,
  selectedExternalInterviewId: null,
  externalInterviews: [],
  externalInterviewsLoaded: false,
  externalInterviewDetails: {},
  activeCodeTopCompanyId: null,
  companyCatalogs: {},
  companyTopN: {},
  modal: null,

  applySnapshot: (snap) => {
    const state = get()
    const qIds = new Set(snap.bank.questions.map((q) => q.id))
    const pDocIds = new Set(snap.projectDocs.map((d) => d.id))
    const eDocIds = new Set(snap.experienceDocs.map((d) => d.id))
    const piIds = new Set((snap.bank.personal_interviews ?? []).map((p) => p.id))
    const resumeIds = new Set(snap.resumes.map((r) => r.id))
    const validTabs = state.tabs.filter((t) => {
      if (t.kind === 'question') return qIds.has(t.id)
      if (t.kind === 'projectDoc') return pDocIds.has(t.id)
      if (t.kind === 'experienceDoc') return eDocIds.has(t.id)
      if (t.kind === 'personalInterview') return piIds.has(t.id)
      if (t.kind === 'externalInterview') return true
      return resumeIds.has(t.id)
    })
    let nextActive = state.activeTabKey
    if (nextActive && !validTabs.some((t) => detailTabKey(t) === nextActive)) {
      nextActive = validTabs[validTabs.length - 1] ? detailTabKey(validTabs[validTabs.length - 1]) : null
    }
    const nextResume =
      state.selectedResumeId && snap.resumes.some((r) => r.id === state.selectedResumeId)
        ? state.selectedResumeId
        : snap.resumes[0]?.id ?? null
    const pis = snap.bank.personal_interviews ?? []
    const nextPI =
      state.selectedPersonalInterviewId && pis.some((p) => p.id === state.selectedPersonalInterviewId)
        ? state.selectedPersonalInterviewId
        : pis[0]?.id ?? null

    const applyDefaultMemo =
      !state.defaultScopeApplied &&
      state.scope.kind === 'all' &&
      useAppStore.getState().defaultLibraryMemorization

    const curScope = state.scope
    const nextScope =
      applyDefaultMemo
        ? ({ kind: 'memorization' } as const)
        : curScope.kind === 'group' && !snap.groups.some((g) => g.id === curScope.id)
          ? ({ kind: 'all' } as const)
          : curScope

    set({
      snapshot: snap,
      defaultScopeApplied: true,
      scope: nextScope,
      ...(nextScope.kind !== 'group' || (curScope.kind === 'group' && curScope.id !== nextScope.id)
        ? { selectedSubtopic: null }
        : {}),
      ...(applyDefaultMemo ? { memorizationOnly: true } : {}),
      tabs: validTabs,
      activeTabKey: nextActive,
      focusDetail: validTabs.length === 0 ? false : state.focusDetail,
      selectedResumeId: nextResume,
      selectedPersonalInterviewId: nextPI,
    })
  },

  load: async () => {
    set({ loading: true })
    try {
      const snap = await libraryApi.getSnapshot()
      get().applySnapshot(snap)
      void get().loadExternalInterviews(true)
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载知识库失败', 'failure')
    } finally {
      set({ loading: false })
    }
  },

  loadExternalInterviews: async (force = false) => {
    if (!force && get().externalInterviewsLoaded) return
    try {
      const res = await libraryApi.listExternalInterviews()
      const list = res.interviews ?? []
      const validExtIDs = new Set(list.map((x) => x.id))
      const summaryById = new Map(list.map((x) => [x.id, x]))
      set((s) => {
        const nextTabs = s.tabs.filter((t) => t.kind !== 'externalInterview' || validExtIDs.has(t.id))
        const nextActive =
          s.activeTabKey && !nextTabs.some((t) => detailTabKey(t) === s.activeTabKey)
            ? nextTabs[nextTabs.length - 1]
              ? detailTabKey(nextTabs[nextTabs.length - 1])
              : null
            : s.activeTabKey
        const prunedDetails: Record<string, ExternalInterviewDetail> = {}
        for (const [k, v] of Object.entries(s.externalInterviewDetails)) {
          if (validExtIDs.has(k)) {
            prunedDetails[k] = { ...v, practiceCount: summaryById.get(k)?.practiceCount ?? v.practiceCount }
          }
        }
        return {
          externalInterviews: list,
          externalInterviewsLoaded: true,
          externalInterviewDetails: prunedDetails,
          tabs: nextTabs,
          activeTabKey: nextActive,
          focusDetail: nextTabs.length === 0 ? false : s.focusDetail,
          selectedExternalInterviewId:
            s.selectedExternalInterviewId && validExtIDs.has(s.selectedExternalInterviewId)
              ? s.selectedExternalInterviewId
              : list[0]?.id ?? null,
        }
      })
    } catch {
      set({ externalInterviewsLoaded: true })
    }
  },

  loadExternalInterviewDetail: async (id) => {
    const cached = get().externalInterviewDetails[id]
    if (cached) return cached
    try {
      const res = await libraryApi.getExternalInterview(id)
      if (res.interview) {
        set((s) => ({
          externalInterviewDetails: { ...s.externalInterviewDetails, [id]: res.interview },
        }))
        return res.interview
      }
      return null
    } catch {
      return null
    }
  },

  adjustExternalInterviewPracticeCount: async (id, delta) => {
    try {
      const res = await libraryApi.adjustExternalInterviewPractice(id, delta)
      const next = res.practiceCount ?? 0
      set((s) => ({
        externalInterviews: s.externalInterviews.map((iv) =>
          iv.id === id ? { ...iv, practiceCount: next } : iv,
        ),
        externalInterviewDetails: s.externalInterviewDetails[id]
          ? {
              ...s.externalInterviewDetails,
              [id]: { ...s.externalInterviewDetails[id], practiceCount: next },
            }
          : s.externalInterviewDetails,
      }))
      return next
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '更新练习次数失败', 'failure')
      return null
    }
  },

  run: async (op, toast) => {
    try {
      const snap = await op()
      get().applySnapshot(snap)
      if (toast) useAppStore.getState().showToast(toast, 'success')
      return snap
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '操作失败', 'failure')
      return null
    }
  },

  setScope: (scope) => {
    const state = get()
    if (scope.kind === 'memorization') {
      set({ scope, selectedSubtopic: null, memorizationOnly: true, defaultScopeApplied: true, focusDetail: false })
    } else if (scope.kind === 'all') {
      set({ scope, selectedSubtopic: null, memorizationOnly: false, defaultScopeApplied: true, focusDetail: false })
    } else if (scope.kind === 'personalInterviews') {
      set({ scope, selectedSubtopic: null, defaultScopeApplied: true, focusDetail: false })
      const active = state.tabs.find((t) => detailTabKey(t) === state.activeTabKey)
      if (!active || active.kind !== 'personalInterview') {
        const targetId = state.selectedPersonalInterviewId ?? state.snapshot?.bank.personal_interviews?.[0]?.id
        if (targetId) get().openTab({ kind: 'personalInterview', id: targetId }, { newTab: true })
      }
    } else if (scope.kind === 'externalInterviews') {
      set({ scope, selectedSubtopic: null, defaultScopeApplied: true, focusDetail: false })
      if (!state.externalInterviewsLoaded) void get().loadExternalInterviews()
      const active = state.tabs.find((t) => detailTabKey(t) === state.activeTabKey)
      if (!active || active.kind !== 'externalInterview') {
        const targetId = state.selectedExternalInterviewId ?? state.externalInterviews[0]?.id
        if (targetId) get().openTab({ kind: 'externalInterview', id: targetId }, { newTab: true })
      }
    } else if (scope.kind === 'resumes') {
      set({ scope, selectedSubtopic: null, defaultScopeApplied: true, focusDetail: false })
      const active = state.tabs.find((t) => detailTabKey(t) === state.activeTabKey)
      if (!active || active.kind !== 'resume') {
        const targetId = state.selectedResumeId ?? state.snapshot?.resumes?.[0]?.id
        if (targetId) get().openTab({ kind: 'resume', id: targetId }, { newTab: true })
      }
    } else {
      set({ scope, selectedSubtopic: null, defaultScopeApplied: true, focusDetail: false })
    }
  },

  setSelectedSubtopic: (selectedSubtopic) => set({ selectedSubtopic }),
  selectSubtopic: (groupId, sub) =>
    set((s) => ({
      scope: { kind: 'group', id: groupId },
      selectedSubtopic: sub,
      defaultScopeApplied: true,
      focusDetail: false,
      expandedKnowledgeFamilies: { ...s.expandedKnowledgeFamilies, [groupId]: true },
    })),
  toggleKnowledgeFamily: (groupId) =>
    set((s) => ({
      expandedKnowledgeFamilies: {
        ...s.expandedKnowledgeFamilies,
        [groupId]: !s.expandedKnowledgeFamilies[groupId],
      },
    })),

  setMemorizationOnly: (memorizationOnly) => set({ memorizationOnly }),
  setStarredOnly: (starredOnly) => set({ starredOnly }),
  setAlgoSolvedFilter: (algoSolvedFilter) => set({ algoSolvedFilter }),
  setMemoSectionFilter: (memoSectionFilter) => set({ memoSectionFilter }),
  setSearch: (search) => set({ search }),
  setCompanyQuery: (companyQuery) => set({ companyQuery, companyGroupFilter: null }),
  setCompanyGroupFilter: (companyGroupFilter) => set({ companyGroupFilter }),
  setEditMode: (editMode) => set({ editMode }),
  setFocusDetail: (focusDetail) => set({ focusDetail }),
  setDirtyTabKey: (dirtyTabKey) => set({ dirtyTabKey }),
  setTabScrollPosition: (key, top) =>
    set((s) => ({ tabScrollPositions: { ...s.tabScrollPositions, [key]: top } })),
  setModal: (modal) => set({ modal }),
  setSelectedResumeId: (selectedResumeId) => set({ selectedResumeId }),
  setSelectedPersonalInterviewId: (selectedPersonalInterviewId) => set({ selectedPersonalInterviewId }),
  setSelectedExternalInterviewId: (selectedExternalInterviewId) => set({ selectedExternalInterviewId }),

  setActiveCodeTopCompany: async (companyId) => {
    set({ activeCodeTopCompanyId: companyId })
    if (companyId == null) return
    if (get().companyCatalogs[companyId]) return
    try {
      const res = await libraryApi.getCodeTopCompany(companyId)
      set((s) => ({
        companyCatalogs: { ...s.companyCatalogs, [companyId]: res.catalog },
      }))
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载企业排名失败', 'failure')
    }
  },

  setCompanyTopN: (companyId, topN) =>
    set((s) => ({ companyTopN: { ...s.companyTopN, [companyId]: topN } })),

  openTab: (tab, options) => {
    const key = detailTabKey(tab)
    const { tabs, activeTabKey, dirtyTabKey, lastReplaced } = get()
    if (dirtyTabKey && dirtyTabKey === activeTabKey && dirtyTabKey !== key) {
      if (!window.confirm('当前标签页有未保存的编辑，切换将放弃修改，确定继续吗？')) return
      set({ dirtyTabKey: null })
    }
    const selectionPatch =
      tab.kind === 'personalInterview'
        ? { selectedPersonalInterviewId: tab.id }
        : tab.kind === 'externalInterview'
          ? { selectedExternalInterviewId: tab.id }
          : tab.kind === 'resume'
            ? { selectedResumeId: tab.id }
            : {}

    if (
      options?.newTab &&
      lastReplaced &&
      lastReplaced.replacedKey === key &&
      Date.now() - lastReplaced.at < 700
    ) {
      const prevKey = detailTabKey(lastReplaced.prevTab)
      if (!tabs.some((t) => detailTabKey(t) === prevKey)) {
        const restored = [...tabs]
        const insertAt = Math.min(lastReplaced.index, restored.length)
        restored.splice(insertAt, 0, lastReplaced.prevTab)
        set({ tabs: restored, activeTabKey: key, lastReplaced: null, ...selectionPatch })
        return
      }
    }

    if (tabs.some((t) => detailTabKey(t) === key)) {
      set({ activeTabKey: key, ...selectionPatch })
      return
    }
    if (options?.newTab || tabs.length === 0 || !activeTabKey) {
      set({ tabs: [...tabs, tab], activeTabKey: key, lastReplaced: null, ...selectionPatch })
      return
    }
    const idx = tabs.findIndex((t) => detailTabKey(t) === activeTabKey)
    if (idx < 0) {
      set({ tabs: [...tabs, tab], activeTabKey: key, lastReplaced: null, ...selectionPatch })
      return
    }
    const prevTab = tabs[idx]
    const next = [...tabs]
    next[idx] = tab
    set({
      tabs: next,
      activeTabKey: key,
      lastReplaced: { prevTab, replacedKey: key, index: idx, at: Date.now() },
      ...selectionPatch,
    })
  },

  selectTab: (activeTabKey) => {
    const state = get()
    if (state.dirtyTabKey && state.dirtyTabKey === state.activeTabKey && state.dirtyTabKey !== activeTabKey) {
      if (!window.confirm('当前标签页有未保存的编辑，切换将放弃修改，确定继续吗？')) return
      set({ dirtyTabKey: null })
    }
    const tab = state.tabs.find((t) => detailTabKey(t) === activeTabKey)
    if (tab?.kind === 'personalInterview') {
      set({ activeTabKey, selectedPersonalInterviewId: tab.id })
    } else if (tab?.kind === 'externalInterview') {
      set({ activeTabKey, selectedExternalInterviewId: tab.id })
    } else if (tab?.kind === 'resume') {
      set({ activeTabKey, selectedResumeId: tab.id })
    } else {
      set({ activeTabKey })
    }
  },

  closeTab: (key) => {
    const { tabs, activeTabKey, dirtyTabKey, tabScrollPositions } = get()
    if (dirtyTabKey && dirtyTabKey === key) {
      if (!window.confirm('该标签页有未保存的编辑，关闭将放弃修改，确定继续吗？')) return
    }
    const idx = tabs.findIndex((t) => detailTabKey(t) === key)
    if (idx < 0) return
    const next = tabs.filter((t) => detailTabKey(t) !== key)
    let nextActive = activeTabKey
    if (activeTabKey === key) {
      const neighbor = next[Math.min(idx, next.length - 1)]
      nextActive = neighbor ? detailTabKey(neighbor) : null
    }
    const nextScroll = { ...tabScrollPositions }
    delete nextScroll[key]
    set({
      tabs: next,
      activeTabKey: nextActive,
      tabScrollPositions: nextScroll,
      ...(dirtyTabKey === key ? { dirtyTabKey: null } : {}),
      ...(next.length === 0 ? { focusDetail: false } : {}),
    })
  },

  closeOtherTabs: (key) => {
    const { dirtyTabKey, tabScrollPositions } = get()
    if (dirtyTabKey && dirtyTabKey !== key) {
      if (!window.confirm('其他标签页有未保存的编辑，关闭将放弃修改，确定继续吗？')) return
    }
    const kept = get().tabs.filter((t) => detailTabKey(t) === key)
    const nextScroll = kept[0] && key in tabScrollPositions ? { [key]: tabScrollPositions[key] } : {}
    set({
      tabs: kept,
      activeTabKey: kept[0] ? key : null,
      tabScrollPositions: nextScroll,
      ...(dirtyTabKey && dirtyTabKey !== key ? { dirtyTabKey: null } : {}),
    })
  },

  closeRightTabs: (key) => {
    const { tabs, activeTabKey, dirtyTabKey, tabScrollPositions } = get()
    const idx = tabs.findIndex((t) => detailTabKey(t) === key)
    if (idx < 0) return
    const next = tabs.slice(0, idx + 1)
    const dirtyRemoved = Boolean(dirtyTabKey && !next.some((t) => detailTabKey(t) === dirtyTabKey))
    if (dirtyRemoved && !window.confirm('右侧标签页有未保存的编辑，关闭将放弃修改，确定继续吗？')) return
    const stillHas = next.some((t) => detailTabKey(t) === activeTabKey)
    const liveKeys = new Set(next.map(detailTabKey))
    const nextScroll: Record<string, number> = {}
    for (const [k, v] of Object.entries(tabScrollPositions)) {
      if (liveKeys.has(k)) nextScroll[k] = v
    }
    set({
      tabs: next,
      activeTabKey: stillHas ? activeTabKey : key,
      tabScrollPositions: nextScroll,
      ...(dirtyRemoved ? { dirtyTabKey: null } : {}),
    })
  },

  closeAllTabs: () => {
    if (get().dirtyTabKey && !window.confirm('当前标签页有未保存的编辑，关闭全部将放弃修改，确定继续吗？')) return
    set({ tabs: [], activeTabKey: null, dirtyTabKey: null, focusDetail: false, tabScrollPositions: {} })
  },

  moveTab: (from, to) => {
    const next = [...get().tabs]
    if (from < 0 || from >= next.length || to < 0 || to >= next.length || from === to) return
    const [moved] = next.splice(from, 1)
    next.splice(to, 0, moved)
    set({ tabs: next })
  },

  openQuestionByDisplayID: (displayID) => {
    const snap = get().snapshot
    if (!snap) return
    const needle = displayID.trim().toUpperCase()
    const found = snap.bank.questions.find((q) => {
      if (q.id.toUpperCase() === needle) return true
      if ((q.section === '项目' || q.section === '实习/正职') && q.display_number) {
        const idx = q.id.lastIndexOf('-')
        if (idx >= 0) {
          const did = (q.id.slice(0, idx + 1) + String(q.display_number).padStart(3, '0')).toUpperCase()
          if (did === needle) return true
        }
      }
      return false
    })
    if (found) {
      get().openTab({ kind: 'question', id: found.id }, { newTab: true })
    } else {
      useAppStore.getState().showToast(`未在题库中找到题目 ${displayID}`, 'failure')
    }
  },
}))
