import type { RefCallback } from "react"

export type ComposerInputProps = {
  inputRef: RefCallback<HTMLElement>
  value: string
  onChange: (value: string) => void
  onSend: (value: string) => void
  onPaste: (clipboard: DataTransfer) => boolean
  visible: boolean
}
