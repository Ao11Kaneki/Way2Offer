import { useEffect, useMemo, useRef, useState } from 'react'
import DOMPurify from 'dompurify'
import hljs from 'highlight.js/lib/common'
import katex from 'katex'
import { Marked } from 'marked'
import mermaid from 'mermaid'
import { X } from 'lucide-react'
import { useAppStore } from '@/stores/useAppStore'

export interface TocHeading {
  id: string
  level: number
  text: string
}

interface MarkdownRendererProps {
  markdown: string
  compact?: boolean
  assetBaseUrl?: string
  knownQuestionIDs?: Set<string>
  onOpenQuestion?: (displayID: string) => void
  onHeadingsChange?: (headings: TocHeading[]) => void
  className?: string
}

function stripFrontmatter(md: string): string {
  if (!md.startsWith('---')) return md
  const m = md.match(/^---\r?\n[\s\S]*?\r?\n---\r?\n?/)
  return m ? md.slice(m[0].length) : md
}

function resolveDocImageURL(src: string, assetBaseUrl?: string): string {
  const s = src.trim().replace(/^<|>$/g, '')
  if (!s || /^https?:\/\//i.test(s) || /^data:image\//i.test(s) || s.startsWith('/')) {
    return s
  }
  const cleaned = s.replace(/^\.\//, '')
  if (cleaned.startsWith('题目图片/')) {
    const rest = cleaned.slice('题目图片/'.length)
    return `/api/library/question-assets/${rest.split('/').map(encodeURIComponent).join('/')}`
  }
  if (!assetBaseUrl) return s
  const encoded = cleaned.split('/').map((seg) => encodeURIComponent(decodeURIComponent(seg))).join('/')
  return `${assetBaseUrl.replace(/\/$/, '')}/${encoded}`
}

function normalizeHeadingAnchor(text: string): string {
  return text
    .trim()
    .toLowerCase()
    .replace(/[`*_~]/g, '')
    .replace(/[^\p{L}\p{N}\s-]/gu, '')
    .replace(/\s+/g, '-')
}

function preprocessMarkdown(
  raw: string,
  knownIDs?: Set<string>,
): { text: string; mathBlocks: Map<string, string> } {
  const mathBlocks = new Map<string, string>()
  let seq = 0
  const stashToken = (rendered: string) => {
    const key = `@@W2OTOK${seq++}@@`
    mathBlocks.set(key, rendered)
    return key
  }
  const stashMath = (expr: string, displayMode: boolean) => {
    try {
      return stashToken(
        katex.renderToString(expr.trim(), { displayMode, throwOnError: false, strict: 'ignore' }),
      )
    } catch {
      return stashToken(expr)
    }
  }

  // Prevent CommonMark lazy continuation from pulling `2.`/`3.` or blocks after `>` / standalone images into the prior block.
  const separateBlockContinuations = (seg: string) => {
    const lines = seg.split('\n')
    const res: string[] = []
    let prevBQ = false
    let prevCallout = false
    let prevImg = false
    for (const line of lines) {
      const trimmed = line.trim()
      const isBQ = trimmed.startsWith('>')
      const isImg = /^!\[[^\]]*\]\([^)]+\)$/.test(trimmed)
      if (prevBQ && !isBQ && trimmed !== '') {
        if (prevCallout || /^(?:#{1,6}\s|!\[|[-*+]\s|\d+[.)]\s)/.test(trimmed)) {
          res.push('')
        }
        prevBQ = false
        prevCallout = false
      } else if (prevImg && trimmed !== '' && /^\d+[.)]\s/.test(trimmed)) {
        res.push('')
      }
      if (trimmed === '') {
        prevBQ = false
        prevCallout = false
      }
      if (isBQ) {
        prevBQ = true
        if (trimmed.includes('📌')) prevCallout = true
      }
      prevImg = isImg
      res.push(line)
    }
    return res.join('\n')
  }

  // Split by fenced code blocks so we never touch code fences
  const parts = stripFrontmatter(raw).split(/(```[\s\S]*?```|~~~[\s\S]*?~~~)/g)
  const out = parts.map((seg, idx) => {
    if (idx % 2 === 1) return seg // fenced code untouched
    // Protect display math $$...$$
    let s = separateBlockContinuations(seg).replace(/\$\$([\s\S]+?)\$\$/g, (_, expr) => `\n${stashMath(expr, true)}\n`)
    // Fix CommonMark CJK + backtick/quote flanking edge case: **...** containing inline code
    s = s.replace(/\*\*([^*\n]*`[^*\n]+)\*\*/g, (_, inner) => `<strong>${inner}</strong>`)
    // Split inline code BEFORE inline math / wikilinks / bare question IDs so `$HOME` / `$set` stay untouched
    const inlineParts = s.split(/(`[^`\n]+`)/g)
    return inlineParts
      .map((sub, j) => {
        if (j % 2 === 1) return sub
        // Protect inline math $...$ (avoid currency like $100)
        let t = sub.replace(/(?<!\\)\$(?!\s)([^\n$]+?)(?<!\s)\$/g, (full, expr) => {
          if (/^\d[\d,.]*$/.test(expr.trim())) return full
          return stashMath(expr, false)
        })
        // Obsidian in-page heading anchors: [[#Heading]] or [[#Heading|Label]]
        t = t.replace(/\[\[#([^\]|]+)(?:\|([^\]]+))?\]\]/g, (_, target, label) => {
          const heading = String(target).trim()
          const textLabel = (label ? String(label) : heading).trim()
          const slug = encodeURIComponent(normalizeHeadingAnchor(heading))
          return stashToken(`<a class="doc-anchor" href="#heading:${slug}" data-heading-target="${heading.replace(/"/g, '&quot;')}">${textLabel}</a>`)
        })
        t = t.replace(/\[\[([A-Za-z][A-Za-z0-9_-]{1,12}-\d{2,4})(?:\|([^\]]+))?\]\]/g, (_, qid, label) => {
          const id = qid.toUpperCase()
          return stashToken(`<a class="q-link" href="#q:${id}" data-qid="${id}">${label || id}</a>`)
        })
        if (knownIDs && knownIDs.size > 0) {
          t = t.replace(/(?<![A-Za-z0-9_/"'#:-])([A-Z][A-Z0-9]{1,5}-\d{3})(?![A-Za-z0-9_-])/g, (m, qid) => {
            if (!knownIDs.has(qid.toUpperCase())) return m
            return stashToken(`<a class="q-link" href="#q:${qid}" data-qid="${qid}">${qid}</a>`)
          })
        }
        return t
      })
      .join('')
  })

  return { text: out.join(''), mathBlocks }
}

