import { useState } from 'react'
import { ACTIVITY_COLORS, activityLevelColor, normalizeHex, useActivityColor, writeActivityColor } from '../../app/activity-color'
import { BodyMap } from '../../components/BodyMap'
import { AppIcon } from '../../components/icons/AppIcon'
import { SettingsModal } from './SettingsModal'
import './activity-color.css'

/** The sample muscles the preview paints. */
const sample = [['Shoulders', 45], ['Lats', 60], ['Core', 25], ['Quads', 85], ['Hamstrings', 40], ['Biceps', 30], ['Glutes', 65]] as const
const muscle = (name: string, percent: number) => ({ id: name, name, sets: percent, activationWeightedSets: percent, exercises: [] })

/** iOS `ActivityColorViewController`: a pick applies at once, so the preview is what the app shows. */
export function ActivityColorSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const hex = useActivityColor()
  const [chest, setChest] = useState(70)
  const [draft, setDraft] = useState<string | null>(null)
  const custom = !ACTIVITY_COLORS.some(([, value]) => value === hex)
  return <SettingsModal open={open} onClose={onClose} title="Activity color" height="min(780px, 92dvh)">
    <div className="activity-color">
      <h3>Preview</h3>
      <div className="activity-color-card">
        <div className="activity-color-map" role="img" aria-label="Sample body map in the selected color">
          <BodyMap mode="activation" items={[muscle('Chest', chest), ...sample.map(([name, percent]) => muscle(name, percent))]} />
        </div>
        <div className="activity-color-scale" aria-hidden="true">{Array.from({ length: 12 }, (_, index) => <i key={index} style={{ background: activityLevelColor(hex, index / 11) }} />)}</div>
        <p className="activity-color-ends"><span>Less</span><span>More</span></p>
        <label className="activity-color-level">
          <span>Chest activation<b style={{ color: activityLevelColor(hex, 1) }}>{chest}%</b></span>
          <input type="range" min={0} max={100} value={chest} style={{ accentColor: activityLevelColor(hex, chest / 100) }} onChange={event => setChest(Number(event.target.value))} />
        </label>
      </div>
      <h3>Colors</h3>
      <div className="activity-color-card activity-color-swatches" role="radiogroup" aria-label="Activity color">
        {ACTIVITY_COLORS.map(([name, value]) => <button key={value} type="button" role="radio" aria-checked={hex === value} onClick={() => writeActivityColor(value)}>
          <i style={{ background: `#${value}` }}>{hex === value && <AppIcon name="sfCheckmark" size={16} />}</i>{name}
        </button>)}
        <label className="activity-color-custom">
          <i className={custom ? undefined : 'is-rainbow'} style={custom ? { background: `#${hex}` } : undefined}>{custom && <AppIcon name="sfCheckmark" size={16} />}</i>Custom
          <input type="color" aria-label="Pick a custom color" value={`#${hex.toLowerCase()}`} onChange={event => writeActivityColor(event.target.value)} />
        </label>
      </div>
      <h3>Custom color</h3>
      <label className="activity-color-card activity-color-hex">#<input aria-label="Hex color" spellCheck={false} autoCapitalize="characters" maxLength={7} value={draft ?? hex}
        onChange={event => {
          setDraft(event.target.value.toUpperCase())
          if (normalizeHex(event.target.value)) writeActivityColor(event.target.value)
        }} onBlur={() => setDraft(null)} /></label>
      <p className="activity-color-note">Used for the body map, muscle activation, the calendar, and the app’s accent color on this browser. Light shades mean a little work, deep shades mean a lot.</p>
    </div>
  </SettingsModal>
}
