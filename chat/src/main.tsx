import { StrictMode, useEffect, useState } from "react"
import type { ChatModelOption } from "@/lib/models"
import { createRoot } from "react-dom/client"

import "./index.css"
import App from "./App.tsx"
import { ThemeProvider } from "@/components/theme-provider.tsx"

function StandaloneChat() {
  const [models, setModels] = useState<ChatModelOption[] | null>(null)
  const [customModels, setCustomModels] = useState(false)
  const [error, setError] = useState(false)
  useEffect(() => {
    const controller = new AbortController()
    fetch("/api/models", { signal: controller.signal })
      .then((response) => {
        if (!response.ok) throw new Error("Model catalog unavailable")
        setCustomModels(response.headers.get("X-Custom-Models") === "allowed")
        return response.json() as Promise<ChatModelOption[]>
      })
      .then(setModels)
      .catch(() => { if (!controller.signal.aborted) setError(true) })
    return () => controller.abort()
  }, [])
  if (error) return <p role="alert">Unable to load models. Please refresh to try again.</p>
  if (!models) return <p role="status">Loading models…</p>
  return <App modelOptions={models} customModelsEnabled={customModels} />
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <ThemeProvider>
      <StandaloneChat />
    </ThemeProvider>
  </StrictMode>
)
