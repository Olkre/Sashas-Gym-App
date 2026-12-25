import { AppIcon } from '../../components/icons/AppIcon'
import { useEffect, useRef, useState, type ChangeEvent, type FormEvent } from 'react'
import { useMutation, useQuery, useConvex } from 'convex/react'
import { anyApi } from 'convex/server'
import { useAuthActions } from '@convex-dev/auth/react'
import { Menu } from '@base-ui/react/menu'
import { Switch } from '@base-ui/react/switch'
import { useTheme } from '@sgym/chat/theme'
import { resetAnalytics } from '../../analytics'
import { appHref, appPathname } from '../../app-paths'
import { arrivedByPop, navigate, usePathname } from '../../navigation'
import { useAppearance } from '../../app/appearance'
import { Segmented, TabActionRow, TabEmpty, TabLoading, TabPage, TabRow, TabSearch, TabSection } from '../../app/TabPage'
import { AppAlert } from '../../components/AppAlert'
import { Button } from '../../components/ui/button'
import { SettingsColorIcon } from '../../app/sidebar-icons'
import { AiUsageDialog } from '../home/HomeSections'
import { cn } from '../../lib/utils'
import {
  Brain,
  Calculator,
  ChartLine,
  CircleUserRound,
  Gauge,
  Lock,
  LogOut,
  Medal,
  Moon,
  Palette,
  Pencil,
  RefreshCw,
  Scale,
  Smartphone,
  Trash2,
  Upload,
  UserRound,
  Weight,
} from 'lucide-react'

import { CoachMemorySheet } from './CoachMemorySettingsSheet'
import { TrainingSetupSheet } from './TrainingSetupSheet'
import { WeeklyTargetsSheet } from './WeeklyTargetsSheet'
import { OneRepMaxSheet } from './OneRepMaxSheet'
import { ThousandClubSheet } from './ThousandClubSheet'
import { PoliciesSheet } from './PoliciesSheet'
import { WorkoutImportSheet } from './WorkoutImportSheet'
import { BlockedAthletesSheet } from './BlockedUsersSheet'
import { BodyWeightSheet } from './BodyWeightSheet'
import { MemberCard } from './MemberCard'
import { useBadges } from './badges'
import { ActivityColorSheet } from './ActivityColorSheet'
import { ACTIVITY_COLORS, useActivityColor } from '../../app/activity-color'
import { useDeviceSetting, writeDeviceSetting } from '../../app/device-settings'
import { RecentSearches } from '../../components/RecentSearches'
import { useSearchHistory } from '../../components/search-history'
import { ProfilePhotoCropSheet, type PendingCropPhoto } from './ProfilePhotoCropSheet'
import { ProfileSettingsCoachSheet, type WebSettingChange } from './ProfileSettingsCoachSheet'
import { readHeightUnit, writeHeightUnit } from './SettingControlCard'
import { rankProfileSettings } from './ProfileSettingsSearch'
import { registrySynonyms, webSettingCandidates, webSettingRow } from './SettingsRegistry'
import { exportWorkoutData } from './workout-export'

type Member = {
  name?: string
  email?: string
  gender?: string
  isPrivate: boolean
  profileImageUrl?: string
  image?: string
}

type Blocked = { userId: string; name: string }
type ThousandClubData = {
  recordedTotalLb: number | null
  estimatedTotalLb: number | null
}
type MemoryData = { entries: { id: string }[] }

/** Sheets that open from the Settings page; every other one opens from Profile. */
const settingsPageSheets = new Set(['import-data', 'policies', 'blocked-athletes', 'ai-usage', 'activity-color'])
/** Rows that live on Profile itself; every other anchor is on the Settings page. */
const profileAnchors = new Set(['setting-displayName', 'setting-privateProfile', 'setting-signOut', 'setting-weeklyTarget', 'setting-trainingSetup'])
const settingsPagePath = '/settings/preferences'
const anchorPage = (anchor: string) => profileAnchors.has(anchor) ? '/settings' : settingsPagePath

