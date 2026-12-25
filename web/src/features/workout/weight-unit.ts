/** Workout metrics cross the Convex boundary in pounds. */
export type WeightUnit = 'lb' | 'kg'
export const KG_PER_LB = 0.45359237
export const displayWeight = (pounds: number, unit: WeightUnit) => unit === 'kg' ? pounds * KG_PER_LB : pounds
export const poundsFromDisplay = (value: number, unit: WeightUnit) => unit === 'kg' ? value / KG_PER_LB : value
export const weightText = (value: number) => String(Math.round((value + Number.EPSILON) * 100) / 100)
