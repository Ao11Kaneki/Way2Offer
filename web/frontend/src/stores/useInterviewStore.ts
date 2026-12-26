import { create } from 'zustand'
import { interviewApi } from '@/lib/interviewApi'
import type { AIProfilesResponse, InterviewOverview } from '@/lib/interviewTypes'
import type { ExternalInterviewDetail } from '@/lib/libraryTypes'
import { useAppStore } from './useAppStore'

export type InterviewModal =
  | {
      kind: 'setup'
      initialMode: 'interview' | 'memorization'
      initialSource?: 'daily' | 'jd' | 'ai'
      preselectedJdId?: string
    }
  | { kind: 'jds'; initialJdId?: string }
  | {
      kind: 'freeSetup'
      preselectedJdId?: string
      previousSessionId?: string
      preselectedExternalInterview?: ExternalInterviewDetail
    }
  | { kind: 'importReceipt' }
  | null

interface InterviewStoreState {
  overview: InterviewOverview | null
  aiProfiles: AIProfilesResponse | null
  loading: boolean
  busyLabel: string | null

  mainTab: 'practice' | 'history'
  reviewSubTab: 'records' | 'review'
  selectedHistoryKey: string | null // "bank:<id>" | "free:<id>" | "mem:<id>"
  activeBankSessionId: string | null
  activeFreeSessionId: string | null
  modal: InterviewModal

  load: () => Promise<void>
  loadAIProfiles: () => Promise<void>
  applyOverview: (ov: InterviewOverview) => void
  run: (op: () => Promise<InterviewOverview>, toast?: string, busyText?: string) => Promise<InterviewOverview | null>

  setMainTab: (tab: 'practice' | 'history') => void
  setReviewSubTab: (sub: 'records' | 'review') => void
  openHistoryItem: (key: string) => void
  setActiveBankSessionId: (id: string | null) => void
  setActiveFreeSessionId: (id: string | null) => void
  setModal: (m: InterviewModal) => void
}

export const useInterviewStore = create<InterviewStoreState>((set) => ({
  overview: null,
  aiProfiles: null,
  loading: false,
  busyLabel: null,
  mainTab: 'practice',
  reviewSubTab: 'records',
  selectedHistoryKey: null,
  activeBankSessionId: null,
  activeFreeSessionId: null,
  modal: null,

  applyOverview: (ov) => set({ overview: ov }),

  load: async () => {
    set({ loading: true })
    try {
      const [ov, ai] = await Promise.all([
        interviewApi.getOverview(),
        interviewApi.getAIProfiles(),
      ])
      set({ overview: ov, aiProfiles: ai })
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载面试中心失败', 'failure')
    } finally {
      set({ loading: false })
    }
  },

  loadAIProfiles: async () => {
    try {
      const ai = await interviewApi.getAIProfiles()
      set({ aiProfiles: ai })
    } catch {
      // ignore
    }
  },

  run: async (op, toast, busyText) => {
    if (busyText) set({ busyLabel: busyText })
    try {
      const ov = await op()
      set({ overview: ov })
      if (toast) useAppStore.getState().showToast(toast, 'success')
      return ov
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '操作失败', 'failure')
      return null
    } finally {
      if (busyText) set({ busyLabel: null })
    }
  },

  setMainTab: (mainTab) => set({ mainTab }),
  setReviewSubTab: (reviewSubTab) => set({ reviewSubTab }),
  openHistoryItem: (key) => {
    set({
      mainTab: 'history',
      reviewSubTab: 'records',
      selectedHistoryKey: key,
      activeBankSessionId: null,
      activeFreeSessionId: null,
    })
    useAppStore.getState().setRoute({ kind: 'interview' })
  },
  setActiveBankSessionId: (activeBankSessionId) => {
    set({ activeBankSessionId, activeFreeSessionId: null, mainTab: 'practice' })
    if (activeBankSessionId) useAppStore.getState().setRoute({ kind: 'interview' })
  },
  setActiveFreeSessionId: (activeFreeSessionId) => {
    set({ activeFreeSessionId, activeBankSessionId: null, mainTab: 'practice' })
    if (activeFreeSessionId) useAppStore.getState().setRoute({ kind: 'interview' })
  },
  setModal: (modal) => set({ modal }),
}))
