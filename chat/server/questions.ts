import type { FunctionTool } from "./mcp"

/** Local tool: presents a question and ends this turn until the person answers. */
export const ASK_QUESTION_TOOL: FunctionTool = {
  type: "function",
  function: {
    name: "ask_question",
    description:
      "Ask the user a clarification with clickable choices. Use this instead of a plain-text question when the answer can be selected from options. Ask 1–3 short questions, one at a time in the card. Use radio for one answer and check for multiple answers. A custom-answer field is included automatically. This pauses the turn; do not call tools that require an answer in the same turn. Exercise choices must come from actual tool results or the user's words.",
    parameters: {
      type: "object",
      additionalProperties: false,
      properties: {
        questions: {
          type: "array",
          minItems: 1,
          maxItems: 3,
          items: {
            type: "object",
            additionalProperties: false,
            properties: {
              question: { type: "string", minLength: 1, maxLength: 300 },
              type: { type: "string", enum: ["radio", "check"] },
              options: {
                type: "array",
                minItems: 2,
                maxItems: 6,
                uniqueItems: true,
                items: { type: "string", minLength: 1, maxLength: 160 },
              },
            },
            required: ["question", "type", "options"],
          },
        },
      },
      required: ["questions"],
    },
  },
}
