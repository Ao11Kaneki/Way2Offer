import type React from 'react'

const IMAGE_EXT_RE = /\.(png|jpe?g|webp|gif|svg)$/i

export function extractImageFilesFromClipboard(e: React.ClipboardEvent): File[] {
  const dt = e.clipboardData
  if (!dt) return []

  const files: File[] = []
  if (dt.items) {
    for (const item of Array.from(dt.items)) {
      if (item.kind === 'file' && item.type.startsWith('image/')) {
        const f = item.getAsFile()
        if (f) files.push(f)
      }
    }
  }
  if (files.length === 0 && dt.files) {
    for (const f of Array.from(dt.files)) {
      if (f.type.startsWith('image/') || IMAGE_EXT_RE.test(f.name)) {
        files.push(f)
      }
    }
  }
  if (files.length === 0) return []

  // Disambiguate styled text copied from Word/Excel/Keynote that also puts an image snapshot on clipboard.
  const plain = dt.getData('text/plain')?.trim() ?? ''
  if (plain) {
    const html = (dt.getData('text/html') ?? '').toLowerCase()
    const hasImgHTML = html.includes('<img')
    const looksLikeImgName = IMAGE_EXT_RE.test(plain)
    if (!hasImgHTML && !looksLikeImgName) {
      return []
    }
  }
  return files
}

export function extractImageFilesFromDrop(e: React.DragEvent): File[] {
  const list = e.dataTransfer?.files
  if (!list || list.length === 0) return []
  return Array.from(list).filter((f) => f.type.startsWith('image/') || IMAGE_EXT_RE.test(f.name))
}

export function insertMarkdownAtSelection(
  el: HTMLTextAreaElement | null,
  currentValue: string,
  markdownLines: string[],
): { nextValue: string; nextCaret: number } {
  const block = markdownLines.join('\n')
  const start = el ? (el.selectionStart ?? currentValue.length) : currentValue.length
  const end = el ? (el.selectionEnd ?? start) : start
  const before = currentValue.slice(0, start)
  const after = currentValue.slice(end)
  const prefix = before.length > 0 && !before.endsWith('\n') ? '\n' : ''
  const suffix = after.length > 0 && !after.startsWith('\n') ? '\n' : ''
  const inserted = `${prefix}${block}${suffix}`
  return {
    nextValue: before + inserted + after,
    nextCaret: before.length + inserted.length,
  }
}
