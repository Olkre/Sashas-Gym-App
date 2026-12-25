import { convexAuth, createAccount, getAuthUserId } from "@convex-dev/auth/server";
import { ConvexCredentials } from "@convex-dev/auth/providers/ConvexCredentials";
import { Password } from "@convex-dev/auth/providers/Password";
import { Scrypt } from "lucia";

import Apple from "@auth/core/providers/apple";
import Google from "@auth/core/providers/google";
import type { DataModel, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { verifyGoogleIdToken } from "./googleIdToken";
import { convexAuthLifetimes } from "./authLifetimes";

const scrypt = new Scrypt();

function normalizeOptionalString(value: unknown): string | undefined {
  if (typeof value !== "string") {
    return undefined;
  }
  const normalized = value.trim();
  return normalized.length > 0 ? normalized : undefined;
}

function normalizeEmailAddress(value: unknown): string | undefined {
  const normalized = normalizeOptionalString(value);
  return normalized ? normalized.toLowerCase() : undefined;
}

function decodeBase64(base64: string): Uint8Array {
  if (typeof atob === "function") {
    const binary = atob(base64);
    const bytes = new Uint8Array(binary.length);
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index);
    }
    return bytes;
  }

  const maybeBuffer = (globalThis as { Buffer?: { from: (input: string, encoding: string) => Uint8Array } }).Buffer;
  if (maybeBuffer) {
    return Uint8Array.from(maybeBuffer.from(base64, "base64"));
  }

  throw new Error("Base64 decoding is not available in this runtime");
}

function constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let result = 0;
  for (let index = 0; index < a.length; index += 1) {
    result |= a[index] ^ b[index];
  }
  return result === 0;
}

async function verifyDjangoPbkdf2Sha256(
  password: string,
  encodedHash: string,
): Promise<boolean> {
  const [algorithm, iterationsRaw, salt, digestBase64] = encodedHash.split("$");
  if (algorithm !== "pbkdf2_sha256") {
    return false;
  }

  const iterations = Number(iterationsRaw);
  if (!Number.isInteger(iterations) || iterations <= 0 || !salt || !digestBase64) {
    return false;
  }

  try {
    const expected = decodeBase64(digestBase64);
    const keyMaterial = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(password),
      { name: "PBKDF2" },
      false,
      ["deriveBits"],
    );
    const derivedBits = await crypto.subtle.deriveBits(
      {
        name: "PBKDF2",
        hash: "SHA-256",
        salt: new TextEncoder().encode(salt),
        iterations,
      },
      keyMaterial,
      expected.length * 8,
    );
    return constantTimeEqual(new Uint8Array(derivedBits), expected);
  } catch {
    return false;
  }
}

async function mergeSessionsAndGoalsIntoUser(
  ctx: MutationCtx,
  sourceUserId: Id<"users">,
  targetUserId: Id<"users">,
) {
  if (sourceUserId === targetUserId) {
    return;
  }

  const now = Date.now();

  const sourceSessions = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_started_at", (q) => q.eq("userId", sourceUserId))
    .collect();
  for (const session of sourceSessions) {
    await ctx.db.patch(session._id, {
      userId: targetUserId,
      updatedAt: Math.max(session.updatedAt, now),
    });
  }

  const sourceGoals = await ctx.db
    .query("userGoals")
    .withIndex("by_user", (q) => q.eq("userId", sourceUserId))
    .collect();
  for (const sourceGoal of sourceGoals) {
    const sameScopeTargetGoals = await ctx.db
      .query("userGoals")
      .withIndex("by_user_goal_scope", (q) =>
        q
          .eq("userId", targetUserId)
          .eq("goalType", sourceGoal.goalType)
          .eq("categoryId", sourceGoal.categoryId)
          .eq("exerciseId", sourceGoal.exerciseId),
      )
      .collect();

    const sameStateTargetGoal = sameScopeTargetGoals.find(
      (targetGoal) => targetGoal.isActive === sourceGoal.isActive,
    );
    if (!sameStateTargetGoal) {
      await ctx.db.patch(sourceGoal._id, {
        userId: targetUserId,
        updatedAt: Math.max(sourceGoal.updatedAt, now),
      });
      continue;
    }

    if (sourceGoal.updatedAt > sameStateTargetGoal.updatedAt) {
      await ctx.db.patch(sameStateTargetGoal._id, {
        targetValue: sourceGoal.targetValue,
        isActive: sourceGoal.isActive,
        updatedAt: Math.max(sourceGoal.updatedAt, now),
      });
    }

    await ctx.db.delete(sourceGoal._id);
  }

  const sourceLegacyGoals = await ctx.db
    .query("userMuscleGoalsLegacy")
    .withIndex("by_user", (q) => q.eq("userId", sourceUserId))
    .collect();
  for (const sourceLegacyGoal of sourceLegacyGoals) {
    const targetLegacyGoal = await ctx.db
      .query("userMuscleGoalsLegacy")
      .withIndex("by_user_category", (q) =>
        q.eq("userId", targetUserId).eq("categoryId", sourceLegacyGoal.categoryId),
      )
      .first();

    if (!targetLegacyGoal) {
      await ctx.db.patch(sourceLegacyGoal._id, {
        userId: targetUserId,
        updatedAt: Math.max(sourceLegacyGoal.updatedAt, now),
      });
      continue;
    }

    if (sourceLegacyGoal.updatedAt > targetLegacyGoal.updatedAt) {
      await ctx.db.patch(targetLegacyGoal._id, {
        goalSetsPerWeek: sourceLegacyGoal.goalSetsPerWeek,
        updatedAt: Math.max(sourceLegacyGoal.updatedAt, now),
      });
    }

    await ctx.db.delete(sourceLegacyGoal._id);
  }
}

