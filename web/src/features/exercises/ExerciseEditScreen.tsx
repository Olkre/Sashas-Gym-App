import { useState, useMemo, type FormEvent } from 'react'
import { useAction, useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Empty, Loading, Page } from '../../app/DetailPage'
import { appHref } from '../../app-paths'
import { navigate } from '../../navigation'
import { BodyMap } from '../../components/BodyMap'
import { generatedExerciseIconUrl } from '../../exercise-icon-url'
import { resolveExerciseIconFile } from '../../components/ExerciseIcon'
import {
  Sparkles,
  Check,
  ChevronRight,
  Dumbbell,
  Search,
  X,
  FileText,
  Activity,
  AlertCircle,
  Loader2,
  Plus,
  RotateCcw,
} from 'lucide-react'

type Activation = { muscleGroupId: string; activationPercent: number }
type Exercise = { id: string; name: string; exerciseType: string; description: string | null; icon: string | null }
type Overview = { exercise: Exercise; activations: Activation[] }
type Category = { id: string; name: string; muscles: { id: string; name: string }[] }

const EXERCISE_TYPES: Array<{
  value: string
  label: string
  icon: string
  color: string
  desc: string
}> = [
  { value: 'dumbbell', label: 'Dumbbell', icon: 'dumbbell', color: '#ff3b30', desc: 'Free weights & dumbbells' },
  { value: 'barbell', label: 'Barbell', icon: 'barbell', color: '#5856d6', desc: 'Olympic bar & plates' },
  { value: 'machine', label: 'Machine', icon: 'machine', color: '#ff9500', desc: 'Pin-loaded weight stack' },
  { value: 'cable', label: 'Cable', icon: 'cable', color: '#af52de', desc: 'Pulleys & cable stations' },
  { value: 'smith', label: 'Smith Machine', icon: 'smithmachine', color: '#30b0c7', desc: 'Fixed barbell carriage' },
  { value: 'calisthenics', label: 'Calisthenics', icon: 'bodyweight', color: '#007aff', desc: 'Bodyweight movement' },
  { value: 'holds', label: 'Holds & Stretch', icon: 'stretch', color: '#00c7be', desc: 'Static holds, mobility' },
  { value: 'cardio', label: 'Cardio', icon: 'bouldering', color: '#ff2d55', desc: 'Cardiovascular training' },
  { value: 'activity', label: 'Activity', icon: 'stretch', color: '#34c759', desc: 'General sport & training' },
]

const CATALOG_ICONS: Array<{ file: string; label: string }> = [
  { file: 'dumbbell', label: 'Dumbbell' },
  { file: 'barbell', label: 'Barbell' },
  { file: 'benchpress', label: 'Bench Press' },
  { file: 'squat', label: 'Squat' },
  { file: 'barbellrow', label: 'Barbell Row' },
  { file: 'overheadpress', label: 'Overhead Press' },
  { file: 'inclinedumbbellpress', label: 'Incline Press' },
  { file: 'machine', label: 'Machine' },
  { file: 'cable', label: 'Cable' },
  { file: 'smithmachine', label: 'Smith Machine' },
  { file: 'bodyweight', label: 'Bodyweight' },
  { file: 'latpulldown', label: 'Lat Pulldown' },
  { file: 'cablerow', label: 'Cable Row' },
  { file: 'legpress', label: 'Leg Press' },
  { file: 'legextension', label: 'Leg Extension' },
  { file: 'legcurl', label: 'Leg Curl' },
  { file: 'calfextensionmachine', label: 'Calf Extension' },
  { file: 'pecdeck', label: 'Pec Deck' },
  { file: 'facepull', label: 'Face Pull' },
  { file: 'cablelateralraise', label: 'Cable Lateral' },
  { file: 'lateraldumbbellraise', label: 'DB Lateral' },
  { file: 'hammercurl', label: 'Hammer Curl' },
  { file: 'forearmbarbellcurl', label: 'Forearm Curl' },
  { file: 'singlearmdumbbellpreachercurl', label: 'Preacher Curl' },
  { file: 'tricepoverheadextension', label: 'Tricep Ext.' },
  { file: 'pullupbar', label: 'Pull-up Bar' },
  { file: 'dipstation', label: 'Dip Station' },
  { file: 'absmachine', label: 'Abs Machine' },
  { file: 'hipabductionadduction', label: 'Hip Abduction' },
  { file: 'glutelift', label: 'Glute Lift' },
  { file: 'singlearmmtsrow', label: 'Single-Arm MTS' },
  { file: 'kneelingsinglecablelatpulldown', label: 'Kneeling Lat' },
  { file: 'bouldering', label: 'Bouldering' },
  { file: 'kettlebell', label: 'Kettlebell' },
  { file: 'bench', label: 'Bench' },
  { file: 'stretch', label: 'Stretch' },
  { file: 'weightedhangs', label: 'Weighted Hangs' },
]

