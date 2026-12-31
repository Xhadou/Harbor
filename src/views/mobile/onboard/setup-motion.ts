/**
 * Every keyframe here resolves to its resting state, so the global
 * prefers-reduced-motion clamp in index.css (0.01ms, one iteration) lands the
 * end state instantly and nothing is carried by motion alone.
 */
export const SETUP_MOTION_CSS = `
.setup-loaf-body,
.setup-loaf-crust,
.setup-loaf-face {
  transform-box: fill-box;
}
.setup-loaf-body {
  transform-origin: 50% 100%;
  animation: setup-loaf-rise 500ms var(--ease-out) both;
}
.setup-loaf-crust {
  transform-origin: 50% 0%;
  animation: setup-loaf-brown 460ms var(--ease-out) both;
}
.setup-loaf-face {
  transform-origin: 50% 50%;
  animation: setup-loaf-wake 420ms var(--ease-out) both;
}
.setup-lag-1 { animation-delay: 220ms; }
.setup-lag-2 { animation-delay: 420ms; }
@keyframes setup-loaf-rise {
  from { opacity: 0; transform: scale(1.06, 0.2); }
  to { opacity: 1; transform: none; }
}
@keyframes setup-loaf-brown {
  from { opacity: 0; transform: scaleY(0.4); }
  to { opacity: 1; transform: none; }
}
@keyframes setup-loaf-wake {
  from { opacity: 0; transform: translate3d(0, 6%, 0); }
  to { opacity: 1; transform: none; }
}

.setup-seg-fill {
  display: block;
  height: 100%;
  width: 100%;
  transform-origin: left center;
  animation: setup-seg-fill 340ms var(--ease-out) both;
}
[dir="rtl"] .setup-seg-fill { transform-origin: right center; }
.setup-seg-lag-1 { animation-delay: 70ms; }
.setup-seg-lag-2 { animation-delay: 140ms; }
@keyframes setup-seg-fill {
  from { transform: scaleX(0); }
  to { transform: scaleX(1); }
}

.setup-land {
  animation: setup-land 340ms var(--ease-out) 420ms both;
}
.setup-land-late {
  animation: setup-land 320ms var(--ease-out) 700ms both;
}
@keyframes setup-land {
  from { opacity: 0; transform: translate3d(0, 8px, 0); }
  to { opacity: 1; transform: none; }
}

@media (prefers-reduced-motion: reduce) {
  .setup-loaf-body,
  .setup-loaf-crust,
  .setup-loaf-face,
  .setup-seg-fill,
  .setup-land,
  .setup-land-late {
    animation: none;
  }
}
`;
