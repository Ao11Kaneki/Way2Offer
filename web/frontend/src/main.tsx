import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import 'katex/dist/katex.min.css'
import './styles/global.css'
import './styles/doc-markdown.css'
import { App } from './App'

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)

// Reveal scrollbars only while actively scrolling and auto-hide 800ms after scroll ends.
if (typeof document !== 'undefined') {
  const scrollTimers = new WeakMap<Element, number>()
  document.addEventListener(
    'scroll',
    (event) => {
      const target =
        event.target instanceof Element
          ? event.target
          : document.scrollingElement ?? document.documentElement
      if (!target) return
      target.classList.add('dq-scrolling')
      const prev = scrollTimers.get(target)
      if (prev) window.clearTimeout(prev)
      scrollTimers.set(
        target,
        window.setTimeout(() => {
          target.classList.remove('dq-scrolling')
          scrollTimers.delete(target)
        }, 800),
      )
    },
    { capture: true, passive: true },
  )
}

if ('serviceWorker' in navigator && window.location.port !== '5173') {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {})
  })
}
