/* eslint-disable */
/**
 * Generated `api` utility.
 *
 * THIS CODE IS AUTOMATICALLY GENERATED.
 *
 * To regenerate, run `npx convex dev`.
 * @module
 */

import type * as activeWorkout from "../activeWorkout.js";
import type * as agentLab from "../agentLab.js";
import type * as agentLabConfig from "../agentLabConfig.js";
import type * as agentLabPi from "../agentLabPi.js";
import type * as agentLabPolicy from "../agentLabPolicy.js";
import type * as agentLabProgress from "../agentLabProgress.js";
import type * as aiObservability from "../aiObservability.js";
import type * as aiUsage from "../aiUsage.js";
import type * as appVersions from "../appVersions.js";
import type * as auth from "../auth.js";
import type * as authAdmin from "../authAdmin.js";
import type * as authLifetimes from "../authLifetimes.js";
import type * as badges from "../badges.js";
import type * as bodymapApp from "../bodymapApp.js";
import type * as bodymapBrowserBundle from "../bodymapBrowserBundle.js";
import type * as bodymapConfig from "../bodymapConfig.js";
import type * as bodymapData from "../bodymapData.js";
import type * as bodymapModel from "../bodymapModel.js";
import type * as bodymapPaths from "../bodymapPaths.js";
import type * as bodymapUi from "../bodymapUi.js";
import type * as coach from "../coach.js";
import type * as coachAppSettings from "../coachAppSettings.js";
import type * as coachContext from "../coachContext.js";
import type * as coachHttp from "../coachHttp.js";
import type * as coachInstructions from "../coachInstructions.js";
import type * as coachMemory from "../coachMemory.js";
import type * as coachMemorySchema from "../coachMemorySchema.js";
import type * as coachModels from "../coachModels.js";
import type * as coachPersistence from "../coachPersistence.js";
import type * as coachProgressChart from "../coachProgressChart.js";
import type * as coachRunPersistence from "../coachRunPersistence.js";
import type * as coachTimeZone from "../coachTimeZone.js";
import type * as coachTools from "../coachTools.js";
import type * as communityFeed from "../communityFeed.js";
import type * as crons from "../crons.js";
import type * as dashboard from "../dashboard.js";
import type * as dashboardHttp from "../dashboardHttp.js";
import type * as djangoMigration from "../djangoMigration.js";
import type * as exerciseDescriptions from "../exerciseDescriptions.js";
import type * as exerciseDraftSuggestions from "../exerciseDraftSuggestions.js";
import type * as exerciseEstimation from "../exerciseEstimation.js";
import type * as exerciseIconGeneration from "../exerciseIconGeneration.js";
import type * as exerciseIconMigration from "../exerciseIconMigration.js";
import type * as exerciseIcons from "../exerciseIcons.js";
import type * as exerciseTranslationsUk from "../exerciseTranslationsUk.js";
import type * as exercises from "../exercises.js";
import type * as favicon from "../favicon.js";
import type * as formReview from "../formReview.js";
import type * as goals from "../goals.js";
import type * as googleIdToken from "../googleIdToken.js";
import type * as guest from "../guest.js";
import type * as home from "../home.js";
import type * as http from "../http.js";
import type * as lib_exerciseDescription from "../lib/exerciseDescription.js";
import type * as lib_exerciseIconMask from "../lib/exerciseIconMask.js";
import type * as lib_exerciseIconReferences from "../lib/exerciseIconReferences.js";
import type * as lib_muscleActivationScale from "../lib/muscleActivationScale.js";
import type * as mcp from "../mcp.js";
import type * as mcpCatalog from "../mcpCatalog.js";
import type * as mcpConnectPage from "../mcpConnectPage.js";
import type * as mcpUsage from "../mcpUsage.js";
import type * as muscleOverview from "../muscleOverview.js";
import type * as muscleOverviewLoad from "../muscleOverviewLoad.js";
import type * as neckMuscleMigration from "../neckMuscleMigration.js";
import type * as nextExerciseRanking from "../nextExerciseRanking.js";
import type * as ownerAccess from "../ownerAccess.js";
import type * as planRevision from "../planRevision.js";
import type * as plannedWorkouts from "../plannedWorkouts.js";
import type * as profilePrivacy from "../profilePrivacy.js";
import type * as sessionCoach from "../sessionCoach.js";
import type * as sessionDetails from "../sessionDetails.js";
import type * as sessionInvites from "../sessionInvites.js";
import type * as sessionPlanner from "../sessionPlanner.js";
import type * as sessions from "../sessions.js";
import type * as sharedCoach from "../sharedCoach.js";
import type * as sharedCoachSchema from "../sharedCoachSchema.js";
import type * as sharedCoachWorker from "../sharedCoachWorker.js";
import type * as streak from "../streak.js";
import type * as thousandClub from "../thousandClub.js";
import type * as users from "../users.js";
import type * as workoutImport from "../workoutImport.js";
import type * as workoutReactionSchema from "../workoutReactionSchema.js";
import type * as workoutSnapshotMerge from "../workoutSnapshotMerge.js";
import type * as workoutToolValidators from "../workoutToolValidators.js";

