import BodySvg from "./bodymap";

export type MuscleMapMaleBodySvgProps = {
  progress: number;
  width: number;
  height: number;
  defaultColor: string;
  getMuscleProps: (muscleId: number) => Record<string, any>;
};

export default function MuscleMapMaleBodySvg(props: MuscleMapMaleBodySvgProps) {
  return <BodySvg {...props} layout="muscle-map" />;
}
