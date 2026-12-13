import { useEffect, useState } from 'react'
import { Check, Cpu, Plus, RefreshCw, Trash2, Zap } from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQInput, DQSwitch, FieldLabel } from '@/components/dq'
import { interviewApi } from '@/lib/interviewApi'
import type { AIProfile, AIProviderPreset, APIProtocol } from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'

export function AISettingsPanel() {
  const aiProfiles = useInterviewStore((s) => s.aiProfiles)
  const loadAIProfiles = useInterviewStore((s) => s.loadAIProfiles)
  const showToast = useAppStore((s) => s.showToast)

  const [selectedId, setSelectedId] = useState<string>('')
  const [addingPresetId, setAddingPresetId] = useState<string>('openai')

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

  useEffect(() => {
    void loadAIProfiles()
  }, [loadAIProfiles])

  const profiles = aiProfiles?.profiles ?? []
  const presets = aiProfiles?.presets ?? []
  const activeID = aiProfiles?.activeID ?? ''

  const currentProfile: AIProfile | null =
    profiles.find((p) => p.id === selectedId) ??
    profiles.find((p) => p.id === activeID) ??
    profiles[0] ??
    null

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
  }, [currentProfile?.id])

  const handleAddFromPreset = async (preset: AIProviderPreset) => {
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
      showToast('AI 配置已加密保存', 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : '保存失败', 'failure')
    } finally {
      setSaving(false)
    }
  }

  const handleFetchModels = async () => {
    if (!currentProfile) return
    await handleSave()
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

  const handleTest = async () => {
    if (!currentProfile) return
    await handleSave()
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

  return (
    <DQCard className="divide-y divide-dq-line text-[13px]">
      <div className="space-y-3 p-[18px]">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2.5 text-dq-ink">
            <Cpu className="h-4 w-4 text-dq-accent" />
            <div>
              <div className="font-semibold">AI 模型服务商配置（15 家预设 · 三协议代理）</div>
              <div className="text-[11px] text-dq-secondary">
                API Key 使用 AES-256-GCM 加密保存在服务端 secrets.enc，绝不回传明文到浏览器。
              </div>
            </div>
          </div>
        </div>

        {/* Quick add from 15 presets */}
        <div className="flex flex-wrap items-center gap-2">
          <select
            value={addingPresetId}
            onChange={(e) => setAddingPresetId(e.target.value)}
            className="h-[32px] min-w-[200px] rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 text-[12.5px] text-dq-ink outline-none"
          >
            {presets.map((p) => (
              <option key={p.id} value={p.id}>
                {p.title}
              </option>
            ))}
          </select>
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => {
              const p = presets.find((x) => x.id === addingPresetId)
              if (p) void handleAddFromPreset(p)
            }}
          >
            添加预设配置
          </DQButton>
        </div>

        {/* Profile pills */}
        {profiles.length > 0 && (
          <div className="flex flex-wrap gap-1.5 pt-1">
            {profiles.map((p) => {
              const isSelected = p.id === currentProfile?.id
              const isActive = p.id === activeID
              return (
                <button
                  key={p.id}
                  type="button"
                  onClick={() => setSelectedId(p.id)}
                  className={`inline-flex items-center gap-1.5 rounded-full border px-3 py-1 text-[12px] cursor-pointer transition-colors ${
                    isSelected
                      ? 'border-dq-accent bg-dq-soft font-semibold text-dq-accent'
                      : 'border-dq-line bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  {isActive && <span className="h-2 w-2 rounded-full bg-dq-success" />}
                  <span>{p.name}</span>
                  {p.model && <span className="text-[10.5px] text-dq-secondary">· {p.model}</span>}
                </button>
              )
            })}
          </div>
        )}
      </div>

      {/* Selected Profile Editor */}
      {currentProfile ? (
        <div className="space-y-3.5 p-[18px]">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <span className="text-[13.5px] font-semibold text-dq-ink">{currentProfile.name}</span>
              {currentProfile.id === activeID ? (
                <span className="rounded-full bg-dq-success/15 px-2 py-0.5 text-[10.5px] font-medium text-dq-success">
                  当前默认模型
                </span>
              ) : (
                <DQButton
                  onClick={async () => {
                    const res = await interviewApi.activateAIProfile(currentProfile.id)
                    useInterviewStore.setState({ aiProfiles: res })
                    showToast(`已切换默认模型为「${currentProfile.name}」`, 'success')
                  }}
                >
                  设为默认
                </DQButton>
              )}
            </div>
            <DQIconButton
              onClick={async () => {
                const res = await interviewApi.deleteAIProfile(currentProfile.id)
                useInterviewStore.setState({ aiProfiles: res })
                setSelectedId('')
                showToast('已删除 AI 配置', 'success')
              }}
              title="删除此配置"
            >
              <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
            </DQIconButton>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <FieldLabel>配置名称</FieldLabel>
              <DQInput value={name} onChange={(e) => setName(e.target.value)} />
            </div>
            <div>
              <FieldLabel>接口协议</FieldLabel>
              <select
                value={protocol}
                onChange={(e) => setProtocol(e.target.value as APIProtocol)}
                className="dq-input truncate"
              >
                <option value="responses">OpenAI Responses (/responses)</option>
                <option value="chatCompletions">OpenAI Chat (/chat/completions)</option>
                <option value="anthropicMessages">Anthropic Messages (/messages)</option>
              </select>
            </div>
          </div>

          <div>
            <FieldLabel>API Endpoint（仅允许 HTTPS，本地 Ollama/LM Studio 允许 localhost HTTP）</FieldLabel>
            <DQInput
              value={endpoint}
              onChange={(e) => setEndpoint(e.target.value)}
              placeholder="https://api.openai.com/v1"
            />
          </div>

          <div className="flex items-center justify-between">
            <span className="text-[12px] text-dq-secondary">按完整请求 URL 发送（不自动拼接协议路径后缀）</span>
            <DQSwitch checked={useFullURL} onChange={setUseFullURL} />
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <FieldLabel>
                API Key {currentProfile.hasApiKey ? `（已加密保存 ${currentProfile.maskedKey}）` : ''}
              </FieldLabel>
              <DQInput
                type="password"
                value={apiKey}
                onChange={(e) => setApiKey(e.target.value)}
                placeholder={currentProfile.hasApiKey ? '已保存，留空保持不变' : 'sk-...（本地模型可留空）'}
              />
            </div>
            <div>
              <FieldLabel>模型名称</FieldLabel>
              <div className="flex gap-1.5">
                <DQInput
                  list="w2o-ai-models"
                  value={model}
                  onChange={(e) => setModel(e.target.value)}
                  placeholder="如：gpt-4o / deepseek-chat"
                />
                <datalist id="w2o-ai-models">
                  {(currentProfile.cachedModels ?? []).map((m) => (
                    <option key={m} value={m} />
                  ))}
                </datalist>
                <DQIconButton
                  disabled={fetchingModels}
                  onClick={() => void handleFetchModels()}
                  title="拉取服务商可用模型列表"
                >
                  <RefreshCw className={`h-3.5 w-3.5 ${fetchingModels ? 'animate-spin' : ''}`} />
                </DQIconButton>
              </div>
            </div>
          </div>

          {testResult && (
            <div
              className={`rounded-[8px] px-3 py-2 text-[12px] ${
                testResult.ok
                  ? 'bg-dq-success/12 text-dq-success'
                  : 'bg-dq-danger/12 text-dq-danger'
              }`}
            >
              {testResult.msg}
            </div>
          )}

          <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
            <DQButton
              disabled={testing}
              icon={<Zap className="h-3.5 w-3.5" />}
              onClick={() => void handleTest()}
            >
              {testing ? '测试中…' : '测试连接'}
            </DQButton>
            <DQButton
              prominent
              disabled={saving}
              icon={<Check className="h-3.5 w-3.5" />}
              onClick={() => void handleSave()}
            >
              {saving ? '保存中…' : '保存配置'}
            </DQButton>
          </div>
        </div>
      ) : (
        <div className="p-[18px] text-[12.5px] text-dq-secondary">
          尚未添加任何 AI 服务商配置。可从上方 15 个预设中一键添加，即可解锁题库模拟面试 AI 评分与软件内流式自由面试。
        </div>
      )}
    </DQCard>
  )
}
