import { DEMO_NOW } from "./titles";

/** Every start is the same moment and the same dice, so two runs show the same pages. */
export function setClock(): void {
  const RealDate = Date;
  const ahead = DEMO_NOW - RealDate.now();
  const now = () => RealDate.now() + ahead;
  window.Date = new Proxy(RealDate, {
    construct: (target, args: [], newTarget) =>
      Reflect.construct(target, args.length ? args : [now()], newTarget) as Date,
    apply: () => new RealDate(now()).toString(),
    get: (target, key) => (key === "now" ? now : (Reflect.get(target, key) as unknown)),
  });

  let state = 42;
  Math.random = () => {
    state = (state * 16807) % 2147483647;
    return (state - 1) / 2147483646;
  };
}