const COMMON_TERMS = [
  'Dumbbell', 'Barbell', 'Incline', 'Bench', 'Press', 'Squat', 'Curl', 'Row',
  'Extension', 'Raise', 'Machine', 'Cable', 'Smith', 'Pull-up', 'Push-up', 'Dip',
  'Overhead', 'Deadlift', 'Lunge', 'Fly', 'Lateral', 'Hamstring', 'Calf'
]

export function ExerciseEditorPage({ exerciseId, isGuest = false }: { exerciseId?: string; isGuest?: boolean }) {
  const overview = useQuery(anyApi.sessions.getExerciseOverview, !isGuest && exerciseId ? { exerciseId } : 'skip') as Overview | null | undefined
  const groups = useQuery(anyApi.exercises.listMuscleGroupsForPicker, isGuest ? 'skip' : {}) as Category[] | undefined

  if (isGuest) {
    return (
      <Page title="Exercise">
        <Empty title="Sign in to manage exercises">
          <a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>
            Sign in
          </a>
        </Empty>
      </Page>
    )
  }

  if ((exerciseId && overview === undefined) || groups === undefined) {
    return (
      <Page title="Exercise">
        <Loading />
      </Page>
    )
  }

  if (exerciseId && !overview) {
    return (
      <Page title="Exercise">
        <Empty title="Exercise unavailable" />
      </Page>
    )
  }

  return <ExerciseForm key={exerciseId ?? 'new'} overview={overview ?? undefined} groups={groups} />
}

type TabKey = 'basics' | 'type' | 'muscles'