export const { auth, signIn, signOut, store, isAuthenticated } = convexAuth({
  ...convexAuthLifetimes,
  callbacks: {
    async createOrUpdateUser(ctx, args) {
      const mutationCtx = ctx as MutationCtx;
      const signedInUserId = await getAuthUserId(mutationCtx);
      const normalizedEmail = normalizeEmailAddress(args.profile.email);
      const normalizedName = normalizeOptionalString(args.profile.name);
      const normalizedImage = normalizeOptionalString(args.profile.image);

      const canLinkByEmail =
        normalizedEmail !== undefined &&
        (
          args.profile.emailVerified === true ||
          args.provider.type === "email" ||
          (
            (args.provider.type === "oauth" || args.provider.type === "oidc") &&
            args.provider.allowDangerousEmailAccountLinking !== false
          )
        );

      const usersWithSameEmail =
        canLinkByEmail && normalizedEmail
          ? await mutationCtx.db
              .query("users")
              .withIndex("email", (q) => q.eq("email", normalizedEmail))
              .collect()
          : [];

      let userId = args.existingUserId;
      if (signedInUserId && userId && userId !== signedInUserId) {
        throw new Error(
          "This sign-in option is already linked to a different account.",
        );
      }
      if (signedInUserId) {
        userId = signedInUserId;
      } else if (!userId) {
        userId = usersWithSameEmail[0]?._id ?? null;
      }

      const userPatch = {
        ...(normalizedName ? { name: normalizedName } : {}),
        ...(normalizedImage ? { image: normalizedImage } : {}),
        ...(normalizedEmail ? { email: normalizedEmail } : {}),
        ...(canLinkByEmail ? { emailVerificationTime: Date.now() } : {}),
      };

      if (userId) {
        if (Object.keys(userPatch).length > 0) {
          await mutationCtx.db.patch(userId, userPatch);
        }
      } else {
        userId = await mutationCtx.db.insert("users", userPatch);
        await mutationCtx.db.insert("coachMemories", {
          userId, revision: 0, entries: [], trainingSetupPending: true,
        });
      }

      if (canLinkByEmail && normalizedEmail && !signedInUserId) {
        const duplicateUserIds = usersWithSameEmail
          .map((user) => user._id)
          .filter((candidateUserId) => candidateUserId !== userId);

        for (const duplicateUserId of duplicateUserIds) {
          await mergeSessionsAndGoalsIntoUser(
            mutationCtx,
            duplicateUserId,
            userId,
          );

          const linkedAccounts = await mutationCtx.db
            .query("authAccounts")
            .withIndex("userIdAndProvider", (q) => q.eq("userId", duplicateUserId))
            .collect();

          for (const account of linkedAccounts) {
            await mutationCtx.db.patch(account._id, { userId });
          }
        }
      }

      return userId;
    },
    async redirect({ redirectTo }) {
      const siteUrl = process.env.SITE_URL?.replace(/\/$/, "");
      const appSchemes = ["expogymconvexapp://", "sgymapp://"];

      if (redirectTo.startsWith("?") || redirectTo.startsWith("/")) {
        if (!siteUrl) {
          throw new Error("SITE_URL must be set for relative redirects");
        }
        return `${siteUrl}${redirectTo}`;
      }

      if (appSchemes.some((appScheme) => redirectTo.startsWith(appScheme))) {
        return redirectTo;
      }

      // The app and MCP connection page can live on separate trusted origins.
      // Keep the existing SITE_URL for MCP and relative/mobile auth flows.
      const webSiteUrl = process.env.WEB_SITE_URL?.replace(/\/$/, "");
      for (const trustedUrl of [siteUrl, webSiteUrl]) {
        if (trustedUrl && redirectTo.startsWith(trustedUrl)) {
          const nextChar = redirectTo[trustedUrl.length];
          if (nextChar === undefined || nextChar === "/" || nextChar === "?") {
            return redirectTo;
          }
        }
      }

      throw new Error(
        `Invalid \`redirectTo\` ${redirectTo} for configured SITE_URL: ${siteUrl ?? "(missing)"}`
      );
    },
  },
  providers: [
    Apple({
      profile: (appleInfo) => {
        const firstName = normalizeOptionalString(appleInfo.user?.name?.firstName);
        const lastName = normalizeOptionalString(appleInfo.user?.name?.lastName);
        const fullName = [firstName, lastName].filter(Boolean).join(" ").trim();
        const email = normalizeEmailAddress(appleInfo.email);

        return {
          id: appleInfo.sub,
          ...(fullName ? { name: fullName } : {}),
          ...(email ? { email, emailVerified: true } : {}),
        };
      },
    }),
    Google({
      profile: (googleInfo) => {
        const email = normalizeEmailAddress(googleInfo.email);
        const name = normalizeOptionalString(googleInfo.name);
        const image = normalizeOptionalString(googleInfo.picture);

        return {
          id: googleInfo.sub,
          ...(name ? { name } : {}),
          ...(email ? { email } : {}),
          ...(typeof googleInfo.email_verified === "boolean"
            ? { emailVerified: googleInfo.email_verified }
            : email
              ? { emailVerified: true }
              : {}),
          ...(image ? { image } : {}),
        };
      },
    }),
    // Android "Sign in with Google" (Credential Manager) sends a Google ID
    // token instead of using the redirect flow. The account is stored under the
    // "google" provider so it matches Google sign-ins from web and iOS.
    ConvexCredentials<DataModel>({
      id: "google-id-token",
      authorize: async (credentials, ctx) => {
        const idToken = credentials.idToken;
        if (typeof idToken !== "string" || idToken.length === 0) {
          throw new Error("Missing Google ID token");
        }
        const claims = await verifyGoogleIdToken(idToken);
        const email = normalizeEmailAddress(claims.email);
        const name = normalizeOptionalString(claims.name);
        const image = normalizeOptionalString(claims.picture);
        const { user } = await createAccount(ctx, {
          provider: "google",
          account: { id: claims.sub },
          profile: {
            ...(name ? { name } : {}),
            ...(email ? { email, emailVerified: claims.emailVerified } : {}),
            ...(image ? { image } : {}),
          },
          shouldLinkViaEmail: claims.emailVerified,
        });
        return { userId: user._id };
      },
    }),
    Password({
      validatePasswordRequirements(password) {
        if (password.length < 1) {
          throw new Error("Password must not be empty");
        }
      },
      crypto: {
        async hashSecret(password: string) {
          return await scrypt.hash(password);
        },
        async verifySecret(password: string, hash: string) {
          if (hash.startsWith("pbkdf2_sha256$")) {
            return await verifyDjangoPbkdf2Sha256(password, hash);
          }
          try {
            return await scrypt.verify(hash, password);
          } catch {
            return false;
          }
        },
      },
      profile(params: Record<string, unknown>) {
        const rawEmail = params.email;
        const rawDisplayName = params.displayName ?? params.name;

        const email =
          typeof rawEmail === "string" ? rawEmail.trim().toLowerCase() : "";
        const normalizedDisplayName =
          typeof rawDisplayName === "string" ? rawDisplayName.trim() : "";

        if (!email) {
          throw new Error("Email is required");
        }

        const fallbackName = email.split("@")[0] || "User";
        const displayName = normalizedDisplayName || fallbackName;

        return {
          email,
          name: displayName,
        };
      },
    }),
  ],
});
