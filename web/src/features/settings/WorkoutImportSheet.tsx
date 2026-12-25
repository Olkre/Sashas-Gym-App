import { useState, type ChangeEvent } from 'react'
import { useConvex, useMutation } from 'convex/react'
import { anyApi } from 'convex/server'
import { Button } from '../../components/ui/button'
import { appHref } from '../../app-paths'
import { SettingsModal } from './SettingsModal'

type Preview = {
  unit: string
  workouts: Array<{
    title: string
    startedAt: number
    setCount: number
    duplicate: boolean
    exercises: Array<{ name: string; match: string | null }>
    payload: string | null
  }>
}

export function WorkoutImportSheet({ onClose }: { onClose: () => void }) {
  const convex = useConvex()
  const save = useMutation(anyApi.workoutImport.save)
  const [file, setFile] = useState<File | null>(null)
  const [localTime, setLocalTime] = useState(false)
  const [preview, setPreview] = useState<Preview | null>(null)
  const [busy, setBusy] = useState(false)
  const [status, setStatus] = useState('')
  const ready = preview?.workouts.flatMap(row => row.payload === null ? [] : [row.payload]) ?? []

  function chooseFile(event: ChangeEvent<HTMLInputElement>) {
    setFile(event.currentTarget.files?.[0] ?? null)
    setPreview(null)
    setStatus('')
  }

  async function review() {
    if (!file || busy) return
    setBusy(true)
    setPreview(null)
    setStatus('')
    try {
      if (file.size > 2_000_000) throw new Error('Choose an export under 2 MB.')
      setPreview(await convex.query(anyApi.workoutImport.preview, {
        text: await file.text(),
        csvTimeZone: localTime ? Intl.DateTimeFormat().resolvedOptions().timeZone : 'UTC',
      }))
    } catch (error) {
      setStatus(error instanceof Error ? error.message : 'Could not read the export.')
    } finally {
      setBusy(false)
    }
  }

  async function confirm() {
    if (busy || !ready.length) return
    setBusy(true)
    let imported = 0
    let skipped = 0
    try {
      for (const payload of ready) {
        if (await save({ payload })) imported++
        else skipped++
      }
      setPreview(null)
      setStatus(`Imported ${imported} workouts. Skipped ${skipped} already saved.`)
    } catch (error) {
      setPreview(null)
      setStatus(`Imported ${imported} before stopping. ${error instanceof Error ? error.message : 'Review the file again to retry.'}`)
    } finally {
      setBusy(false)
    }
  }

  return (
    <SettingsModal open onClose={() => { if (!busy) onClose() }} title="Import workouts" description="Choose an SGym CSV or JSON export, then review it before saving.">
      <div className="grid gap-4">
        <label className="grid gap-2 text-sm">
          SGym export file
          <input type="file" accept=".csv,.json,text/csv,application/json" disabled={busy} onChange={chooseFile} />
        </label>
        {file?.name.toLowerCase().endsWith('.csv') && <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={localTime} disabled={busy} onChange={event => {
            setLocalTime(event.target.checked)
            setPreview(null)
          }} />
          CSV dates use my device time zone (native exports)
        </label>}
        <div className="flex flex-wrap items-center gap-3">
          <Button onClick={() => void review()} disabled={!file || busy}>Review export</Button>
          <a className="text-sm underline" href={appHref('/chat')}>Use Coach for screenshots or notes</a>
        </div>
        <div role="status" className="text-sm">{busy ? 'Working…' : status}</div>
        {preview && <>
          <p className="text-sm">Weight units: {preview.unit}. Duplicates and workouts with unmatched exercises are skipped.</p>
          <ul className="grid max-h-64 gap-3 overflow-y-auto">
            {preview.workouts.map((row, index) => <li key={index} className="rounded-lg border p-3 text-sm">
              <div className="font-semibold">{row.title}</div>
              <div>{new Date(row.startedAt).toLocaleString()} · {row.setCount} sets · {row.duplicate ? 'Possible duplicate' : row.payload ? 'Ready' : 'Unmatched exercises'}</div>
              <ul className="mt-1 text-muted-foreground">
                {row.exercises.map((entry, i) => <li key={i}>{entry.match ?? `${entry.name} · No unique match`}</li>)}
              </ul>
            </li>)}
          </ul>
          <Button disabled={!ready.length || busy} onClick={() => void confirm()}>Import {ready.length} workouts</Button>
        </>}
      </div>
    </SettingsModal>
  )
}
