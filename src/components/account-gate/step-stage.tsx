import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type ReactNode,
} from "react";

/** One step of the page: `id` tells it from the others, `depth` how far in it is. */
export type Step = { id: string; depth: number };

/** 0 is in place, 1 still to come, -1 passed. */
type Up<S> = { step: S; at: -1 | 0 | 1 };

/** Longer than any part takes to leave. */
const GONE_MS = 1000;

/**
 * Shows one step at a time. The one that leaves slides away to the side it was read from while the
 * next comes from the other, and the other way round on the way back; a step called back while it
 * still leaves turns round where it is. The movement itself is `.gate-part` in account-gate.css.
 */
export function StepStage<S extends Step>({
  step,
  children,
}: {
  step: S;
  children: (step: S, here: boolean) => ReactNode;
}) {
  const stage = useRef<HTMLDivElement>(null);
  const [now, setNow] = useState(step);
  const [up, setUp] = useState<Up<S>[]>([{ step, at: 0 }]);

  if (now.id !== step.id) {
    const side = step.depth >= now.depth ? 1 : -1;
    const others = up.map((u) => (u.step.id === now.id ? { step: now, at: -side as 1 | -1 } : u));
    setNow(step);
    // One that is still there turns round; a new one is drawn at its side first.
    setUp(
      others.some((u) => u.step.id === step.id)
        ? others.map((u) => (u.step.id === step.id ? { step, at: 0 } : u))
        : [...others, { step, at: side }],
    );
  }

  useLayoutEffect(() => {
    // Read, so that the browser has drawn it at its side and moves it from there.
    void stage.current?.offsetWidth;
    setUp((all) =>
      all.some((u) => u.step.id === step.id && u.at !== 0)
        ? all.map((u) => (u.step.id === step.id ? { ...u, at: 0 } : u))
        : all,
    );
  }, [step.id]);

  useEffect(() => {
    const timer = window.setTimeout(
      () => setUp((all) => all.filter((u) => u.step.id === step.id)),
      GONE_MS,
    );
    return () => window.clearTimeout(timer);
  }, [step.id]);

  return (
    <div ref={stage} className="gate-stage">
      {up.map(({ step: s, at }) => {
        const here = s.id === step.id;
        return (
          <div key={s.id} data-at={at} data-step={here ? "here" : undefined} inert={!here}>
            {children(here ? step : s, here)}
          </div>
        );
      })}
    </div>
  );
}

/** Moves with its step, a little after the part above it. */
export function StepPart({
  order,
  className = "",
  children,
}: {
  order: number;
  className?: string;
  children: ReactNode;
}) {
  return (
    <div className={`gate-part ${className}`} style={{ "--order": order } as CSSProperties}>
      {children}
    </div>
  );
}