export function AccountSettingsPage({ isGuest = false }: { isGuest?: boolean }) {
  const convex = useConvex()
  const me = useQuery(anyApi.users.me, isGuest ? 'skip' : {}) as Member | null | undefined
  const blocked = useQuery(anyApi.users.listBlockedUsers, isGuest ? 'skip' : {}) as Blocked[] | undefined
  const thousandClub = useQuery(anyApi.thousandClub.getMine, isGuest ? 'skip' : {}) as ThousandClubData | undefined
  const memories = useQuery(anyApi.coachMemory.list, isGuest ? 'skip' : {}) as MemoryData | undefined
  const canViewAppVersions = useQuery(anyApi.appVersions.canViewOverview, isGuest ? 'skip' : {}) as boolean | undefined
  const trainingSetupData = useQuery(anyApi.coachMemory.trainingSetup, isGuest ? 'skip' : {}) as { answers?: Record<string, string | undefined> } | null | undefined

  const updateName = useMutation(anyApi.users.updateDisplayName)
  const updateGender = useMutation(anyApi.users.setProfileGender)
  const photoUrl = useMutation(anyApi.users.generateProfileImageUploadUrl)
  const savePhoto = useMutation(anyApi.users.saveProfileImage)
  const deleteAccount = useMutation(anyApi.users.deleteAccountAndRelatedData)
  const setPrivacy = useMutation(anyApi.users.setProfilePrivacy)
  const { signOut } = useAuthActions()

  const [dark, setDark] = useAppearance()
  const { theme, setTheme } = useTheme()
  const { data: badges } = useBadges(isGuest)
  const [flipped, setFlipped] = useState(false)

  // Weight unit state synced with localStorage matching iOS FastGym
  const [unit, setUnitState] = useState<'lb' | 'kg'>(() => {
    return (localStorage.getItem('FastGym.weightUnit') as 'lb' | 'kg') || 'lb'
  })
  function changeUnit(newUnit: 'lb' | 'kg') {
    if (newUnit === unit) return
    setUnitState(newUnit)
    localStorage.setItem('FastGym.weightUnit', newUnit)
    window.dispatchEvent(new CustomEvent('FastGym.weightUnitChanged', { detail: newUnit }))
  }

  const [heightUnit, setHeightUnitState] = useState<'in' | 'cm'>(readHeightUnit)
  function changeHeightUnit(next: 'in' | 'cm') {
    if (next === heightUnit) return
    setHeightUnitState(next)
    writeHeightUnit(next)
  }

  useEffect(() => {
    const onHeightUnitChanged = (event: Event) => {
      const next = (event as CustomEvent<string>).detail
      if (next === 'in' || next === 'cm') setHeightUnitState(next)
    }
    window.addEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
    return () => window.removeEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
  }, [])

  // Profile editing
  const [editingName, setEditingName] = useState(false)
  const [nameDraft, setNameDraft] = useState('')
  const fileInputRef = useRef<HTMLInputElement>(null)

  // Sub-sheets visibility & search (URL-driven so each modal has its own linkable URL)
  const pathname = usePathname()
  const activeModal = pathname.startsWith('/settings/')
    ? pathname.slice('/settings/'.length).replace(/\/+$/, '')
    : ''
  const openModal = (slug: string) => void navigate(`/settings/${slug}`)
  // Profile and Settings are two pages of this screen. A sheet belongs to one of them; Ask Coach opens over either.
  const [coachPage, setCoachPage] = useState('/settings')
  const basePage = activeModal === 'ask-coach' ? coachPage
    : activeModal === 'preferences' || settingsPageSheets.has(activeModal) ? settingsPagePath : '/settings'
  const onSettingsPage = basePage === settingsPagePath
  const closeModal = () => void navigate(basePage)

  const [searchQuery, setSearchQuery] = useState('')
  const [settingsCoachInitialRequest, setSettingsCoachInitialRequest] = useState('')
  const ai = useDeviceSetting('ai')
  const recentSearches = useDeviceSetting('recentSearches')
  const activityColor = useActivityColor()
  const history = useSearchHistory('settings')
  const settingsCoachOpen = activeModal === 'ask-coach'
  const bodyWeightOpen = activeModal === 'body-weight'
  const coachMemoryOpen = activeModal === 'coach-memory'
  const trainingSetupOpen = activeModal === 'training-setup'
  const weeklyTargetsOpen = activeModal === 'weekly-targets'
  const oneRepMaxOpen = activeModal === 'one-rep-max'
  const thousandClubOpen = activeModal === '1000-club'
  const policiesOpen = activeModal === 'policies'
  const blockedAthletesOpen = activeModal === 'blocked-athletes'

  const highlightSetting = (elementId: string) => {
    window.setTimeout(() => {
      const target = document.getElementById(elementId)
      if (!target) return
      target.scrollIntoView({ behavior: 'smooth', block: 'center' })
      target.animate(
        [
          {
            backgroundColor: 'color-mix(in srgb, var(--primary) 16%, transparent)',
            boxShadow: '0 0 0 2px color-mix(in srgb, var(--primary) 42%, transparent)',
            borderRadius: '14px',
          },
          {
            backgroundColor: 'color-mix(in srgb, var(--primary) 16%, transparent)',
            boxShadow: '0 0 0 2px color-mix(in srgb, var(--primary) 42%, transparent)',
            borderRadius: '14px',
            offset: 0.25,
          },
          {
            backgroundColor: 'transparent',
            boxShadow: '0 0 0 0 transparent',
            borderRadius: '14px',
          },
        ],
        { duration: 1200, easing: 'ease-out' },
      )
    }, 80)
  }

  useEffect(() => {
    if (pathname !== '/settings' && pathname !== settingsPagePath) return
    const runHashHighlight = () => {
      const hash = window.location.hash.replace(/^#/, '')
      if (hash.startsWith('setting-')) {
        // Links made before Settings had its own page still point at Profile.
        // Read the live path: this also runs while `navigate` is still notifying listeners.
        if (anchorPage(hash) !== appPathname(window.location.pathname)) {
          void navigate(`${anchorPage(hash)}#${hash}`, { replace: true, animate: false })
          return
        }
        setSearchQuery('')
        highlightSetting(hash)
      }
    }
    runHashHighlight()
    window.addEventListener('hashchange', runHashHighlight)
    window.addEventListener('sgym:navigate', runHashHighlight)
    return () => {
      window.removeEventListener('hashchange', runHashHighlight)
      window.removeEventListener('sgym:navigate', runHashHighlight)
    }
  }, [pathname])

  // Status & export
  const [busy, setBusy] = useState(false)
  const [exporting, setExporting] = useState(false)
  const [exportStatus, setExportStatus] = useState<string | null>(null)
  const [error, setError] = useState('')
  const [savedMessage, setSavedMessage] = useState('')
  const [photoToCrop, setPhotoToCrop] = useState<PendingCropPhoto | null>(null)

  useEffect(() => {
    const url = photoToCrop?.url
    return () => {
      if (url) URL.revokeObjectURL(url)
    }
  }, [photoToCrop])

  // Account deletion
  const [deleting, setDeleting] = useState(false)
  const [deleteConfirmation, setDeleteConfirmation] = useState('')

  const [searching, setSearching] = useState(false)

  // Each page comes into focus once; after that it stays as it was left.
  const [settledPage, setSettledPage] = useState('')
  const [arrival, setArrival] = useState({ page: basePage, popped: arrivedByPop() })
  if (arrival.page !== basePage) setArrival({ page: basePage, popped: arrivedByPop() })
  const loaded = Boolean(me)
  useEffect(() => {
    if (!loaded) return
    const timer = window.setTimeout(() => setSettledPage(basePage), 1300)
    return () => window.clearTimeout(timer)
  }, [basePage, loaded])
  const instant = settledPage === basePage || arrival.popped

  function showNotification(msg: string) {
    setSavedMessage(msg)
    setTimeout(() => setSavedMessage(''), 3000)
  }

  function handlePhotoUpload(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file || busy) return
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 10 * 1024 * 1024) {
      setError('Choose a JPEG, PNG or WebP image smaller than 10 MB.')
      return
    }
    setError('')
    setPhotoToCrop({ file, url: URL.createObjectURL(file) })
  }

  async function uploadCroppedPhoto(blob: Blob) {
    setPhotoToCrop(null)
    setBusy(true)
    setError('')
    try {
      const url = (await photoUrl({})) as string
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'image/jpeg' },
        body: blob,
      })
      if (!response.ok) throw new Error('Photo upload failed. Please try again.')
      const result = (await response.json()) as { storageId: string }
      await savePhoto({ storageId: result.storageId })
      showNotification('Profile photo updated.')
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not upload photo.')
    } finally {
      setBusy(false)
    }
  }

  async function handleSaveName(event: FormEvent) {
    event.preventDefault()
    const trimmed = nameDraft.trim()
    if (!trimmed || trimmed === me?.name) {
      setEditingName(false)
      return
    }
    setBusy(true)
    setError('')
    try {
      await updateName({ name: trimmed })
      setEditingName(false)
      showNotification('Display name saved.')
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save name.')
    } finally {
      setBusy(false)
    }
  }

  async function handlePrivacyToggle(value: boolean) {
    setBusy(true)
    setError('')
    try {
      await setPrivacy({ isPrivate: value })
      showNotification(value ? 'Profile set to private.' : 'Profile is now visible.')
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not update privacy setting.')
    } finally {
      setBusy(false)
    }
  }

  async function handleAnatomyChange(gender: 'male' | 'female') {
    if (me?.gender === gender) return
    setBusy(true)
    setError('')
    try {
      await updateGender({ gender })
      showNotification('Body-map anatomy saved.')
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not update anatomy preference.')
    } finally {
      setBusy(false)
    }
  }

  async function handleExport() {
    if (exporting) return
    setExporting(true)
    setExportStatus('Fetching workouts…')
    setError('')
    try {
      const { count } = await exportWorkoutData(convex, (c) => {
        setExportStatus(`Fetched ${c} workouts…`)
      })
      showNotification(`Exported ${count} workouts to CSV and JSON.`)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not export workout data.')
    } finally {
      setExporting(false)
      setExportStatus(null)
    }
  }

  async function handleDeleteAccount(e: FormEvent) {
    e.preventDefault()
    if (deleteConfirmation !== 'DELETE' || busy) return
    setBusy(true)
    setError('')
    try {
      await deleteAccount({})
      resetAnalytics()
      await signOut()
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not delete account.')
      setBusy(false)
    }
  }

  if (isGuest) {
    return (
      <TabPage title="Profile" phoneTitle="hidden">
        <TabEmpty icon={<SettingsColorIcon />} title="Sign in to manage your account">
          <p>Sign in to sync your workouts, customize Coach memory, and set weekly targets.</p>
          <Button
            size="lg"
            className="rounded-full"
            render={<a href={appHref('/settings?signin=1')} />}
            nativeButton={false}
          >
            Sign in
          </Button>
        </TabEmpty>
      </TabPage>
    )
  }

  if (me === undefined) {
    return (
      <TabPage title="Profile" phoneTitle="hidden">
        <TabLoading rows={6} />
      </TabPage>
    )
  }

  if (!me) {
    return (
      <TabPage title="Profile" phoneTitle="hidden">
        <TabEmpty icon={<SettingsColorIcon />} title="Account unavailable" />
      </TabPage>
    )
  }

  const userPhoto = me.profileImageUrl || me.image
  const isEstimated = typeof window !== 'undefined' ? localStorage.getItem('FastGym.thousandClubEstimated') !== 'false' : true
  const thousandClubVal = isEstimated ? thousandClub?.estimatedTotalLb : (thousandClub?.recordedTotalLb ?? thousandClub?.estimatedTotalLb)
  const thousandClubTotal = thousandClubVal
    ? `${Math.round(thousandClubVal * (unit === 'kg' ? 0.45359237 : 1)).toLocaleString()} ${unit}`
    : 'Squat · Bench · Deadlift'

  const searchCandidates = webSettingCandidates(heightUnit)
  const trimmedSearch = searchQuery.trim()
  const searchResults = trimmedSearch ? rankProfileSettings(searchCandidates, trimmedSearch, registrySynonyms) : []

  const openSearchResult = (id: string) => {
    const href = webSettingRow(id)?.href
    if (id === 'displayName') {
      setSearchQuery('')
      setNameDraft(me.name ?? '')
      setEditingName(true)
    } else if (id === 'profilePhoto') {
      setSearchQuery('')
      fileInputRef.current?.click()
    } else if (id === 'privacy') void handlePrivacyToggle(!me.isPrivate)
    else if (id === 'exportData') void handleExport()
    else if (id === 'weightUnit') changeUnit(unit === 'lb' ? 'kg' : 'lb')
    else if (id === 'heightUnit') changeHeightUnit(heightUnit === 'in' ? 'cm' : 'in')
    else if (id === 'anatomy') void handleAnatomyChange(me.gender === 'female' ? 'male' : 'female')
    else if (id === 'darkAppearance') setDark(!dark)
    else if (id === 'signIn') { resetAnalytics(); void signOut() }
    else if (id === 'delete') {
      setSearchQuery('')
      setDeleting(true)
    } else if (href) void navigate(href)
  }

  /** Coach's Open button: go to the page, or show the row on this page, without changing anything. */
  const openSettingPlace = (id: string) => {
    const row = webSettingRow(id)
    if (!row) return
    setSearchQuery('')
    if (row.href) void navigate(row.href)
    else if (row.anchor) void navigate(`${anchorPage(row.anchor)}#${row.anchor}`)
  }

  const settingsCoachSnapshot: Record<string, unknown> = {
    weightUnit: unit,
    heightUnit,
    darkAppearance: dark ? 'on' : 'off',
    bodyMapAnatomy: me.gender === 'female' ? 'female' : 'male',
    privateProfile: me.isPrivate ? 'on' : 'off',
    ...(me.name ? { displayName: me.name } : {}),
    ...(trainingSetupData?.answers ? { trainingSetup: trainingSetupData.answers } : {}),
  }

  async function applyCoachSetting(change: WebSettingChange) {
    if (change.setting === 'weightUnit' && (change.value === 'lb' || change.value === 'kg')) {
      changeUnit(change.value)
      showNotification(`Weight unit updated to ${change.value}`)
    } else if (change.setting === 'heightUnit' && (change.value === 'in' || change.value === 'cm')) {
      changeHeightUnit(change.value)
      showNotification(`Height unit updated to ${change.value}`)
    } else if (change.setting === 'darkAppearance') {
      setDark(change.value === 'on')
      showNotification(`Dark appearance ${change.value === 'on' ? 'enabled' : 'disabled'}`)
    } else if (change.setting === 'bodyMapAnatomy' && (change.value === 'male' || change.value === 'female')) {
      await handleAnatomyChange(change.value)
    } else if (change.setting === 'privateProfile') {
      await handlePrivacyToggle(change.value === 'on')
    }
  }

  const closeSearch = () => {
    setSearching(false)
    setSearchQuery('')
  }

  const openSettingsCoach = (initial = '') => {
    setSettingsCoachInitialRequest(initial)
    setCoachPage(basePage)
    openModal('ask-coach')
  }

  const results = searchResults.length === 0
    ? <TabEmpty icon={<SettingsColorIcon />} title={`No settings match “${trimmedSearch}”`}>
      <p data-ai-only>Ask Coach to change a preference or guide you to the right setting.</p>
      <button data-ai-only type="button" className="app-glass-capsule" onClick={() => openSettingsCoach(trimmedSearch)}>
        <AppIcon name="sparkles" size={18} />Ask Coach
      </button>
    </TabEmpty>
    : <TabSection>
      {searchResults.map(item => {
        const href = webSettingRow(item.id)?.href
        const row = { title: item.title, subtitle: item.summary }
        return href
          ? <TabRow key={item.id} href={href} {...row} />
          : <TabActionRow key={item.id} chevron {...row} onClick={() => openSearchResult(item.id)} />
      })}
    </TabSection>

  const profile = <>
    <div className="member-header" id="setting-displayName">
      <MemberCard name={me.name || 'Athlete'} email={me.email} photo={userPhoto} badges={badges} flipped={flipped} onFlip={() => setFlipped(!flipped)} />
      <div className="member-actions">
        <Menu.Root>
          <Menu.Trigger className="app-glass-capsule is-solid" disabled={busy}><Pencil size={16} strokeWidth={2.4} />Edit profile</Menu.Trigger>
          <Menu.Portal>
            <Menu.Positioner sideOffset={8} align="start" className="z-50">
              <Menu.Popup className="member-menu">
                <Menu.Item className="member-menu-item" onClick={() => { setNameDraft(me.name || ''); setEditingName(true) }}><Pencil size={19} />Edit display name</Menu.Item>
                <Menu.Item className="member-menu-item" onClick={() => fileInputRef.current?.click()}><AppIcon name="camera" size={20} />Change photo</Menu.Item>
                <Menu.Item className="member-menu-item" onClick={() => void navigate('/profile')}><UserRound size={19} />View public profile</Menu.Item>
              </Menu.Popup>
            </Menu.Positioner>
          </Menu.Portal>
        </Menu.Root>
        <button type="button" className="app-glass-capsule app-reveal member-flip" onClick={() => setFlipped(!flipped)}><RefreshCw size={16} strokeWidth={2.4} />{flipped ? 'Flip to profile' : 'Flip to badges'}</button>
      </div>
    </div>

    <TabSection>
      <TabActionRow id="setting-privateProfile" icon={<Lock />} title="Private profile" trailing={<Switch.Root className="privacy-switch" checked={me.isPrivate} disabled={busy} onCheckedChange={checked => void handlePrivacyToggle(checked)} aria-label="Private profile"><Switch.Thumb className="privacy-switch-thumb" /></Switch.Root>} />
      <TabRow href="/year-in-training" icon={<AppIcon name="chartBar" size={22} />} title="Year in training" />
      <TabRow href="/badges" icon={<Medal />} title="Badges" />
      <TabRow href="/settings/body-weight" icon={<ChartLine />} title="Body weight" />
    </TabSection>
    <TabSection>
      <TabRow href="/settings/1000-club" icon={<Weight />} title="1000 club" subtitle={thousandClubTotal} />
      <TabRow href="/settings/one-rep-max" icon={<Calculator />} title="1RM calculator" />
    </TabSection>
    <TabSection>
      <TabRow href="/exercises" icon={<AppIcon name="dumbbell" size={22} />} title="Exercises" />
      <TabRow href="/leaderboard" icon={<AppIcon name="people" size={22} />} title="Community" />
    </TabSection>
    <TabSection title="Training">
      <TabRow id="setting-weeklyTarget" href="/settings/weekly-targets" icon={<AppIcon name="target" size={22} />} title="Weekly targets" />
      <TabRow id="setting-trainingSetup" href="/settings/training-setup" icon={<AppIcon name="clipboard" size={22} />} title="Training setup" />
      {ai && <TabRow href="/settings/coach-memory" icon={<Brain />} title="Coach memory" trailing={memories?.entries?.length || undefined} />}
    </TabSection>
    <TabSection>
      <TabRow href={settingsPagePath} icon={<AppIcon name="settings" size={22} />} title="Settings" />
    </TabSection>
    <TabSection>
      <TabActionRow id="setting-signOut" accent icon={<LogOut />} title="Sign out" onClick={() => {
        resetAnalytics()
        void signOut()
      }} />
    </TabSection>
  </>

  const settings = <>
    <TabSection title="Preferences">
      <TabActionRow id="setting-weightUnit" icon={<Scale />} title="Weight unit" trailing={<Segmented label="Weight unit" value={unit} onChange={changeUnit} options={[{ value: 'lb', label: 'lb' }, { value: 'kg', label: 'kg' }]} />} />
      <TabActionRow id="setting-heightUnit" icon={<AppIcon name="ruler" size={22} />} title="Height unit" trailing={<Segmented label="Height unit" value={heightUnit} onChange={changeHeightUnit} options={[{ value: 'in', label: 'in' }, { value: 'cm', label: 'cm' }]} />} />
      <TabActionRow id="setting-bodyMapAnatomy" icon={<UserRound />} title="Body map" trailing={<Segmented label="Body-map anatomy" value={me.gender === 'female' ? 'female' : 'male'} disabled={busy} onChange={gender => void handleAnatomyChange(gender)} options={[{ value: 'male', label: 'Male' }, { value: 'female', label: 'Female' }]} />} />
      <TabActionRow id="setting-ai" icon={<AppIcon name="sparkles" size={22} />} title="AI features" trailing={<Switch.Root className="privacy-switch" checked={ai} onCheckedChange={on => writeDeviceSetting('ai', on)} aria-label="AI features"><Switch.Thumb className="privacy-switch-thumb" /></Switch.Root>} />
      <TabActionRow id="setting-recentSearches" icon={<AppIcon name="clock" size={22} />} title="Recent searches" trailing={<Switch.Root className="privacy-switch" checked={recentSearches} onCheckedChange={on => writeDeviceSetting('recentSearches', on)} aria-label="Recent searches"><Switch.Thumb className="privacy-switch-thumb" /></Switch.Root>} />
    </TabSection>
    <TabSection title="Appearance">
      <TabActionRow id="setting-darkAppearance" icon={<Moon />} title="Theme" trailing={<Segmented label="Theme" value={theme} onChange={setTheme} options={[{ value: 'system', label: 'Auto' }, { value: 'light', label: 'Light' }, { value: 'dark', label: 'Dark' }]} />} />
      <TabRow href="/settings/activity-color" icon={<Palette />} title="Activity color" trailing={<span className="flex items-center gap-2"><i className="size-4 rounded-full" style={{ background: `#${activityColor}` }} />{ACTIVITY_COLORS.find(([, hex]) => hex === activityColor)?.[0] ?? 'Custom'}</span>} />
    </TabSection>
    <TabSection title="Your data">
      <TabRow href="/settings/import-data" icon={<Upload />} title="Import data" subtitle="Review and import an SGym CSV or JSON export" />
      <TabActionRow id="setting-exportData" icon={<AppIcon name="exportFile" size={22} />} title="Export data" subtitle={exportStatus || 'Download every workout as CSV and JSON'} disabled={exporting} onClick={() => void handleExport()} />
    </TabSection>
    <TabSection title="Advanced">
      {ai && <TabRow href="/settings/ai-usage" icon={<Gauge />} title="AI usage" />}
      <TabRow href="/settings/blocked-athletes" icon={<CircleUserRound />} title="Blocked athletes" trailing={blocked?.length || undefined} />
      {canViewAppVersions && <TabRow href="/admin/app-versions" icon={<Smartphone />} title="App versions" />}
      <TabRow href="/labs/coach-review" icon={<AppIcon name="sparkles" size={22} />} title="Coach review" />
      <TabRow href="/labs/agents" icon={<AppIcon name="sparkles" size={22} />} title="Compare agents" />
    </TabSection>
    <TabSection title="Legal">
      <TabRow href="/settings/policies" icon={<AppIcon name="handRaised" size={22} />} title="Data & Privacy Policy" />
    </TabSection>
    <TabSection title="Danger zone">
      <TabActionRow id="setting-deleteAccount" danger icon={<Trash2 />} title="Delete account" onClick={() => setDeleting(true)} />
    </TabSection>
  </>

  const search = <TabSearch key={searching ? 'open' : 'bar'} autoFocus={searching} label="Search settings or ask Coach what to change" placeholder="Search settings" value={searchQuery} onChange={setSearchQuery} onSubmit={() => history.record(searchQuery)} />
  return (
    <TabPage
      key={basePage}
      title={onSettingsPage ? 'Settings' : 'Profile'}
      phoneTitle={onSettingsPage ? 'large' : 'hidden'}
      back={onSettingsPage ? '/settings' : undefined}
      pushed={onSettingsPage}
      className={instant ? 'is-instant' : undefined}
    >
      <div className={cn('settings-search-bar tab-toolbar', searching && 'is-open')}>
        {search}
        {searching && <button type="button" className="app-glass-circle md:hidden" aria-label="Close search" onClick={closeSearch}><AppIcon name="sfXmark" size={18} /></button>}
      </div>
      <div className="settings-groups">{trimmedSearch ? results : searching && history.queries.length > 0 ? <RecentSearches queries={history.queries} onPick={setSearchQuery} onClear={history.clear} /> : onSettingsPage ? settings : profile}</div>
      {!searching && <button type="button" className="app-glass-circle settings-search-button" aria-label="Search settings" onClick={() => { setSearching(true); window.scrollTo(0, 0) }}><AppIcon name="sfSearch" size={21} /></button>}

      {savedMessage && !error && <div role="status" className="settings-toast">{savedMessage}</div>}
      {error && <div role="alert" className="settings-toast is-error">{error}</div>}
      <input ref={fileInputRef} type="file" accept="image/jpeg,image/png,image/webp" className="hidden" onChange={handlePhotoUpload} />

      <AppAlert open={editingName} onClose={() => setEditingName(false)} title="Edit display name">
        <form onSubmit={handleSaveName}>
          <input type="text" required maxLength={80} value={nameDraft} onChange={event => setNameDraft(event.target.value)} aria-label="Display name" autoComplete="name" />
          <div className="app-alert-actions">
            <button type="button" onClick={() => setEditingName(false)}>Cancel</button>
            <button type="submit" className="is-primary" disabled={busy || !nameDraft.trim()}>Save</button>
          </div>
        </form>
      </AppAlert>
      <AppAlert open={deleting} onClose={() => { setDeleting(false); setDeleteConfirmation('') }} title="Delete account?"
        message="This permanently removes your account and all related workout history, exercise records, and Coach notes. This cannot be undone. Type DELETE to confirm.">
        <form onSubmit={handleDeleteAccount}>
          <input type="text" autoComplete="off" autoCapitalize="characters" aria-label="Type DELETE to confirm" placeholder="DELETE" value={deleteConfirmation} onChange={event => setDeleteConfirmation(event.target.value)} />
          <div className="app-alert-actions">
            <button type="button" onClick={() => { setDeleting(false); setDeleteConfirmation('') }}>Cancel</button>
            <button type="submit" className="is-danger" disabled={deleteConfirmation !== 'DELETE' || busy}>{busy ? 'Deleting…' : 'Delete'}</button>
          </div>
        </form>
      </AppAlert>

      {/* MODAL DIALOG SHEETS */}
      {activeModal === 'import-data' && <WorkoutImportSheet onClose={closeModal} />}
      {activeModal === 'ai-usage' && <AiUsageDialog onClose={closeModal} />}
      <ProfileSettingsCoachSheet
        open={settingsCoachOpen}
        initialRequest={settingsCoachInitialRequest}
        snapshot={settingsCoachSnapshot}
        onApply={applyCoachSetting}
        onOpenPlace={openSettingPlace}
        onOpenInSettings={(setting) => {
          setSearchQuery('')
          if (setting === 'trainingSetup') {
            openModal('training-setup')
          } else if (setting === 'weeklyTarget') {
            openModal('weekly-targets')
          } else if (setting === 'coachMemory') {
            openModal('coach-memory')
          } else {
            void navigate(`${anchorPage(`setting-${setting}`)}#setting-${setting}`)
          }
        }}
        onClose={closeModal}
      />
      <BodyWeightSheet open={bodyWeightOpen} onClose={closeModal} />
      <CoachMemorySheet open={coachMemoryOpen} onClose={closeModal} />
      <TrainingSetupSheet open={trainingSetupOpen} onClose={closeModal} />
      <WeeklyTargetsSheet open={weeklyTargetsOpen} onClose={closeModal} />
      <OneRepMaxSheet open={oneRepMaxOpen} onClose={closeModal} unit={unit} />
      <ThousandClubSheet open={thousandClubOpen} onClose={closeModal} unit={unit} />
      <ActivityColorSheet open={activeModal === 'activity-color'} onClose={closeModal} />
      <PoliciesSheet open={policiesOpen} onClose={closeModal} />
      <BlockedAthletesSheet open={blockedAthletesOpen} onClose={closeModal} />
      <ProfilePhotoCropSheet
        photo={photoToCrop}
        busy={busy}
        onCancel={() => setPhotoToCrop(null)}
        onConfirm={(blob) => void uploadCroppedPhoto(blob)}
      />
    </TabPage>
  )
}
