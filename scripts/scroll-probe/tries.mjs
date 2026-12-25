const each = (s, how) =>
  `document.querySelectorAll(${JSON.stringify(s)}).forEach((e) => { ${how} })`;
const hide = (s) => each(s, `e.style.display = "none"`);
export default {
  "no corners": hide(".window-edge:nth-child(n+6)"),
  "no right corners": hide(".window-edge:nth-child(7), .window-edge:nth-child(9)"),
  "only right strip": hide(".window-edge:not(:nth-child(5))"),
  "only right corners": hide(".window-edge:not(:nth-child(7)):not(:nth-child(9))"),
  "a layer each": each(".window-edge", `e.style.willChange = "transform"`),
  "a layer each, buttons too": each(
    ".window-edge, .window-buttons",
    `e.style.willChange = "transform"`,
  ),
  "buttons without transition name": each(".window-buttons", `e.style.viewTransitionName = "none"`),
  "buttons without transition": each(".window-buttons", `e.style.transition = "none"`),
  "normal width": each(".gate", `e.style.scrollbarWidth = "auto"`),
  "as it is, again": "",
};
