import { ActivityCheckIcon } from '../AssistantActivityIcons'

export function CopyIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 20 20" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path d="M5.48047 13.3262C4.17969 13.3262 3.49414 12.6465 3.49414 11.3574V5.35156C3.49414 4.06836 4.17969 3.38867 5.48047 3.38867H11.4512C12.7461 3.38867 13.4375 4.06836 13.4375 5.35156V6.3125H14.4219C15.7168 6.3125 16.4082 6.99805 16.4082 8.28125V14.1992C16.4082 15.4824 15.7168 16.168 14.4219 16.168H8.53906C7.23828 16.168 6.55273 15.4883 6.55273 14.1992V13.3262H5.48047ZM5.5918 12.0254H6.55273V8.28125C6.55273 6.99805 7.23828 6.3125 8.53906 6.3125H12.1309V5.49219C12.1309 4.95312 11.8496 4.68945 11.3398 4.68945H5.5918C5.07617 4.68945 4.80078 4.95312 4.80078 5.49219V11.2227C4.80078 11.7617 5.07617 12.0254 5.5918 12.0254Z" fill="#8A95A3" />
    </svg>
  )
}

export function CopyIconSwap({ copied }: { copied: boolean }) {
  return (
    <span className="t-icon-swap" data-state={copied ? 'b' : 'a'} aria-hidden="true">
      <span className="t-icon" data-icon="a"><CopyIcon /></span>
      <span className="t-icon" data-icon="b"><ActivityCheckIcon /></span>
    </span>
  )
}
