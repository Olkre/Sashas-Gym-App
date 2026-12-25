export type MusclePhysicsConfig = {
  springStiffness: number;
  anchorStiffness: number;
  dragFollow: number;
  dragDirectPull: number;
  dragReachPull: number;
  dragAnchorLoosen: number;
  mass: number;
  damping: number;
  releaseDamping: number;
  maxStretch: number;
  maxRotate: number;
  collisionEnabled: boolean;
  collisionPadding: number;
  collisionRadiusScale: number;
  collisionIterations: number;
  headMaxStretch: number;
  headBodyPull: number;
  headBodyReach: number;
  headAnchorLoosen: number;
};

export const DEFAULT_MUSCLE_PHYSICS_CONFIG: MusclePhysicsConfig = {
  springStiffness: 0.1,
  anchorStiffness: 0.062,
  dragFollow: 1,
  dragDirectPull: 0.32,
  dragReachPull: 0.11,
  dragAnchorLoosen: 0.32,
  mass: 2.4,
  damping: 0.86,
  releaseDamping: 0.935,
  maxStretch: 52,
  maxRotate: 22,
  collisionEnabled: true,
  collisionPadding: 5,
  collisionRadiusScale: 0.9,
  collisionIterations: 5,
  headMaxStretch: 115,
  headBodyPull: 0.4,
  headBodyReach: 0.2,
  headAnchorLoosen: 0.16,
};

export type MusclePhysicsSlider = {
  key: {
    [Key in keyof MusclePhysicsConfig]: MusclePhysicsConfig[Key] extends number
      ? Key
      : never;
  }[keyof MusclePhysicsConfig];
  label: string;
  min: number;
  max: number;
  step: number;
};

export const MUSCLE_PHYSICS_SLIDER_GROUPS: Array<{
  title: string;
  sliders: MusclePhysicsSlider[];
}> = [
  {
    title: "General",
    sliders: [
      { key: "springStiffness", label: "Neighbor spring", min: 0, max: 0.5, step: 0.005 },
      { key: "anchorStiffness", label: "Return spring", min: 0, max: 0.28, step: 0.005 },
      { key: "dragFollow", label: "Drag follow", min: 0.55, max: 1, step: 0.01 },
      { key: "dragDirectPull", label: "Drag neighbor pull", min: 0.05, max: 0.65, step: 0.01 },
      { key: "dragReachPull", label: "Drag body reach", min: 0, max: 0.35, step: 0.005 },
      { key: "dragAnchorLoosen", label: "Drag anchor loosen", min: 0.1, max: 1, step: 0.01 },
      { key: "mass", label: "Body mass", min: 0.8, max: 6, step: 0.1 },
      { key: "damping", label: "Damping", min: 0.45, max: 0.99, step: 0.005 },
      { key: "releaseDamping", label: "Release damping", min: 0.75, max: 0.995, step: 0.005 },
      { key: "maxStretch", label: "Max stretch", min: 8, max: 180, step: 1 },
      { key: "maxRotate", label: "Max rotate", min: 0, max: 55, step: 1 },
      { key: "collisionPadding", label: "Collision gap", min: 0, max: 24, step: 1 },
      { key: "collisionRadiusScale", label: "Collision size", min: 0.6, max: 1.15, step: 0.01 },
      { key: "collisionIterations", label: "Collision passes", min: 1, max: 10, step: 1 },
    ],
  },
  {
    title: "Head drag",
    sliders: [
      { key: "headMaxStretch", label: "Head travel", min: 40, max: 220, step: 2 },
      { key: "headBodyPull", label: "Body follow (near)", min: 0.08, max: 0.75, step: 0.01 },
      { key: "headBodyReach", label: "Body follow (far)", min: 0, max: 0.45, step: 0.005 },
      { key: "headAnchorLoosen", label: "Body looseness", min: 0.05, max: 0.6, step: 0.01 },
    ],
  },
];

/** @deprecated Use MUSCLE_PHYSICS_SLIDER_GROUPS */
export const MUSCLE_PHYSICS_SLIDERS = MUSCLE_PHYSICS_SLIDER_GROUPS.flatMap(
  (group) => group.sliders,
);

export const MUSCLE_PHYSICS_STORAGE_KEY = "male-body-physics-config";

export const normalizeMusclePhysicsConfig = (
  config: Partial<MusclePhysicsConfig>,
): MusclePhysicsConfig => ({
  ...DEFAULT_MUSCLE_PHYSICS_CONFIG,
  ...config,
});

export const loadMusclePhysicsConfigFromStorage = (): MusclePhysicsConfig => {
  if (typeof window === "undefined") {
    return DEFAULT_MUSCLE_PHYSICS_CONFIG;
  }

  try {
    const raw = window.localStorage.getItem(MUSCLE_PHYSICS_STORAGE_KEY);
    if (!raw) return DEFAULT_MUSCLE_PHYSICS_CONFIG;

    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object") {
      return DEFAULT_MUSCLE_PHYSICS_CONFIG;
    }

    return normalizeMusclePhysicsConfig(parsed as Partial<MusclePhysicsConfig>);
  } catch {
    return DEFAULT_MUSCLE_PHYSICS_CONFIG;
  }
};

export const saveMusclePhysicsConfigToStorage = (
  config: MusclePhysicsConfig,
) => {
  if (typeof window === "undefined") return;

  try {
    window.localStorage.setItem(
      MUSCLE_PHYSICS_STORAGE_KEY,
      JSON.stringify(config),
    );
  } catch {
    // Ignore quota errors and private browsing restrictions.
  }
};
