import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import 'vexflow/bravura' // registers the bundled Bravura music font
import { App } from './components/App'
import './style.css'

// VexFlow measures glyphs while laying out, so wait for the music font before the first render.
document.fonts
  .load('30px Bravura')
  .catch(() => undefined)
  .finally(() => {
    createRoot(document.getElementById('root')!).render(
      <StrictMode>
        <App />
      </StrictMode>,
    )
  })