let mermaidSeq = 0

export function MarkdownRenderer({
  markdown,
  compact = false,
  assetBaseUrl,
  knownQuestionIDs,
  onOpenQuestion,
  onHeadingsChange,
  className = '',
}: MarkdownRendererProps) {
  const isDark = useAppStore((s) => s.resolvedDark)
  const rootRef = useRef<HTMLDivElement>(null)
  const [lightbox, setLightbox] = useState<{ kind: 'img'; src: string; alt: string } | { kind: 'svg'; html: string } | null>(null)

  const { sanitizedHtml, headings } = useMemo(() => {
    const { text, mathBlocks } = preprocessMarkdown(markdown || '', knownQuestionIDs)
    const collectedHeadings: TocHeading[] = []
    let hCount = 0

    const marked = new Marked({
      gfm: true,
      breaks: true,
    })

    marked.use({
      renderer: {
        heading({ tokens, depth }) {
          const rendered = this.parser.parseInline(tokens)
          const plain = rendered.replace(/<[^>]+>/g, '').trim()
          const id = `w2o-h-${++hCount}`
          const slug = normalizeHeadingAnchor(plain)
          if (depth <= 4) {
            collectedHeadings.push({ id, level: depth, text: plain })
          }
          return `<h${depth} id="${id}" data-heading-slug="${slug}">${rendered}</h${depth}>\n`
        },
        code({ text: codeText, lang }) {
          const language = (lang || '').trim().toLowerCase()
          if (language === 'mermaid') {
            const encoded = encodeURIComponent(codeText)
            return `<div class="mermaid-wrap" data-mermaid="${encoded}"><pre><code>${codeText.replace(/</g, '&lt;')}</code></pre></div>\n`
          }
          let highlighted = ''
          try {
            if (language && hljs.getLanguage(language)) {
              highlighted = hljs.highlight(codeText, { language }).value
            } else {
              highlighted = hljs.highlightAuto(codeText).value
            }
          } catch {
            highlighted = codeText.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
          }
          return `<pre><code class="hljs ${language ? `language-${language}` : ''}">${highlighted}</code></pre>\n`
        },
        image({ href, title, text: alt }) {
          const resolved = resolveDocImageURL(href || '', assetBaseUrl)
          const trimmedAlt = (alt || '').trim()
          const safeAlt = trimmedAlt.replace(/"/g, '&quot;')
          const safeTitle = title ? ` title="${title.replace(/"/g, '&quot;')}"` : ''
          const showCaption = !compact && trimmedAlt && trimmedAlt !== '图片' && trimmedAlt.toLowerCase() !== 'image'
          if (showCaption) {
            return `<figure class="doc-figure"><img class="doc-img" src="${resolved}" alt="${safeAlt}"${safeTitle} loading="lazy" /><figcaption>${safeAlt}</figcaption></figure>`
          }
          return `<img class="doc-img" src="${resolved}" alt="${safeAlt}"${safeTitle} loading="lazy" />`
        },
        blockquote({ tokens }) {
          const body = this.parser.parse(tokens)
          const isCallout = /\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]/i.test(body) || body.includes('📌')
          const cleaned = body.replace(/<p>\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*/i, '<p><strong>$1</strong> ')
          return `<blockquote${isCallout ? ' class="callout"' : ''}>${cleaned}</blockquote>\n`
        },
      },
    })

    let html = marked.parse(text) as string
    for (const [key, rendered] of mathBlocks.entries()) {
      html = html.split(key).join(rendered)
    }

    const clean = DOMPurify.sanitize(html, {
      ADD_TAGS: ['figure', 'figcaption', 'math', 'semantics', 'mrow', 'mi', 'mo', 'mn', 'msup', 'msub', 'mfrac', 'msqrt', 'mspace', 'annotation', 'svg', 'path', 'line', 'rect', 'g'],
      ADD_ATTR: ['data-qid', 'data-mermaid', 'data-heading-slug', 'data-heading-target', 'class', 'id', 'loading', 'aria-hidden', 'style', 'target', 'rel', 'viewBox', 'd', 'preserveAspectRatio', 'width', 'height'],
    })

    return { sanitizedHtml: clean, headings: collectedHeadings }
  }, [markdown, compact, assetBaseUrl, knownQuestionIDs])

  useEffect(() => {
    onHeadingsChange?.(headings)
  }, [headings, onHeadingsChange])

  // Render Mermaid blocks cleanly on theme/content changes
  useEffect(() => {
    const el = rootRef.current
    if (!el) return
    const nodes = Array.from(el.querySelectorAll<HTMLElement>('.mermaid-wrap[data-mermaid]'))
    if (nodes.length === 0) return

    let cancelled = false
    mermaid.initialize({
      startOnLoad: false,
      theme: isDark ? 'dark' : 'default',
      securityLevel: 'strict',
      fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif',
    })

    ;(async () => {
      for (const node of nodes) {
        if (cancelled) return
        const code = decodeURIComponent(node.dataset.mermaid || '')
        if (!code.trim()) continue
        try {
          const id = `w2o-mmd-${++mermaidSeq}`
          const { svg } = await mermaid.render(id, code)
          if (!cancelled) {
            node.innerHTML = svg
          }
        } catch {
          // keep fallback pre code on invalid mermaid syntax
        }
      }
    })()

    return () => {
      cancelled = true
    }
  }, [sanitizedHtml, isDark])

  // Close Lightbox on Escape
  useEffect(() => {
    if (!lightbox) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setLightbox(null)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [lightbox])

  const handleClick = (e: React.MouseEvent<HTMLDivElement>) => {
    const target = e.target as HTMLElement
    const qlink = target.closest<HTMLAnchorElement>('a.q-link[data-qid]')
    if (qlink) {
      e.preventDefault()
      const qid = qlink.dataset.qid
      if (qid && onOpenQuestion) onOpenQuestion(qid)
      return
    }
    const anchor = target.closest<HTMLAnchorElement>('a[href]')
    if (anchor) {
      const href = anchor.getAttribute('href') || ''
      if (href.startsWith('#') && !href.startsWith('#q:')) {
        e.preventDefault()
        const rawTarget = anchor.dataset.headingTarget || decodeURIComponent(href.slice(1).replace(/^heading:/, ''))
        const norm = normalizeHeadingAnchor(rawTarget)
        const container = rootRef.current
        if (container && rawTarget) {
          const byId = container.querySelector<HTMLElement>(`[id="${CSS.escape(rawTarget)}"]`)
          const bySlug = Array.from(container.querySelectorAll<HTMLElement>('h1,h2,h3,h4,h5,h6')).find(
            (h) =>
              h.dataset.headingSlug === norm ||
              normalizeHeadingAnchor(h.textContent || '') === norm ||
              (h.textContent || '').trim().toLowerCase() === rawTarget.trim().toLowerCase(),
          )
          ;(byId || bySlug)?.scrollIntoView({ behavior: 'smooth', block: 'start' })
        }
        return
      }
      if (href.startsWith('http://') || href.startsWith('https://')) {
        anchor.target = '_blank'
        anchor.rel = 'noopener noreferrer'
        return
      }
    }
    if (target.tagName === 'IMG') {
      const img = target as HTMLImageElement
      setLightbox({ kind: 'img', src: img.src, alt: img.alt || '' })
      return
    }
    const mmd = target.closest<HTMLElement>('.mermaid-wrap')
    if (mmd) {
      const svg = mmd.querySelector('svg')
      if (svg) setLightbox({ kind: 'svg', html: svg.outerHTML })
    }
  }

  return (
    <>
      <div
        ref={rootRef}
        onClick={handleClick}
        className={`w2o-doc-root ${compact ? 'w2o-compact' : ''} ${className}`}
        dangerouslySetInnerHTML={{ __html: sanitizedHtml }}
      />

      {lightbox && (
        <div
          onClick={() => setLightbox(null)}
          className="fixed inset-0 z-[120] flex items-center justify-center bg-[#0f172a]/72 p-6 backdrop-blur-[4px]"
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="relative max-h-[90vh] max-w-[94vw] overflow-auto rounded-[14px] bg-dq-surface p-5 shadow-2xl"
          >
            <button
              type="button"
              onClick={() => setLightbox(null)}
              className="sticky top-0 float-right z-10 flex h-7 w-7 items-center justify-center rounded-full bg-dq-canvas text-dq-ink hover:bg-dq-hover cursor-pointer"
              aria-label="关闭预览"
            >
              <X className="h-4 w-4" />
            </button>
            {lightbox.kind === 'img' ? (
              <img
                src={lightbox.src}
                alt={lightbox.alt}
                className="block max-h-[82vh] max-w-[88vw] rounded-[8px]"
              />
            ) : (
              <div
                className="min-w-[420px] [&_svg]:mx-auto [&_svg]:block [&_svg]:max-h-[82vh] [&_svg]:w-auto"
                dangerouslySetInnerHTML={{ __html: lightbox.html }}
              />
            )}
          </div>
        </div>
      )}
    </>
  )
}
