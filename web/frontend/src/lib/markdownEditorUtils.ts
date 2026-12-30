import type React from 'react'

/**
 * Inserts a fenced Markdown code block at the textarea caret (wrapping any selected text)
 * and repositions the caret inside the block.
 */
export function insertCodeFenceAtCursor(
  el: HTMLTextAreaElement | null,
  value: string,
  onChange: (next: string) => void,
) {
  if (!el) {
    const lead = value.length > 0 && !value.endsWith('\n') ? '\n' : ''
    onChange(`${value}${lead}\`\`\`\n\n\`\`\``)
    return
  }
  const start = el.selectionStart ?? value.length
  const end = el.selectionEnd ?? start
  const selected = value.slice(start, end)
  const needsLead = start > 0 && value[start - 1] !== '\n'
  const needsTrail = end < value.length && value[end] !== '\n'
  const prefix = `${needsLead ? '\n' : ''}\`\`\`\n`
  const suffix = `\n\`\`\`${needsTrail ? '\n' : ''}`
  const next = value.slice(0, start) + prefix + selected + suffix + value.slice(end)
  onChange(next)
  const caret = start + prefix.length + selected.length
  requestAnimationFrame(() => {
    el.focus()
    el.setSelectionRange(caret, caret)
  })
}

/**
 * Allows pressing Tab inside Markdown / code textareas to insert 2 spaces instead of moving focus.
 */
export function handleMarkdownTabKey(
  e: React.KeyboardEvent<HTMLTextAreaElement>,
  value: string,
  onChange: (next: string) => void,
): boolean {
  if (e.key !== 'Tab' || e.shiftKey || e.metaKey || e.ctrlKey || e.altKey || e.nativeEvent.isComposing) {
    return false
  }
  e.preventDefault()
  const el = e.currentTarget
  const start = el.selectionStart ?? value.length
  const end = el.selectionEnd ?? start
  const next = value.slice(0, start) + '  ' + value.slice(end)
  onChange(next)
  const caret = start + 2
  requestAnimationFrame(() => {
    el.setSelectionRange(caret, caret)
  })
  return true
}

/**
 * Returns true when a click on rendered Markdown should switch into edit mode
 * (ignoring clicks on links, buttons like code copy, or text drag-selections).
 */
export function shouldEnterMarkdownEdit(e: React.MouseEvent): boolean {
  const target = e.target as HTMLElement | null
  if (target?.closest('a, button')) return false
  if (window.getSelection()?.toString()) return false
  return true
}
