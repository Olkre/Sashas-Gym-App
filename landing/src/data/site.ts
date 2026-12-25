import type { BenefitIcon } from "../components/BoltCard";

/** Site copy and links — edit here. */
export const site = {
  name: "Sasha's Gym",
  tagline: "Train with clarity. Log with speed.",
  description:
    "Sasha's Gym helps you run workouts, log sets, and see progress without the noise. Available on the App Store.",
  /** Direct App Store listing. */
  appStoreUrl: "https://apps.apple.com/us/app/sashas-gym-convex/id6759359272",
  /** The web app, served from the same domain. */
  webAppUrl: "https://sgym.fyi/app/",
  /** The web app with sample data and no sign-in. */
  webDemoUrl: "https://sgym.fyi/app/?demo",
  /** MCP server address for Claude, Cursor, Gemini and other MCP clients (convex/MCP.md). */
  mcpUrl: `${import.meta.env.VITE_CONVEX_URL.replace(/\.convex\.cloud\/?$/, ".convex.site").replace(/\/$/, "")}/mcp`,
  /** Google Play listing — set when available. */
  playStoreUrl: "#",
  /** Feature cards (home page). */
  featureSectionTitle: "Everything between sets",
  benefitCards: [
    {
      title: "Progressive overload",
      description:
        "Suggested values, beat your PR, and track progress on reps and weight.",
      variant: "bolt" satisfies BenefitIcon,
    },
    {
      title: "Compete with friends",
      description:
        "See what your friends are up to in the app and stay motivated together.",
      variant: "friends" satisfies BenefitIcon,
    },
    {
      title: "Track your rest",
      description:
        "Use a customizable built-in timer to optimize recovery between sets.",
      variant: "timer" satisfies BenefitIcon,
    },
  ],
  /** Alt text for the Apple-framed composite of current native app screens. */
  screenshotsAlt: "Four current Sasha's Gym app screens in Apple iPhone 17 Pro Max frames: home, exercise library, live set logging, and exercise progress.",
};
