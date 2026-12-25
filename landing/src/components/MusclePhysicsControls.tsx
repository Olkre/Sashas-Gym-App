import type { MusclePhysicsConfig } from "./musclePhysicsConfig";
import { MUSCLE_PHYSICS_SLIDER_GROUPS } from "./musclePhysicsConfig";

type MusclePhysicsControlsProps = {
  value: MusclePhysicsConfig;
  onChange: (value: MusclePhysicsConfig) => void;
  onReset: () => void;
};

export default function MusclePhysicsControls({
  value,
  onChange,
  onReset,
}: MusclePhysicsControlsProps) {
  return (
    <aside className="w-[min(100%,11.5rem)] shrink-0 rounded-2xl border border-[#111]/8 bg-white/80 p-3 shadow-[0_8px_28px_rgba(17,17,17,0.06)] backdrop-blur-sm">
      <p className="mb-3 text-[0.68rem] font-semibold uppercase tracking-[0.08em] text-[#111]/55">
        Physics
      </p>
      <label className="mb-4 flex cursor-pointer items-center justify-between gap-3 rounded-xl border border-[#111]/8 bg-[#111]/[0.03] px-3 py-2 text-[0.72rem] font-medium text-[#111]/75">
        <span>Collision</span>
        <span className="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full bg-[#111]/15 transition-colors duration-150 has-[:checked]:bg-[#111]">
          <input
            type="checkbox"
            checked={value.collisionEnabled}
            onChange={(event) =>
              onChange({
                ...value,
                collisionEnabled: event.target.checked,
              })
            }
            className="peer sr-only"
          />
          <span className="pointer-events-none absolute left-0.5 size-4 rounded-full bg-white shadow-sm transition-transform duration-150 peer-checked:translate-x-4" />
        </span>
      </label>
      <div className="flex flex-col gap-4">
        {MUSCLE_PHYSICS_SLIDER_GROUPS.map((group) => (
          <div key={group.title} className="flex flex-col gap-3">
            <p className="text-[0.62rem] font-semibold uppercase tracking-[0.07em] text-[#111]/40">
              {group.title}
            </p>
            {group.sliders.map((slider) => (
              <label
                key={slider.key}
                className="flex flex-col gap-1 text-[0.72rem] leading-tight text-[#111]/75"
              >
                <span className="flex items-center justify-between gap-2">
                  <span>{slider.label}</span>
                  <span className="tabular-nums text-[#111]/45">
                    {value[slider.key].toFixed(slider.step < 1 ? 2 : 0)}
                  </span>
                </span>
                <input
                  type="range"
                  min={slider.min}
                  max={slider.max}
                  step={slider.step}
                  value={value[slider.key]}
                  onChange={(event) =>
                    onChange({
                      ...value,
                      [slider.key]: Number(event.target.value),
                    })
                  }
                  className="h-1.5 w-full cursor-ew-resize appearance-none rounded-full bg-[#111]/10 accent-[#111]"
                />
              </label>
            ))}
          </div>
        ))}
      </div>
      <button
        type="button"
        onClick={onReset}
        className="mt-4 w-full rounded-xl border border-[#111]/10 bg-[#111]/[0.04] px-3 py-2 text-[0.72rem] font-medium text-[#111]/70 transition-colors duration-150 hover:bg-[#111]/[0.08] hover:text-[#111] active:scale-[0.98]"
      >
        Reset defaults
      </button>
    </aside>
  );
}
