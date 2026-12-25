// Demo mode stands in this module for "@convex-dev/auth/server" when the
// backend's own functions run in the browser (see vite.config.ts).
import { defineTable } from 'convex/server'
import { v } from 'convex/values'

export const authTables = {
  users: defineTable({
    name: v.optional(v.string()),
    image: v.optional(v.string()),
    email: v.optional(v.string()),
    emailVerificationTime: v.optional(v.number()),
    phone: v.optional(v.string()),
    phoneVerificationTime: v.optional(v.number()),
    isAnonymous: v.optional(v.boolean()),
  }).index('email', ['email']).index('phone', ['phone']),
}

export async function getAuthUserId(ctx: { auth: { getUserIdentity(): Promise<{ subject: string } | null> } }) {
  const identity = await ctx.auth.getUserIdentity()
  return identity ? identity.subject.split('|')[0] : null
}

export async function getAuthSessionId(ctx: { auth: { getUserIdentity(): Promise<{ subject: string } | null> } }) {
  const identity = await ctx.auth.getUserIdentity()
  return identity ? identity.subject.split('|')[1] ?? null : null
}
