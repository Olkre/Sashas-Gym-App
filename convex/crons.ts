import { cronJobs } from "convex/server";
import { internal } from "./_generated/api";

const crons = cronJobs();

crons.interval(
  "auto-end stale sessions (started > 5h ago)",
  { minutes: 30 },
  internal.home.autoEndStaleSessions,
);

crons.interval(
  "refresh leaderboard cache",
  { minutes: 30 },
  internal.home.refreshLeaderboardCache,
);

crons.interval(
  "refresh 1000 club rankings",
  { hours: 1 },
  internal.thousandClub.refreshRankings,
  {},
);

crons.interval(
  "refresh exercise popularity for coach suggestions",
  { hours: 24 },
  internal.sessionCoach.refreshExercisePopularity,
);

crons.interval(
  "prune MCP gateway sessions and audit log",
  { hours: 24 },
  internal.mcp.pruneMcpState,
);

export default crons;
