export type MuscleTransform = {
  x: number;
  y: number;
  rotate: number;
};

export const ZERO_MUSCLE_TRANSFORM: MuscleTransform = { x: 0, y: 0, rotate: 0 };

export const formatMuscleTransform = (
  transform: MuscleTransform,
  pulseScale = 1,
) => {
  const { x, y, rotate } = transform;
  const scaleSuffix =
    pulseScale === 1 ? "" : ` scale(${pulseScale.toFixed(4)})`;

  if (!x && !y && !rotate && pulseScale === 1) return "";

  return `translate(${x.toFixed(2)}px, ${y.toFixed(2)}px) rotate(${rotate.toFixed(2)}deg)${scaleSuffix}`;
};
