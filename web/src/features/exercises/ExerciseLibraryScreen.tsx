import { AppIcon } from '../../components/icons/AppIcon'
import { useState } from 'react'
import { ChevronRight } from 'lucide-react'
import { appHref } from '../../app-paths'
import { ExercisesColorIcon } from '../../app/sidebar-icons'
import { RecentSearches } from '../../components/RecentSearches'
import { useSearchHistory } from '../../components/search-history'
import { TabChips, TabEmpty, TabLoading, TabPage, TabSearch } from '../../app/TabPage'
import { ExerciseCardView } from './ExerciseCardView'
import { TYPE_LABELS, TYPE_ORDER } from '../sessions/workout-session'
import { matchesExercise, readExerciseFilterMode, saveExerciseFilterMode, useExerciseCatalog, type ExerciseFilterMode } from './ExerciseCatalog'
import './exercise-library.css'

export function ExerciseLibraryScreen({ isGuest = false }: { isGuest?: boolean }) {
  const catalog = useExerciseCatalog(isGuest)
  const [search, setSearch] = useState('')
  const history = useSearchHistory('exercises')
  const [focused, setFocused] = useState(false)
  const [mode, setMode] = useState(readExerciseFilterMode)
  const [scope, setScope] = useState('All')
  const [now] = useState(Date.now)
  const query = search.trim().toLowerCase()
  const types = new Set(catalog?.exercises.map(exercise => exercise.exerciseType))
  const muscles = catalog?.groups.map(group => group.name) ?? []
  const options = mode === 'types' ? TYPE_ORDER.filter(type => types.has(type)) : muscles
  const rows = catalog?.groups
    .filter(group => mode !== 'muscles' || scope === 'All' || scope === group.name)
    .map(group => ({
      name: group.name,
      exercises: group.exercises.filter(exercise =>
        (mode !== 'types' || scope === 'All' || scope === exercise.exerciseType) &&
        matchesExercise(exercise, query, group.name, TYPE_LABELS[exercise.exerciseType] ?? exercise.exerciseType),
      ),
    }))
    .filter(group => group.exercises.length > 0)

  function selectFilter(nextMode: ExerciseFilterMode, nextScope: string) {
    if (nextMode !== mode) {
      setMode(nextMode)
      saveExerciseFilterMode(nextMode)
    }
    setScope(nextScope)
    window.scrollTo(0, 0)
  }

  return <TabPage title="Exercises" back="/dashboard" phoneTitle="large" className="exercise-library">
    <div className="exercise-library-toolbar" role="search" aria-label="Exercise catalog">
      <TabChips label={mode === 'types' ? 'Exercise types' : 'Muscle groups'} options={['All', ...options]} value={scope}
        onChange={value => selectFilter(mode, value)} format={value => mode === 'types' ? TYPE_LABELS[value] ?? value : value} />
      <div className="exercise-library-controls">
        <button className="exercise-library-control" type="button" aria-label={mode === 'types' ? 'Filter by muscles' : 'Filter by exercise types'}
          title={mode === 'types' ? 'Filter by muscles' : 'Filter by exercise types'} onClick={() => selectFilter(mode === 'types' ? 'muscles' : 'types', 'All')}>
          <AppIcon name="filter" size={22} />
        </button>
        <TabSearch label="Search exercises" placeholder="Name or muscle" value={search} onChange={value => { setSearch(value); window.scrollTo(0, 0) }} onFocusChange={setFocused} onSubmit={() => history.record(search)} />
        {!isGuest && <a className="exercise-library-control" href={appHref('/exercises/new')} aria-label="New exercise"><AppIcon name="plus" size={24} /></a>}
      </div>
    </div>
    {focused && !search && <RecentSearches queries={history.queries} onPick={setSearch} onClear={history.clear} />}
    {rows === undefined ? <TabLoading /> : rows.length === 0
      ? <TabEmpty icon={<ExercisesColorIcon />} title={query ? 'No matching exercises' : 'No exercises for this filter'} />
      : <div className="exercise-library-groups">{rows.map(group => <section key={group.name} className="exercise-library-group">
        <h2><button type="button" aria-label={mode === 'muscles' && scope === group.name ? 'Show all muscle groups' : `Filter by ${group.name}`}
          onClick={() => selectFilter('muscles', scope === group.name && mode === 'muscles' ? 'All' : group.name)}>
          {group.name}<ChevronRight size={15} aria-hidden="true" />
        </button></h2>
        <ul className={scope === 'All' ? 'exercise-library-shelf' : 'exercise-library-grid'}>{group.exercises.map(exercise =>
          <li key={exercise.id}><a className="exercise-catalog-card" href={appHref(`/exercises/${encodeURIComponent(exercise.id)}`)}>
            <ExerciseCardView exercise={exercise} now={now} />
          </a></li>
        )}</ul>
      </section>)}</div>}
  </TabPage>
}
