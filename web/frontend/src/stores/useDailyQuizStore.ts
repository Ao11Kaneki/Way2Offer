import { create } from 'zustand'
import { dailyQuizApi, type DailyQuizOverview } from '@/lib/dailyQuizApi'
import type { BankSession } from '@/lib/interviewTypes'
import type { DailyQuizSpec } from '@/lib/quotaTypes'
import { useAppStore } from './useAppStore'
import { useQuotaStore } from './useQuotaStore'

export type DailyQuizModalKind = 'config' | 'quiz' | 'analytics' | null

interface DailyQuizStoreState {
  overview: DailyQuizOverview | null
  activeSession: BankSession | null
  modal: DailyQuizModalKind
  loading: boolean
  busy: boolean
  setModal: (modal: DailyQuizModalKind) => void
  setActiveSession: (session: BankSession | null) => void
  load: (silent?: boolean) => Promise<void>
  saveConfig: (payload: {
    enabled: boolean
    completionRequired: boolean
    spec: DailyQuizSpec
    regenerateToday?: boolean
  }) => Promise<boolean>
  startOrResume: (opts?: { extra?: boolean; questionIds?: string[]; title?: string }) => Promise<boolean>
  submitAnswer: (
    sessionId: string,
    payload: {
      eventId: string
      disposition: 'known' | 'vague' | 'unknown' | 'answered' | 'skipped'
      answerText?: string
      gradeWithAI?: boolean
    },
  ) => Promise<BankSession | null>
}

export const useDailyQuizStore = create<DailyQuizStoreState>((set, get) => ({
  overview: null,
  activeSession: null,
  modal: null,
  loading: false,
  busy: false,

  setModal: (modal) => set({ modal }),
  setActiveSession: (activeSession) => set({ activeSession }),

  load: async (silent = false) => {
    if (!silent) set({ loading: true })
    try {
      const res = await dailyQuizApi.getOverview()
      const curActive = get().activeSession
      let nextActive = curActive
      if (curActive) {
        if (res.dailyQuiz.todaySession?.session_id === curActive.session_id) {
          nextActive = res.dailyQuiz.todaySession
        } else {
          const matchedExtra = res.dailyQuiz.extraSessions.find((s) => s.session_id === curActive.session_id)
          if (matchedExtra) nextActive = matchedExtra
        }
      }
      set({ overview: res.dailyQuiz, activeSession: nextActive })
    } catch (err) {
      if (!silent) {
        useAppStore.getState().showToast(err instanceof Error ? err.message : '加载每日小测失败', 'failure')
      }
    } finally {
      if (!silent) set({ loading: false })
    }
  },

  saveConfig: async (payload) => {
    set({ busy: true })
    try {
      const res = await dailyQuizApi.updateConfig(payload)
      useQuotaStore.getState().applyWorkspace(res.workspace)
      set({ overview: res.dailyQuiz })
      useAppStore.getState().showToast(payload.enabled ? '已保存每日小测配比' : '已暂停每日小测')
      return true
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '保存小测配置失败', 'failure')
      return false
    } finally {
      set({ busy: false })
    }
  },

  startOrResume: async (opts) => {
    set({ busy: true })
    try {
      const res = await dailyQuizApi.startQuiz(opts)
      useQuotaStore.getState().applyWorkspace(res.workspace)
      const sess = res.session ?? res.dailyQuiz.todaySession ?? null
      set({ overview: res.dailyQuiz, activeSession: sess, modal: sess ? 'quiz' : get().modal })
      return Boolean(sess)
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '启动每日小测失败', 'failure')
      return false
    } finally {
      set({ busy: false })
    }
  },

  submitAnswer: async (sessionId, payload) => {
    set({ busy: true })
    try {
      const res = await dailyQuizApi.answerQuestion(sessionId, payload)
      useQuotaStore.getState().applyWorkspace(res.workspace)
      const sess = res.session ?? null
      set({ overview: res.dailyQuiz, activeSession: sess })
      return sess
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '提交小测结果失败', 'failure')
      return null
    } finally {
      set({ busy: false })
    }
  },
}))
