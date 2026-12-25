import { AppIcon } from '../../components/icons/AppIcon'
import { useState, type ChangeEvent } from 'react'
import { useMutation } from 'convex/react'
import { anyApi } from 'convex/server'

export function SessionPhoto({ sessionId, hasPhoto }: { sessionId: string; hasPhoto: boolean }) {
  const uploadUrl = useMutation(anyApi.sessions.generateSessionImageUploadUrl)
  const save = useMutation(anyApi.sessions.saveSessionImage)
  const remove = useMutation(anyApi.sessions.removeSessionImage)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  async function upload(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file) return
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 10 * 1024 * 1024) { setError('Choose a JPEG, PNG or WebP image smaller than 10 MB.'); return }
    setBusy(true); setError('')
    try {
      const url = await uploadUrl({ sessionId }) as string
      const response = await fetch(url, { method: 'POST', headers: { 'Content-Type': file.type }, body: file })
      if (!response.ok) throw new Error('Photo upload failed. Please try again.')
      const result = await response.json() as { storageId: string }
      await save({ sessionId, storageId: result.storageId })
    } catch (e) { setError(e instanceof Error ? e.message : 'Could not save photo.') }
    finally { setBusy(false) }
  }
  async function removePhoto() {
    setBusy(true); setError('')
    try { await remove({ sessionId }) }
    catch { setError('Could not remove photo. Please try again.') }
    finally { setBusy(false) }
  }
  return <div className="training-photo-controls"><label className="detail-button is-secondary"><AppIcon name="photo" size={17} />{busy ? 'Saving photo…' : hasPhoto ? 'Replace photo' : 'Add workout photo'}<input className="training-file-input" type="file" accept="image/jpeg,image/png,image/webp" aria-label="Workout photo" disabled={busy} onChange={event => void upload(event)} /></label>{hasPhoto && <button className="session-nav-text" disabled={busy} onClick={() => void removePhoto()}>Remove photo</button>}{error && <p className="detail-error" role="alert">{error}</p>}</div>
}
