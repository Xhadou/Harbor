/** Set while Harbor changes to its other edition. An update may not run at the same time. */
let switching = false;

export function setSwitching(on: boolean): void {
  switching = on;
}

export function isSwitching(): boolean {
  return switching;
}
