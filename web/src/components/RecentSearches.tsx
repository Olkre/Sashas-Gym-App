import { AppIcon } from './icons/AppIcon'
import './recent-searches.css'

/** iOS `RecentSearchQueriesView`: what was searched before, shown while the field is open and empty. */
export function RecentSearches({ queries, onPick, onClear }: { queries: string[]; onPick: (query: string) => void; onClear: () => void }) {
  if (queries.length === 0) return null
  // Keep the field focused while a row is pressed, or the list would close first.
  return <section className="recent-searches" aria-label="Recent searches" onPointerDown={event => event.preventDefault()}>
    <header><h2>Recent searches</h2><button type="button" onClick={onClear}>Clear</button></header>
    <ul>{queries.map(query => <li key={query}><button type="button" onClick={() => onPick(query)}><AppIcon name="clock" size={17} /><span>{query}</span></button></li>)}</ul>
  </section>
}