import type {
  ApiFromModules,
  FilterApi,
  FunctionReference,
} from "convex/server";

declare const fullApi: ApiFromModules<{
  activeWorkout: typeof activeWorkout;
  agentLab: typeof agentLab;
  agentLabConfig: typeof agentLabConfig;
  agentLabPi: typeof agentLabPi;
  agentLabPolicy: typeof agentLabPolicy;
  agentLabProgress: typeof agentLabProgress;
  aiObservability: typeof aiObservability;
  aiUsage: typeof aiUsage;
  appVersions: typeof appVersions;
  auth: typeof auth;
  authAdmin: typeof authAdmin;
  authLifetimes: typeof authLifetimes;
  badges: typeof badges;
  bodymapApp: typeof bodymapApp;
  bodymapBrowserBundle: typeof bodymapBrowserBundle;
  bodymapConfig: typeof bodymapConfig;
  bodymapData: typeof bodymapData;
  bodymapModel: typeof bodymapModel;
  bodymapPaths: typeof bodymapPaths;
  bodymapUi: typeof bodymapUi;
  coach: typeof coach;
  coachAppSettings: typeof coachAppSettings;
  coachContext: typeof coachContext;
  coachHttp: typeof coachHttp;
  coachInstructions: typeof coachInstructions;
  coachMemory: typeof coachMemory;
  coachMemorySchema: typeof coachMemorySchema;
  coachModels: typeof coachModels;
  coachPersistence: typeof coachPersistence;
  coachProgressChart: typeof coachProgressChart;
  coachRunPersistence: typeof coachRunPersistence;
  coachTimeZone: typeof coachTimeZone;
  coachTools: typeof coachTools;
  communityFeed: typeof communityFeed;
  crons: typeof crons;
  dashboard: typeof dashboard;
  dashboardHttp: typeof dashboardHttp;
  djangoMigration: typeof djangoMigration;
  exerciseDescriptions: typeof exerciseDescriptions;
  exerciseDraftSuggestions: typeof exerciseDraftSuggestions;
  exerciseEstimation: typeof exerciseEstimation;
  exerciseIconGeneration: typeof exerciseIconGeneration;
  exerciseIconMigration: typeof exerciseIconMigration;
  exerciseIcons: typeof exerciseIcons;
  exerciseTranslationsUk: typeof exerciseTranslationsUk;
  exercises: typeof exercises;
  favicon: typeof favicon;
  formReview: typeof formReview;
  goals: typeof goals;
  googleIdToken: typeof googleIdToken;
  guest: typeof guest;
  home: typeof home;
  http: typeof http;
  "lib/exerciseDescription": typeof lib_exerciseDescription;
  "lib/exerciseIconMask": typeof lib_exerciseIconMask;
  "lib/exerciseIconReferences": typeof lib_exerciseIconReferences;
  "lib/muscleActivationScale": typeof lib_muscleActivationScale;
  mcp: typeof mcp;
  mcpCatalog: typeof mcpCatalog;
  mcpConnectPage: typeof mcpConnectPage;
  mcpUsage: typeof mcpUsage;
  muscleOverview: typeof muscleOverview;
  muscleOverviewLoad: typeof muscleOverviewLoad;
  neckMuscleMigration: typeof neckMuscleMigration;
  nextExerciseRanking: typeof nextExerciseRanking;
  ownerAccess: typeof ownerAccess;
  planRevision: typeof planRevision;
  plannedWorkouts: typeof plannedWorkouts;
  profilePrivacy: typeof profilePrivacy;
  sessionCoach: typeof sessionCoach;
  sessionDetails: typeof sessionDetails;
  sessionInvites: typeof sessionInvites;
  sessionPlanner: typeof sessionPlanner;
  sessions: typeof sessions;
  sharedCoach: typeof sharedCoach;
  sharedCoachSchema: typeof sharedCoachSchema;
  sharedCoachWorker: typeof sharedCoachWorker;
  streak: typeof streak;
  thousandClub: typeof thousandClub;
  users: typeof users;
  workoutImport: typeof workoutImport;
  workoutReactionSchema: typeof workoutReactionSchema;
  workoutSnapshotMerge: typeof workoutSnapshotMerge;
  workoutToolValidators: typeof workoutToolValidators;
}>;

/**
 * A utility for referencing Convex functions in your app's public API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = api.myModule.myFunction;
 * ```
 */
export declare const api: FilterApi<
  typeof fullApi,
  FunctionReference<any, "public">
>;

/**
 * A utility for referencing Convex functions in your app's internal API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = internal.myModule.myFunction;
 * ```
 */
export declare const internal: FilterApi<
  typeof fullApi,
  FunctionReference<any, "internal">
>;

export declare const components: {
  mcpGateway: import("convex-mcp-gateway/_generated/component.js").ComponentApi<"mcpGateway">;
  agent: import("@convex-dev/agent/_generated/component.js").ComponentApi<"agent">;
};
