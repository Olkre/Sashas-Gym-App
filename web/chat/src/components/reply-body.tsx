import * as React from "react"
import { Streamdown, defaultRehypePlugins } from "streamdown"
import { MARKDOWN_ICONS } from "@/components/markdown-icons"
import { PrChartCard } from "@/components/pr-chart"
import { InsightView } from "@/components/more-insights"
import { ExerciseSuggestionsList } from "@/components/exercise-suggestions"
import {
  TrainingLoadCard,
  WeeklyFocusCard,
} from "@/components/fitness-insights"
import type { ChatMessage } from "@/lib/chat"
import { isChartInsight, type Insight } from "@/lib/sse"
import { replyParts } from "@/lib/reply-layout"
import { rehypeMentions, type MentionFinder } from "@/lib/mentions"

const InsightCards = React.lazy(() => import("@/components/insight-cards"))

/** Text and attached visuals share one reading flow, including while streaming. */
export function ReplyBody({
  message,
  streaming,
  onAsk,
  onEditInsight,
  mentions,
}: {
  message: ChatMessage
  /** Draws exercise, muscle and equipment chips in the text. */
  mentions?: MentionFinder
  streaming: boolean
  onAsk: (question: string) => void
  /** Saves a change the user made inside a card, such as an unsaved plan. */
  onEditInsight?: (id: string, insight: Insight) => void
}) {
  const rehypePlugins = React.useMemo(
    () =>
      mentions
        ? [...Object.values(defaultRehypePlugins), rehypeMentions(mentions)]
        : undefined,
    [mentions]
  )
  const cards = new Map<string, React.ReactNode>()
  for (const { id, chart } of message.charts ?? []) {
    cards.set(id, <PrChartCard chart={chart} />)
  }
  for (const { id, data } of message.trainingLoads ?? []) {
    cards.set(id, <TrainingLoadCard data={data} />)
  }
  for (const { id, data } of message.weeklyFocus ?? []) {
    cards.set(id, <WeeklyFocusCard data={data} />)
  }
  for (const { id, insight } of message.insights ?? []) {
    if (isChartInsight(insight) && insight.kind === "exercises") {
      cards.set(
        id,
        <ExerciseSuggestionsList
          data={insight.data}
          onAsk={streaming ? undefined : onAsk}
        />
      )
    } else if (isChartInsight(insight)) {
      if (insight.kind !== "recent-workouts")
        cards.set(
          id,
          <InsightView
            insight={insight}
            onChange={
              streaming || !onEditInsight
                ? undefined
                : (next) => onEditInsight(id, next)
            }
          />
        )
    } else {
      cards.set(
        id,
        <React.Suspense fallback={null}>
          <InsightCards
            insights={[{ id, insight }]}
            onAsk={streaming ? undefined : onAsk}
          />
        </React.Suspense>
      )
    }
  }
  return replyParts(message.content, [...cards.keys()], streaming).map(
    (part) =>
      part.type === "card" ? (
        <div key={part.key} className="my-1 w-full min-w-0">
          {cards.get(part.id)}
        </div>
      ) : (
        <Streamdown
          key={part.key}
          className="markdown-response space-y-2"
          icons={MARKDOWN_ICONS}
          rehypePlugins={rehypePlugins}
          isAnimating={streaming}
          linkSafety={{ enabled: false }}
          tableMaxHeight="min(70vh, 40rem)"
          animated={{ animation: "blurIn" }}
        >
          {part.text}
        </Streamdown>
      )
  )
}
