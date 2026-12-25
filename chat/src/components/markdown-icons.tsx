import { cn } from "cn"
import type { IconMap } from "streamdown"

import {
  CopyIcon,
  DownloadIcon,
  Maximize2Icon,
} from "@/components/icons"

function sizedIcon(Icon: IconMap["CopyIcon"]): IconMap["CopyIcon"] {
  return function SizedIcon({ className, ...props }) {
    return <Icon {...props} className={cn("size-[15px]", className)} />
  }
}

/** Match Markdown table actions to the icon family and glyph size in chat controls. */
export const MARKDOWN_ICONS: Partial<IconMap> = {
  CopyIcon: sizedIcon(CopyIcon),
  DownloadIcon: sizedIcon(DownloadIcon),
  Maximize2Icon: sizedIcon(Maximize2Icon),
}