function ExerciseForm({ overview, groups }: { overview?: Overview; groups: Category[] }) {
  const exercise = overview?.exercise
  const [tab, setTab] = useState<TabKey>('basics')
  const [name, setName] = useState(exercise?.name ?? '')
  const [description, setDescription] = useState(exercise?.description ?? '')
  const [type, setType] = useState(exercise?.exerciseType ?? 'dumbbell')
  const [icon, setIcon] = useState<string | null>(exercise?.icon ?? null)
  const [iconDirty, setIconDirty] = useState(false)
  const [activations, setActivations] = useState<Activation[]>(overview?.activations ?? [])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [aiNotice, setAiNotice] = useState('')

  // Sub-features
  const [iconSearch, setIconSearch] = useState('')
  const [activeCategory, setActiveCategory] = useState<string>('all')
  const [isEstimating, setIsEstimating] = useState(false)
  const [isGeneratingCues, setIsGeneratingCues] = useState(false)
  const [isStartingIcon, setIsStartingIcon] = useState(false)

  const create = useMutation(anyApi.exercises.createExercise)
  const update = useMutation(anyApi.exercises.updateExercise)
  const estimateMuscles = useAction(anyApi.exerciseEstimation.estimateMuscleActivations)
  const generateCues = useAction(anyApi.exerciseDescriptions.generate)
  const startIcon = useMutation(anyApi.exerciseIcons.start)

  const iconJobs = useQuery(anyApi.exerciseIcons.list, exercise ? {} : 'skip') as Array<{
    id: string
    exerciseId: string
    status: string
    createdAt: number
    error: string | null
  }> | undefined

  const activeIconJob = iconJobs?.find(j => j.exerciseId === exercise?.id && ['queued', 'generating'].includes(j.status))

  // Muscle mapping
  const muscleNameMap = useMemo(() => {
    const map = new Map<string, string>()
    for (const group of groups) {
      for (const m of group.muscles) {
        map.set(m.id, m.name)
      }
    }
    return map
  }, [groups])

  const bodyItems = useMemo(() => {
    return activations
      .filter(a => a.activationPercent > 0)
      .map(a => {
        const mName = muscleNameMap.get(a.muscleGroupId) ?? 'Muscle'
        return {
          id: a.muscleGroupId,
          name: mName,
          sets: a.activationPercent,
          activationWeightedSets: a.activationPercent,
          exercises: [{ name: name || 'Exercise', sets: a.activationPercent }],
        }
      })
  }, [activations, muscleNameMap, name])

  const filteredIcons = useMemo(() => {
    if (!iconSearch.trim()) return CATALOG_ICONS
    const q = iconSearch.toLowerCase()
    return CATALOG_ICONS.filter(i => i.label.toLowerCase().includes(q) || i.file.toLowerCase().includes(q))
  }, [iconSearch])

  // Suggested terms not already in name
  const suggestedTerms = useMemo(() => {
    const lower = name.toLowerCase()
    return COMMON_TERMS.filter(t => !lower.includes(t.toLowerCase())).slice(0, 8)
  }, [name])

  function handleAddTerm(term: string) {
    setName(prev => {
      const trimmed = prev.trim()
      return trimmed ? `${trimmed} ${term}` : term
    })
  }

  function handleSelectType(val: string) {
    setType(val)
    if (!iconDirty) {
      const defaultIcon = EXERCISE_TYPES.find(t => t.value === val)?.icon ?? val
      setIcon(defaultIcon)
    }
  }

  function handleSelectIcon(iconFile: string) {
    setIcon(iconFile)
    setIconDirty(true)
  }

  async function handleEstimateMuscles() {
    if (isEstimating || !name.trim()) return
    setIsEstimating(true)
    setError('')
    setAiNotice('')
    try {
      const candidateMuscles = groups.flatMap(g => g.muscles.map(m => ({ id: m.id, name: m.name })))
      const res = await estimateMuscles({ name: name.trim(), muscles: candidateMuscles }) as {
        activations?: Array<{ muscleGroupId: string; activationPercent: number }>
        diagnostic?: string
      }
      if (res?.activations && res.activations.length > 0) {
        setActivations(res.activations)
        setAiNotice(`Estimated ${res.activations.length} muscles based on "${name.trim()}".`)
      } else if (res?.diagnostic) {
        setError(res.diagnostic)
      } else {
        setAiNotice('No muscle involvement detected for this name.')
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not estimate muscles.')
    } finally {
      setIsEstimating(false)
    }
  }

  async function handleGenerateCues() {
    if (isGeneratingCues || !name.trim()) return
    setIsGeneratingCues(true)
    setError('')
    setAiNotice('')
    try {
      const res = await generateCues({ name: name.trim(), exerciseType: type }) as { description?: string }
      if (res?.description) {
        setDescription(res.description)
        setAiNotice('Form cues generated with AI.')
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not generate cues.')
    } finally {
      setIsGeneratingCues(false)
    }
  }

  async function handleGenerateIcon() {
    if (!exercise || isStartingIcon || activeIconJob) return
    setIsStartingIcon(true)
    setError('')
    try {
      await startIcon({ exerciseId: exercise.id, description })
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not start icon generation.')
    } finally {
      setIsStartingIcon(false)
    }
  }

  function handleSetActivation(muscleGroupId: string, percent: number) {
    setActivations(prev => {
      const existing = prev.find(a => a.muscleGroupId === muscleGroupId)
      if (percent <= 0) {
        return prev.filter(a => a.muscleGroupId !== muscleGroupId)
      }
      if (existing) {
        return prev.map(a => a.muscleGroupId === muscleGroupId ? { ...a, activationPercent: percent } : a)
      }
      return [...prev, { muscleGroupId, activationPercent: percent }]
    })
  }

  async function save(event?: FormEvent) {
    if (event) event.preventDefault()
    if (busy || !name.trim()) return
    setBusy(true)
    setError('')
    try {
      const cleanActivations = activations
        .filter(a => a.activationPercent > 0)
        .map(a => ({
          muscleGroupId: a.muscleGroupId,
          activationPercent: Math.min(100, Math.max(0, Math.round(a.activationPercent))),
        }))

      const cleanIcon = icon?.trim() ? icon.trim() : undefined

      if (exercise) {
        await update({
          exerciseId: exercise.id,
          name: name.trim(),
          description: description.trim() || undefined,
          exerciseType: type,
          muscleActivations: cleanActivations,
          icon: cleanIcon,
          preserveIcon: !iconDirty && cleanIcon === exercise.icon,
        })
        navigate(`/exercises/${encodeURIComponent(exercise.id)}`, { replace: true })
      } else {
        const result = await create({
          name: name.trim(),
          description: description.trim() || undefined,
          exerciseType: type,
          muscleActivations: cleanActivations,
          icon: cleanIcon,
        }) as { _id: string }
        navigate(`/exercises/${encodeURIComponent(result._id)}`, { replace: true })
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not save exercise.')
      setBusy(false)
    }
  }

  const currentType = EXERCISE_TYPES.find(t => t.value === type) ?? EXERCISE_TYPES[0]
  const backHref = exercise ? `/exercises/${encodeURIComponent(exercise.id)}` : '/exercises'

  return (
    <Page
      title={exercise ? 'Edit exercise' : 'Create exercise'}
      back={backHref}
    >
      <div className="exercise-editor-shell">
        {/* Header Hero */}
        <div className="exercise-editor-hero">
          <div className="exercise-editor-hero-copy">
            <h1 className="exercise-editor-title">{exercise ? 'Edit Exercise' : 'New Exercise'}</h1>
            <p className="exercise-editor-subtitle">
              {exercise ? 'Update name, equipment cues, and muscle involvement.' : 'Add a new custom movement to your training library.'}
            </p>
          </div>
          <div className="exercise-editor-hero-badge">
            <FormHeroIcon name={name} icon={icon} exerciseType={type} />
          </div>
        </div>

        {/* Segmented Step Control */}
        <nav className="exercise-editor-tabs" aria-label="Editor sections">
          <button
            type="button"
            className={`exercise-editor-tab ${tab === 'basics' ? 'is-active' : ''}`}
            onClick={() => setTab('basics')}
          >
            <FileText size={16} />
            <span>Basics</span>
          </button>
          <button
            type="button"
            className={`exercise-editor-tab ${tab === 'type' ? 'is-active' : ''}`}
            onClick={() => setTab('type')}
          >
            <Dumbbell size={16} />
            <span>Type & Icon</span>
          </button>
          <button
            type="button"
            className={`exercise-editor-tab ${tab === 'muscles' ? 'is-active' : ''}`}
            onClick={() => setTab('muscles')}
          >
            <Activity size={16} />
            <span>Muscles</span>
            {bodyItems.length > 0 && (
              <span className="exercise-tab-count">{bodyItems.length}</span>
            )}
          </button>
        </nav>

        {/* Form Body */}
        <form onSubmit={save}>
          {/* TAB 1: BASICS */}
          {tab === 'basics' && (
            <div className="exercise-editor-card">
              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Exercise Name</span>
                  <span className="exercise-field-hint">Required</span>
                </div>
                <div className="exercise-input-box">
                  <input
                    required
                    maxLength={150}
                    placeholder="e.g. Incline Dumbbell Bench Press"
                    value={name}
                    onChange={e => setName(e.target.value)}
                    className="exercise-text-input"
                    autoFocus={!exercise}
                  />
                  {name && (
                    <button
                      type="button"
                      className="exercise-clear-btn"
                      onClick={() => setName('')}
                      aria-label="Clear exercise name"
                    >
                      <X size={15} />
                    </button>
                  )}
                </div>

                {suggestedTerms.length > 0 && (
                  <div className="exercise-term-pills">
                    {suggestedTerms.map(term => (
                      <button
                        key={term}
                        type="button"
                        className="exercise-term-pill"
                        onClick={() => handleAddTerm(term)}
                      >
                        <Plus size={12} />
                        <span>{term}</span>
                      </button>
                    ))}
                  </div>
                )}
              </div>

              <div className="exercise-field-divider" />

              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Form Cues & Description</span>
                  <button data-ai-only
                    type="button"
                    className="exercise-ai-action-btn"
                    disabled={isGeneratingCues || !name.trim()}
                    onClick={() => void handleGenerateCues()}
                  >
                    {isGeneratingCues ? <Loader2 size={13} className="animate-spin" /> : <Sparkles size={13} />}
                    <span>{isGeneratingCues ? 'Writing with AI…' : 'Generate with AI'}</span>
                  </button>
                </div>
                <textarea
                  rows={4}
                  maxLength={4000}
                  placeholder="Add setup notes, cues, grip tips, or equipment height settings…"
                  value={description}
                  onChange={e => setDescription(e.target.value)}
                  className="exercise-textarea"
                />
                <div className="exercise-textarea-footer">
                  <span className="exercise-field-hint">
                    {description.length > 0 ? `${description.length} / 4000 characters` : 'Optional practical cues shown during sessions.'}
                  </span>
                </div>
              </div>
            </div>
          )}

          {/* TAB 2: TYPE & ICON */}
          {tab === 'type' && (
            <div className="exercise-editor-card">
              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Equipment & Movement Type</span>
                </div>
                <p className="exercise-field-desc">
                  Configures default metrics (weight/reps vs. duration/distance) and categorizes this movement.
                </p>
                <div className="exercise-type-grid">
                  {EXERCISE_TYPES.map(t => {
                    const isSelected = type === t.value
                    return (
                      <button
                        key={t.value}
                        type="button"
                        className={`exercise-type-card ${isSelected ? 'is-selected' : ''}`}
                        style={{ '--type-color': t.color } as React.CSSProperties}
                        onClick={() => handleSelectType(t.value)}
                      >
                        <div className="exercise-type-card-top">
                          <span
                            className="exercise-type-icon-dot"
                            style={{ backgroundColor: t.color }}
                          />
                          <span className="exercise-type-label">{t.label}</span>
                          {isSelected && <Check size={16} className="exercise-type-check" />}
                        </div>
                        <span className="exercise-type-desc">{t.desc}</span>
                      </button>
                    )
                  })}
                </div>
              </div>

              <div className="exercise-field-divider" />

              {/* Icon Selection & Preview */}
              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Artwork & Icon</span>
                  {exercise && (
                    <button data-ai-only
                      type="button"
                      className="exercise-ai-action-btn"
                      disabled={isStartingIcon || Boolean(activeIconJob)}
                      onClick={() => void handleGenerateIcon()}
                    >
                      {isStartingIcon || activeIconJob ? (
                        <Loader2 size={13} className="animate-spin" />
                      ) : (
                        <Sparkles size={13} />
                      )}
                      <span>
                        {activeIconJob ? 'Generating artwork…' : isStartingIcon ? 'Starting…' : 'Generate Artwork'}
                      </span>
                    </button>
                  )}
                </div>

                {activeIconJob && (
                  <div className="exercise-artwork-job-banner">
                    <Sparkles size={16} className="text-amber-500 shrink-0" />
                    <div className="exercise-artwork-job-copy">
                      <strong>Custom artwork generation in progress</strong>
                      <p>Usually takes 1–2 minutes. You can save and leave this screen while it finishes.</p>
                    </div>
                  </div>
                )}

                <div className="exercise-icon-preview-row">
                  <FormHeroIcon name={name} icon={icon} exerciseType={type} size={64} />
                  <div className="exercise-icon-preview-info">
                    <strong>{icon || currentType.icon}</strong>
                    <span>{currentType.label} icon style</span>
                  </div>
                  {icon && (
                    <button
                      type="button"
                      className="exercise-icon-reset-btn"
                      onClick={() => {
                        setIcon(null)
                        setIconDirty(true)
                      }}
                    >
                      Use default
                    </button>
                  )}
                </div>

                <div className="exercise-icon-search-box">
                  <Search size={15} className="exercise-icon-search-icon" />
                  <input
                    type="text"
                    placeholder="Filter 35+ official icons…"
                    value={iconSearch}
                    onChange={e => setIconSearch(e.target.value)}
                    className="exercise-icon-search-input"
                  />
                  {iconSearch && (
                    <button
                      type="button"
                      className="exercise-clear-btn"
                      onClick={() => setIconSearch('')}
                      aria-label="Clear icon search"
                    >
                      <X size={13} />
                    </button>
                  )}
                </div>

                <div className="exercise-icon-catalog-grid">
                  {filteredIcons.map(item => {
                    const isSelected = (icon ?? currentType.icon) === item.file
                    const iconUrl = appHref(`/exercise-icons/${item.file}.svg`)
                    return (
                      <button
                        key={item.file}
                        type="button"
                        title={item.label}
                        className={`exercise-icon-catalog-tile ${isSelected ? 'is-selected' : ''}`}
                        onClick={() => handleSelectIcon(item.file)}
                      >
                        <span
                          className="exercise-icon-tile-mask"
                          style={{
                            backgroundColor: isSelected ? 'var(--detail-accent)' : 'currentColor',
                            WebkitMaskImage: `url("${iconUrl}")`,
                            maskImage: `url("${iconUrl}")`,
                          }}
                        />
                        <span className="exercise-icon-tile-name">{item.label}</span>
                        {isSelected && (
                          <span className="exercise-icon-tile-check">
                            <Check size={12} />
                          </span>
                        )}
                      </button>
                    )
                  })}
                </div>
              </div>
            </div>
          )}

          {/* TAB 3: MUSCLES */}
          {tab === 'muscles' && (
            <div className="exercise-editor-card">
              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Live Muscle Map</span>
                  <button data-ai-only
                    type="button"
                    className="exercise-ai-action-btn"
                    disabled={isEstimating || !name.trim()}
                    onClick={() => void handleEstimateMuscles()}
                  >
                    {isEstimating ? <Loader2 size={13} className="animate-spin" /> : <Sparkles size={13} />}
                    <span>{isEstimating ? 'Estimating with AI…' : 'Estimate with AI'}</span>
                  </button>
                </div>

                <div className="exercise-editor-bodymap-card">
                  <BodyMap
                    items={bodyItems}
                    mode="activation"
                    caption={
                      bodyItems.length > 0 ? (
                        <>
                          <b>{bodyItems.length}</b> muscle{bodyItems.length !== 1 ? 's' : ''} targeted
                        </>
                      ) : (
                        'No muscles targeted yet'
                      )
                    }
                  />
                </div>
              </div>

              <div className="exercise-field-divider" />

              <div className="exercise-field-group">
                <div className="exercise-field-label">
                  <span>Target Muscle Groups</span>
                  {activations.length > 0 && (
                    <button
                      type="button"
                      className="exercise-clear-all-btn"
                      onClick={() => setActivations([])}
                    >
                      <RotateCcw size={13} />
                      <span>Clear all</span>
                    </button>
                  )}
                </div>

                {/* Category Pills */}
                <div className="exercise-muscle-category-pills">
                  <button
                    type="button"
                    className={`exercise-category-pill ${activeCategory === 'all' ? 'is-active' : ''}`}
                    onClick={() => setActiveCategory('all')}
                  >
                    All Regions
                  </button>
                  {groups.map(g => (
                    <button
                      key={g.id}
                      type="button"
                      className={`exercise-category-pill ${activeCategory === g.id ? 'is-active' : ''}`}
                      onClick={() => setActiveCategory(g.id)}
                    >
                      {g.name}
                    </button>
                  ))}
                </div>

                {/* Muscle Sliders */}
                <div className="exercise-muscle-sliders-list">
                  {groups
                    .filter(g => activeCategory === 'all' || activeCategory === g.id)
                    .map(group => (
                      <div key={group.id} className="exercise-muscle-group-section">
                        <div className="exercise-muscle-group-title">{group.name}</div>
                        <div className="exercise-muscle-group-rows">
                          {group.muscles.map(m => {
                            const act = activations.find(a => a.muscleGroupId === m.id)
                            const val = act?.activationPercent ?? 0
                            const isActive = val > 0

                            return (
                              <div
                                key={m.id}
                                className={`exercise-muscle-row ${isActive ? 'is-active' : ''}`}
                              >
                                <div className="exercise-muscle-row-info">
                                  <button
                                    type="button"
                                    className={`exercise-muscle-checkbox ${isActive ? 'is-checked' : ''}`}
                                    onClick={() => handleSetActivation(m.id, isActive ? 0 : 100)}
                                    aria-label={`Toggle ${m.name}`}
                                  >
                                    {isActive && <Check size={13} />}
                                  </button>
                                  <span className="exercise-muscle-name">{m.name}</span>
                                </div>

                                <div className="exercise-muscle-slider-ctrl">
                                  <input
                                    type="range"
                                    min={0}
                                    max={100}
                                    step={5}
                                    value={val}
                                    onChange={e => handleSetActivation(m.id, Number(e.target.value))}
                                    className="exercise-slider-input"
                                    style={{
                                      '--slider-pct': `${val}%`,
                                      '--slider-color': val > 75 ? '#ff3b30' : val > 45 ? '#ff9500' : val > 20 ? '#34c759' : '#007aff',
                                    } as React.CSSProperties}
                                  />
                                  <span className="exercise-muscle-pct-badge">{val}%</span>
                                </div>
                              </div>
                            )
                          })}
                        </div>
                      </div>
                    ))}
                </div>
              </div>
            </div>
          )}

          {/* Notifications */}
          {aiNotice && (
            <div className="exercise-editor-notice is-info" role="status">
              <Sparkles size={16} />
              <span>{aiNotice}</span>
              <button
                type="button"
                className="exercise-notice-dismiss"
                onClick={() => setAiNotice('')}
              >
                <X size={14} />
              </button>
            </div>
          )}

          {error && (
            <div className="exercise-editor-notice is-error" role="alert">
              <AlertCircle size={16} />
              <span>{error}</span>
              <button
                type="button"
                className="exercise-notice-dismiss"
                onClick={() => setError('')}
              >
                <X size={14} />
              </button>
            </div>
          )}

          {/* Sticky Bottom Actions Bar */}
          <div className="exercise-editor-footer">
            <button
              type="button"
              className="exercise-footer-cancel-btn"
              onClick={() => navigate(backHref)}
              disabled={busy}
            >
              Cancel
            </button>

            <div className="exercise-footer-right">
              {tab !== 'muscles' ? (
                <button
                  type="button"
                  className="exercise-footer-step-btn"
                  onClick={() => setTab(tab === 'basics' ? 'type' : 'muscles')}
                >
                  <span>Continue</span>
                  <ChevronRight size={17} />
                </button>
              ) : null}

              <button
                type="submit"
                className="exercise-footer-save-btn"
                disabled={busy || !name.trim()}
              >
                {busy ? (
                  <>
                    <Loader2 size={16} className="animate-spin" />
                    <span>Saving…</span>
                  </>
                ) : (
                  <span>{exercise ? 'Save Changes' : 'Create Exercise'}</span>
                )}
              </button>
            </div>
          </div>
        </form>
      </div>
    </Page>
  )
}

function FormHeroIcon({
  name,
  icon,
  exerciseType,
  size = 72,
}: {
  name: string
  icon?: string | null
  exerciseType: string
  size?: number
}) {
  const generated = generatedExerciseIconUrl(icon)
  const resolved = resolveExerciseIconFile({ name, icon, exerciseType })
  const iconUrl = appHref(`/exercise-icons/${resolved}.svg`)
  const typeObj = EXERCISE_TYPES.find(t => t.value === exerciseType)
  const color = typeObj?.color ?? '#007aff'

  return (
    <div
      className="exercise-form-hero-tile"
      style={{
        width: size,
        height: size,
        borderRadius: Math.round(size * 0.28),
        background: `color-mix(in srgb, ${color} 14%, var(--detail-surface))`,
        borderColor: `color-mix(in srgb, ${color} 24%, transparent)`,
      }}
    >
      {generated ? (
        <img src={generated} alt="" className="size-10 object-contain rounded-lg" />
      ) : resolved ? (
        <span
          aria-hidden="true"
          style={{
            display: 'block',
            width: size * 0.6,
            height: size * 0.6,
            backgroundColor: color,
            maskImage: `url("${iconUrl}")`,
            maskPosition: 'center',
            maskRepeat: 'no-repeat',
            maskSize: 'contain',
            WebkitMaskImage: `url("${iconUrl}")`,
            WebkitMaskPosition: 'center',
            WebkitMaskRepeat: 'no-repeat',
            WebkitMaskSize: 'contain',
          }}
        />
      ) : (
        <Dumbbell size={size * 0.5} style={{ color }} />
      )}
    </div>
  )
}
