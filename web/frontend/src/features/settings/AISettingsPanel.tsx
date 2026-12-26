import { useEffect, useState } from 'react'
import { ChevronDown, CircleChevronDown, Plus, Trash2 } from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQInput, DQSwitch, DQSegmented, FieldLabel } from '@/components/dq'
import { interviewApi } from '@/lib/interviewApi'
import type { AIProfile, AIProviderPreset, APIProtocol } from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'

export function AISettingsPanel() {
  const aiProfiles = useInterviewStore((s) => s.aiProfiles)
  const loadAIProfiles = useInterviewStore((s) => s.loadAIProfiles)
  const showToast = useAppStore((s) => s.showToast)

  const [selectedId, setSelectedId] = useState<string>('')
  const [adding, setAdding] = useState(false)

  const [name, setName] = useState('')
  const [endpoint, setEndpoint] = useState('')
  const [model, setModel] = useState('')
  const [protocol, setProtocol] = useState<APIProtocol>('responses')
  const [useFullURL, setUseFullURL] = useState(false)
  const [apiKey, setApiKey] = useState('')

  const [fetchingModels, setFetchingModels] = useState(false)
  const [testing, setTesting] = useState(false)
  const [testResult, setTestResult] = useState<{ ok: boolean; msg: string } | null>(null)
  const [saving, setSaving] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => {
    void loadAIProfiles()
  }, [loadAIProfiles])

  const profiles = aiProfiles?.profiles ?? []
  const presets = aiProfiles?.presets ?? []
  const activeID = aiProfiles?.activeID ?? ''

  const currentProfile: AIProfile | null =
    profiles.find((p) => p.id === selectedId) ?? profiles.find((p) => p.id === activeID) ?? profiles[0] ?? null

  useEffect(() => {
    if (!currentProfile) return
    setSelectedId(currentProfile.id)
    setName(currentProfile.name)
    setEndpoint(currentProfile.endpoint)
    setModel(currentProfile.model)
    setProtocol(currentProfile.apiProtocol)
    setUseFullURL(currentProfile.useFullURL)
    setApiKey('')
    setTestResult(null)
    setConfirmDelete(false)
  }, [currentProfile?.id])

  const handleAddFromPreset = async (preset: AIProviderPreset) => {
    setAdding(true)
    try {
      const res = await interviewApi.createAIProfile({
        name: preset.title,
        endpoint: preset.defaultEndpoint,
        model: preset.defaultModel,
        apiProtocol: preset.defaultProtocol,
        useFullURL: false,
        apiKey: '',
        activate: profiles.length === 0,
      })
      useInterviewStore.setState({ aiProfiles: res })
      const newest = res.profiles[res.profiles.length - 1]
      if (newest) setSelectedId(newest.id)
      showToast(`已添加「${preset.title}」配置`, 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : '添加失败', 'failure')
    } finally {
      setAdding(false)
    }
  }

  const handleSave = async () => {
    if (!currentProfile) return
    setSaving(true)
    try {
      const res = await interviewApi.updateAIProfile(currentProfile.id, {
        name,
        endpoint,
        model,
        apiProtocol: protocol,
        useFullURL,
        ...(apiKey.trim() ? { apiKey: apiKey.trim() } : {}),
      })
      useInterviewStore.setState({ aiProfiles: res })
      setApiKey('')
      showToast('已保存配置', 'success')
      return true
    } catch (e) {
      showToast(e instanceof Error ? e.message : '保存失败', 'failure')
    } finally {
      setSaving(false)
    }
  }

  const handleFetchModels = async () => {
    if (!currentProfile) return
    if (dirty && !(await handleSave())) return
    setFetchingModels(true)
    try {
      const res = await interviewApi.fetchAIModels(currentProfile.id)
      await loadAIProfiles()
      if (res.models.length > 0 && !model.trim()) setModel(res.models[0])
      showToast(`已拉取 ${res.models.length} 个可用模型`, 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : '拉取模型失败', 'failure')
    } finally {
      setFetchingModels(false)
    }
  }

  const handleTest = async (save: boolean) => {
    if (!currentProfile) return
    if (save && !(await handleSave())) return
    setTesting(true)
    setTestResult(null)
    try {
      const res = await interviewApi.testAIProfile(currentProfile.id)
      setTestResult({ ok: true, msg: `连接成功 · ${res.latencyMs} ms（回复：${res.reply.slice(0, 24)}）` })
    } catch (e) {
      setTestResult({ ok: false, msg: e instanceof Error ? e.message : '连接失败' })
    } finally {
      setTesting(false)
    }
  }

  const busy = saving || testing || fetchingModels || adding
  const dirty =
    !!currentProfile &&
    (name !== currentProfile.name ||
      endpoint !== currentProfile.endpoint ||
      protocol !== currentProfile.apiProtocol ||
      useFullURL !== currentProfile.useFullURL ||
      model !== currentProfile.model ||
      !!apiKey.trim())
  const models = currentProfile?.cachedModels ?? []
  const suffix = { responses: '/responses', chatCompletions: '/chat/completions', anthropicMessages: '/messages' }
  const requestURL = useFullURL
    ? endpoint
    : endpoint
        .trim()
        .replace(/\/+$/, '')
        .replace(/\/(chat\/completions|responses|messages)$/, '') + suffix[protocol]

  async function changeProfile(id: string, remove: boolean) {
    try {
      const res = remove ? await interviewApi.deleteAIProfile(id) : await interviewApi.activateAIProfile(id)
      useInterviewStore.setState({ aiProfiles: res })
      if (remove) {
        setSelectedId('')
        setConfirmDelete(false)
      }
    } catch (e) {
      showToast(e instanceof Error ? e.message : '操作失败', 'failure')
    }
  }

  return (
    <DQCard className="space-y-3 p-[18px] text-[13px]">
      <h3 className="font-semibold">AI 模型</h3>
      <div className="flex flex-wrap items-center gap-2">
        {profiles.map((p) => (
          <button
            key={p.id}
            type="button"
            disabled={busy}
            onClick={() => setSelectedId(p.id)}
            title={p.model}
            aria-pressed={p.id === currentProfile?.id}
            className="inline-flex max-w-full cursor-pointer items-center gap-1 rounded-full border border-dq-line px-2.5 py-0.5 text-[12px] hover:bg-dq-hover aria-pressed:border-dq-accent/50 aria-pressed:bg-dq-soft aria-pressed:font-semibold aria-pressed:text-dq-accent"
          >
            {p.id === activeID && <span className="size-1.5 shrink-0 rounded-full bg-dq-success" />}
            <span className="truncate">{p.name}</span>
          </button>
        ))}
        <label className="relative ml-auto flex cursor-pointer items-center gap-1 rounded-[7px] border border-dq-line bg-dq-surface px-2.5 py-1 text-[12px] font-medium text-dq-accent transition-colors hover:bg-dq-soft focus-within:ring-1 focus-within:ring-dq-accent has-[:disabled]:opacity-50">
          <Plus className="size-3.5" />
          添加配置
          <ChevronDown className="size-3" />
          <select
            aria-label="添加配置"
            disabled={busy || !presets.length}
            value=""
            className="absolute inset-0 w-full cursor-pointer opacity-0"
            onChange={(e) => {
              const preset = presets.find((p) => p.id === e.target.value)
              if (preset) void handleAddFromPreset(preset)
            }}
          >
            <option value="" disabled>
              选择预设
            </option>
            {presets.map((p) => (
              <option key={p.id} value={p.id}>
                {p.title}
              </option>
            ))}
          </select>
        </label>
      </div>
      {currentProfile && (
        <fieldset
          disabled={busy}
          className="min-w-0 space-y-3 [&_.dq-input]:h-[36px]"
          onChange={() => setTestResult(null)}
        >
          <div>
            <FieldLabel>配置名称</FieldLabel>
            <DQInput aria-label="配置名称" value={name} onChange={(e) => setName(e.target.value)} />
          </div>
          <div>
            <FieldLabel>接口协议</FieldLabel>
            <DQSegmented<APIProtocol>
              fill
              value={protocol}
              onChange={(v) => {
                setProtocol(v)
                setTestResult(null)
              }}
              className="max-sm:[&>button]:h-9 max-sm:[&>button]:px-1 max-sm:[&>button]:text-[11px] max-sm:[&>button]:whitespace-normal"
              options={[
                { value: 'responses', title: 'OpenAI Responses' },
                { value: 'chatCompletions', title: 'Chat Completions' },
                { value: 'anthropicMessages', title: 'Anthropic Messages' },
              ]}
            />
          </div>
          <div>
            <div className="mb-1 flex items-center justify-between text-[12px] text-dq-secondary">
              API 请求地址
              <span className="flex items-center gap-2">
                完整 URL
                <DQSwitch
                  ariaLabel="完整 URL"
                  checked={useFullURL}
                  onChange={(v) => {
                    setUseFullURL(v)
                    setTestResult(null)
                  }}
                />
              </span>
            </div>
            <DQInput aria-label="API 请求地址" value={endpoint} onChange={(e) => setEndpoint(e.target.value)} />
            {endpoint && !useFullURL && (
              <div className="mt-1 truncate text-[11px] text-dq-secondary" title={requestURL}>
                实际请求：<code>{requestURL}</code>
              </div>
            )}
          </div>
          <div>
            <div className="mb-1 flex items-center justify-between text-[12px] text-dq-secondary">
              模型名称
              {!!models.length && <span>已缓存 {models.length} 个可选模型</span>}
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <DQInput
                aria-label="模型名称"
                className="min-w-[160px] flex-1"
                value={model}
                onChange={(e) => setModel(e.target.value)}
              />
              <label className="relative flex h-[36px] shrink-0 cursor-pointer items-center gap-1 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 text-[12px] font-medium text-dq-accent transition-colors hover:bg-dq-soft focus-within:ring-1 focus-within:ring-dq-accent has-[:disabled]:opacity-50">
                <CircleChevronDown className="size-3.5" />
                选模型
                <ChevronDown className="size-3" />
                <select
                  aria-label="选模型"
                  className="absolute inset-0 w-full cursor-pointer opacity-0"
                  disabled={!models.length}
                  value=""
                  onChange={(e) => setModel(e.target.value)}
                >
                  <option value="" disabled>
                    选模型
                  </option>
                  {models.map((m) => (
                    <option key={m} value={m}>
                      {m}
                    </option>
                  ))}
                </select>
              </label>
              <DQButton onClick={handleFetchModels} title={dirty ? '保存当前配置并拉取模型' : '拉取模型'}>
                {fetchingModels ? '拉取中…' : '拉取模型'}
              </DQButton>
            </div>
          </div>
          <div>
            <FieldLabel>API 密钥</FieldLabel>
            <DQInput
              type="password"
              aria-label="API 密钥"
              autoComplete="new-password"
              value={apiKey}
              onChange={(e) => setApiKey(e.target.value)}
              placeholder={currentProfile.hasApiKey ? '已加密保存，留空保持不变' : '本地模型可留空'}
            />
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <DQButton prominent onClick={() => handleSave()}>
              {saving ? '保存中…' : '保存配置'}
            </DQButton>
            <DQButton
              disabled={dirty}
              title={dirty ? '有未保存的修改，请使用保存并测试' : '测试当前配置'}
              onClick={() => handleTest(false)}
            >
              {testing ? '测试中…' : '测试连接'}
            </DQButton>
            <DQButton onClick={() => handleTest(true)}>保存并测试</DQButton>
            {currentProfile.id !== activeID && (
              <DQButton onClick={() => changeProfile(currentProfile.id, false)}>设为默认</DQButton>
            )}
            {profiles.length > 1 && (
              confirmDelete ? (
                <div className="ml-auto flex items-center gap-1.5">
                  <DQButton prominent destructive onClick={() => void changeProfile(currentProfile.id, true)}>
                    确认删除
                  </DQButton>
                  <DQButton onClick={() => setConfirmDelete(false)}>取消</DQButton>
                </div>
              ) : (
                <DQIconButton
                  className="ml-auto"
                  title="删除此配置"
                  onClick={() => setConfirmDelete(true)}
                >
                  <Trash2 className="size-3.5" />
                </DQIconButton>
              )
            )}
          </div>
          {testResult && (
            <div className={testResult.ok ? 'text-dq-success' : 'break-words text-dq-danger'}>
              {testResult.msg}
            </div>
          )}
        </fieldset>
      )}
    </DQCard>
  )
}
