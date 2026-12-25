# SGym inline MCP UI

The web and iOS coaches render normal Markdown plus declarative UI blocks. An MCP
client or model can append these blocks to a response; unknown or malformed
blocks are shown as ordinary text instead of being executed.

## Exercise body map

```text
:::sgym-ui body-map
{"title":"Barbell bench press","muscles":[{"name":"Upper Chest","activation":100,"role":"primary"},{"name":"Triceps","activation":70,"role":"secondary"}],"note":"Keep your shoulder blades gently retracted."}
:::
```

`activation` is a percentage from 0–100. Muscle names can be anatomical names
or broad groups such as `chest`, `back`, `shoulders`, `core`, or `upper legs`.

## Progress chart

```text
:::sgym-ui progress-chart
{"title":"Bench press","metric":"Estimated 1RM","unit":"lb","points":[{"label":"Jun 01","value":155},{"label":"Jun 15","value":165}]}
:::
```

Chart values must come from the relevant MCP/tool response. The coach is
prompted to use `sgym_exercise_details` for anatomy and
`sgym_exercise_progress` for historical charts.

## Exercise list

```text
:::sgym-ui exercise-list
{"title":"Chest exercises","muscle":"Chest","items":[{"name":"Barbell Bench Press","exerciseType":"barbell","lastUsedAt":null},{"name":"Cable Crossover","exerciseType":"cable","lastUsedAt":"2026-09-18T14:30:00.000Z"}]}
:::
```

This mirrors the Swift coach card: it shows the category, item count, an
equipment-aware icon, and a relative “last used” label. The optional
`onAddExercise` callback is available when embedding the component directly.

The renderer also supports `muscle-usage` and `weekly-targets`. Both inline and
multiline blocks are accepted, so this is valid too:

```text
:::sgym-ui muscle-usage {"title":"Muscle usage","period":"This week","items":[{"name":"Chest","sets":23,"activation":23}]} :::
```

## Planned workout

`sgym_plan_workout` stores plans for the signed-in user. The coach shows the
latest plan as a workout overview card, including the planner attribution,
exercise sets, and agent comments. Planned workout cards do not link to a
completed-session screen.

## Reusable MCP App body map

External MCP Apps clients use `sgym_bodymap` and `ui://sgym/bodymap` rather than
Markdown blocks. The HTML app receives a separate tool configuration, supports
male/female anatomy, supplied metrics, normalized comparisons and differences,
and shares muscle selections with capable hosts. The data tools also work
without UI. See [the MCP contract and examples](../convex/MCP.md#visual-bodymap-ui-mcp-apps).

The existing coach Markdown blocks and native/web components retain their current
contracts. The female artwork combines chest and some shoulder regions; the MCP
app identifies this limitation explicitly.
