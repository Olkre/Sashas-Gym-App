import type {
  BodymapConfiguration,
  BodymapOptions,
  muscleDefinitions,
  muscleColor,
} from "./bodymapModel";
import { bodymapForDisplay } from "./bodymapModel";
import type { bodymapSvgPaths } from "./bodymapPaths";

/** Bundled into the resource by scripts/build-bodymap-app.mjs. */
export function bodymapApp(
  initial: BodymapConfiguration | null,
  anatomy: typeof bodymapSvgPaths,
  definitions: typeof muscleDefinitions,
  color: typeof muscleColor,
) {
  const root = document.getElementById("maps")!;
  const status = document.getElementById("status")!;
  let config = initial;
  let ready = false;
  let capabilities: Record<string, unknown> = {};
  const hostOrigin = "*";
  let nextId = 1;
  const pending = new Map<
    number,
    {
      resolve: (value: any) => void;
      reject: (error: Error) => void;
      timer: ReturnType<typeof setTimeout>;
    }
  >();
  const selections = new Map<number, Set<string>>();
  const hoverPaths = new WeakMap<SVGPathElement, DOMPoint[]>();
  const hoveredMuscles = new WeakMap<SVGSVGElement, SVGGElement>();
  const request = (method: string, params: unknown) =>
    new Promise<any>((resolve, reject) => {
      const id = nextId++;
      const timer = setTimeout(() => {
        pending.delete(id);
        reject(new Error("Host did not respond."));
      }, 10000);
      pending.set(id, { resolve, reject, timer });
      window.parent.postMessage(
        { jsonrpc: "2.0", id, method, params },
        hostOrigin,
      );
    });
  const notify = (method: string, params: unknown) => {
    if (ready)
      window.parent.postMessage({ jsonrpc: "2.0", method, params }, hostOrigin);
  };
  function resize() {
    notify("ui/notifications/size-changed", {
      height: document.body.scrollHeight,
    });
  }
  function element(tag: string, text?: string) {
    const el = document.createElement(tag);
    if (text !== undefined) el.textContent = text;
    return el;
  }
  function paintSelection() {
    root.querySelectorAll<SVGElement>("[data-muscle]").forEach((path) => {
      const selected = selections.get(Number(path.dataset.map));
      const active = path.dataset
        .regions!.split(",")
        .some((id) => selected?.has(id));
      path.classList.toggle("selected", !!active);
      path.closest("svg")?.toggleAttribute("data-selection", !!selected?.size);
      if (config?.options.interactive !== false)
        path.setAttribute("aria-pressed", String(!!active));
    });
  }
  function choose(index: number, id: string) {
    if (config?.options.interactive === false) return;
    document.dispatchEvent(
      new CustomEvent("sgym:muscle-click", {
        detail: { mapIndex: index, muscleId: id },
      }),
    );
    const selected = selections.get(index)!;
    if (selected.has(id)) selected.delete(id);
    else selected.add(id);
    if (config?.options.syncSelection)
      config.maps.forEach((_, i) => selections.set(i, new Set(selected)));
    paintSelection();
    const data = {
      type: "bodymap-selection",
      mapIndex: index,
      selectedMuscles: [...selected],
      maps: config!.maps.map((map, i) => ({
        title: map.title,
        selectedMuscles: [...(selections.get(i) ?? [])],
        data: map.data.filter((row) => selections.get(i)?.has(row.muscleId)),
      })),
    };
    document.dispatchEvent(
      new CustomEvent("sgym:selection-change", { detail: data }),
    );
    if (ready && capabilities.updateModelContext)
      request("ui/update-model-context", { structuredContent: data }).catch(
        () => {
          status.textContent =
            "Selection is visible here; the host could not receive it.";
        },
      );
  }
  function nearestMuscle(
    svg: SVGSVGElement,
    clientX: number,
    clientY: number,
  ): SVGGElement | undefined {
    const screen = svg.getScreenCTM();
    if (!screen) return;
    const scale = Math.max(Math.hypot(screen.a, screen.b), 0.001);
    const radius = 15 / scale;
    const cursor = svg.createSVGPoint();
    cursor.x = clientX;
    cursor.y = clientY;
    const point = cursor.matrixTransform(screen.inverse());
    const current = hoveredMuscles.get(svg);
    let nearest: SVGGElement | undefined;
    let nearestDistance = radius;
    let currentDistance = Infinity;

    for (const group of svg.querySelectorAll<SVGGElement>("g[data-muscle]")) {
      const bounds = group.getBBox();
      const outsideX = Math.max(
        bounds.x - point.x,
        0,
        point.x - bounds.x - bounds.width,
      );
      const outsideY = Math.max(
        bounds.y - point.y,
        0,
        point.y - bounds.y - bounds.height,
      );
      if (Math.hypot(outsideX, outsideY) > radius) continue;
      let distance = Infinity;
      for (const path of group.querySelectorAll<SVGPathElement>("path")) {
        if (path.isPointInFill(point)) {
          distance = 0;
          break;
        }
        let samples = hoverPaths.get(path);
        if (!samples) {
          const length = path.getTotalLength();
          const count = Math.max(2, Math.ceil(length / 2));
          samples = Array.from({ length: count + 1 }, (_, index) =>
            path.getPointAtLength((length * index) / count),
          );
          hoverPaths.set(path, samples);
        }
        for (let index = 1; index < samples.length; index++) {
          const a = samples[index - 1];
          const b = samples[index];
          const dx = b.x - a.x;
          const dy = b.y - a.y;
          const lengthSquared = dx * dx + dy * dy;
          const ratio = lengthSquared
            ? Math.max(
                0,
                Math.min(
                  1,
                  ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared,
                ),
              )
            : 0;
          distance = Math.min(
            distance,
            Math.hypot(
              point.x - (a.x + ratio * dx),
              point.y - (a.y + ratio * dy),
            ),
          );
        }
        if (distance === 0) break;
      }
      if (group === current) currentDistance = distance;
      if (distance < nearestDistance) {
        nearest = group;
        nearestDistance = distance;
      }
    }

    // A 2 px dead band prevents tiny pointer movements on a shared boundary
    // from rapidly swapping the highlight between neighboring muscles.
    if (
      current &&
      currentDistance <= radius &&
      nearestDistance >= currentDistance - 2
    )
      return current;
    return nearest;
  }
  function trackMuscleHover(svg: SVGSVGElement) {
    let pending: PointerEvent | undefined;
    let frame = 0;
    const setHovered = (group?: SVGGElement) => {
      if (hoveredMuscles.get(svg) === group) return;
      svg.querySelector("g.hovered")?.classList.remove("hovered");
      if (group) {
        group.classList.add("hovered");
        svg.setAttribute("data-hover", "");
        hoveredMuscles.set(svg, group);
      } else {
        svg.removeAttribute("data-hover");
        hoveredMuscles.delete(svg);
      }
    };
    svg.addEventListener("pointermove", (event) => {
      pending = event;
      if (frame) return;
      frame = requestAnimationFrame(() => {
        frame = 0;
        if (pending)
          setHovered(nearestMuscle(svg, pending.clientX, pending.clientY));
      });
    });
    svg.addEventListener("pointerleave", () => {
      pending = undefined;
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      setHovered();
    });
  }
  function render(next: BodymapConfiguration | null) {
    root.replaceChildren();
    selections.clear();
    if (!next) {
      config = null;
      status.textContent = "Waiting for body-map data from the tool…";
      return;
    }
    // Render one map only, preferring the standard male anatomy when a tool
    // result contains multiple maps. Female-only requests remain supported.
    const maps = [bodymapForDisplay(next.maps)!];
    config = { ...next, maps };
    status.textContent = "";
    const options: BodymapOptions = next.options ?? {};
    root.className = "single";
    maps.forEach((map, index) => {
      selections.set(index, new Set(options.selectedMuscles ?? []));
      const card = element("section");
      const variant = anatomy[map.gender];
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      const [x, y, w, h] = variant.contentViewBox.split(" ").map(Number);
      const view = options.view ?? "both";
      svg.setAttribute(
        "viewBox",
        view === "both"
          ? variant.contentViewBox
          : `${view === "back" ? x + w / 2 : x} ${y} ${w / 2} ${h}`,
      );
      svg.setAttribute("aria-label", `${map.title}, ${view} body map`);
      svg.setAttribute("role", "group");
      const appendPath = (
        d: string,
        fill: string,
        parent: SVGElement = svg,
      ) => {
        // Source SVG places front on the left and back on the right.
        const firstX = Number(/^M\s*([-\d.]+)/.exec(d)?.[1]);
        if (
          view !== "both" &&
          ((view === "front" && firstX >= x + w / 2) ||
            (view === "back" && firstX < x + w / 2))
        )
          return;
        const path = document.createElementNS(svg.namespaceURI, "path");
        path.setAttribute("d", d);
        path.setAttribute("fill", fill);
        parent.append(path);
      };
      variant.static.forEach((d) => appendPath(d, "#e8edf2"));
      Object.entries(variant.paths).forEach(([key, paths]) => {
        const i = Number(key) - 1;
        const [id, label] = definitions[i];
        // Female art combines upper/lower chest and anterior/lateral delts.
        // Render each path once and expose that limitation instead of duplicating geometry.
        const ids =
          map.gender === "female" && (key === "1" || key === "5")
            ? key === "1"
              ? [0, 1]
              : [3, 4]
            : [i];
        const values = ids
          .map((j) =>
            map.data.find((row) => row.muscleId === definitions[j][0]),
          )
          .filter((row) => row !== undefined);
        const strongest = values.sort(
          (a, b) => Math.abs(b!.value) - Math.abs(a!.value),
        )[0];
        const visibleId = strongest?.muscleId ?? id;
        const group = document.createElementNS(
          svg.namespaceURI,
          "g",
        ) as SVGGElement;
        group.dataset.muscle = visibleId;
        group.dataset.regions = ids.map((j) => definitions[j][0]).join(",");
        group.dataset.map = String(index);
        const tip = document.createElementNS(svg.namespaceURI, "title");
        tip.textContent = `${definitions.find(([id]) => id === visibleId)?.[1] ?? label}: ${strongest?.value ?? "No supplied value"}`;
        group.append(tip);
        (paths as readonly string[]).forEach((d: string) =>
          appendPath(
            d,
            color(
              strongest?.value,
              options,
              i,
              options.colorScale === "diverging" || next.maps.length > 1
                ? undefined
                : strongest?.maxValue,
            ),
            group,
          ),
        );
        if (group.querySelector("path")) {
          if (options.interactive !== false) {
            group.setAttribute("tabindex", "0");
            group.setAttribute("role", "button");
            group.setAttribute("aria-label", tip.textContent);
            group.addEventListener("click", () => choose(index, visibleId));
            group.addEventListener("keydown", (e) => {
              if (e.key === "Enter" || e.key === " ") {
                e.preventDefault();
                choose(index, visibleId);
              }
            });
          }
          svg.append(group);
        }
      });
      if (options.interactive !== false) trackMuscleHover(svg);
      card.append(svg);
      root.append(card);
    });
    paintSelection();
    resize();
  }
  function resultData(result: any) {
    if (result?.isError) throw new Error("The body-map tool failed.");
    if (result?.structuredContent) return result.structuredContent;
    const text = result?.content?.find(
      (item: any) => item.type === "text",
    )?.text;
    if (text) return JSON.parse(text);
    throw new Error("No body-map data was returned.");
  }
  function hostTheme(context: any) {
    if (context?.theme === "light" || context?.theme === "dark")
      document.documentElement.style.colorScheme = context.theme;
  }
  const receive = (event: MessageEvent) => {
    if (event.source !== window.parent || event.data?.jsonrpc !== "2.0") return;
    if (hostOrigin !== "*" && event.origin !== hostOrigin) return;
    const msg = event.data;
    if (pending.has(msg.id)) {
      const task = pending.get(msg.id)!;
      pending.delete(msg.id);
      clearTimeout(task.timer);
      if (msg.error) task.reject(new Error(msg.error.message));
      else task.resolve(msg.result);
      return;
    }
    if (!ready) return;
    if (msg.method === "ui/notifications/tool-result") {
      try {
        const data = resultData(msg.params);
        if (
          !Array.isArray(data?.maps) ||
          !data.maps.length ||
          data.maps.length > 4
        )
          throw new Error("Invalid body-map data.");
        render(data);
      } catch (error) {
        render(null);
        status.textContent = (error as Error).message;
      }
    } else if (msg.method === "ui/notifications/host-context-changed")
      hostTheme(msg.params);
    else if (msg.method === "ui/notifications/tool-cancelled") {
      render(null);
      status.textContent = "Body-map request cancelled.";
    } else if (msg.method === "ping")
      window.parent.postMessage(
        { jsonrpc: "2.0", id: msg.id, result: {} },
        hostOrigin,
      );
    else if (msg.method === "ui/resource-teardown") {
      window.parent.postMessage(
        { jsonrpc: "2.0", id: msg.id, result: {} },
        hostOrigin,
      );
      window.removeEventListener("message", receive);
      observer?.disconnect();
      pending.forEach((task) => {
        clearTimeout(task.timer);
        task.reject(new Error("App closed."));
      });
      pending.clear();
      ready = false;
    }
  };
  window.addEventListener("message", receive);
  const observer =
    typeof ResizeObserver === "undefined" ? null : new ResizeObserver(resize);
  observer?.observe(document.body);
  render(initial);
  if (window.parent !== window)
    request("ui/initialize", {
      appInfo: { name: "SGym Bodymap", version: "2.0.0" },
      appCapabilities: { availableDisplayModes: ["inline"] },
      protocolVersion: "2026-01-26",
    })
      .then((result) => {
        ready = true;
        capabilities = result.hostCapabilities ?? {};
        hostTheme(result.hostContext);
        // Sandboxed hosts can have opaque origins; source validation remains mandatory.
        notify("ui/notifications/initialized", {});
        resize();
      })
      .catch(() => {
        if (!config)
          status.textContent =
            "This host did not connect to the MCP App. Use an MCP Apps client to view tool data.";
      });
}
