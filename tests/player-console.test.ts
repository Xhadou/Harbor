import assert from "node:assert/strict";
import test from "node:test";
import {
  CONSOLE_EXAMPLES,
  parseConsoleLine,
  parseLogLine,
  runConsoleAction,
} from "../src/lib/player/console";

function player(props: Record<string, string | number>) {
  const calls: unknown[] = [];
  const call = async (command: string, args: Record<string, unknown>) => {
    if (command === "mpv_get_property") return props[args.name as string];
    calls.push([command, args]);
    if (command === "mpv_set_property") props[args.name as string] = args.value as string;
    return null;
  };
  return { calls, call, props };
}
const run = async (line: string, p: ReturnType<typeof player>) => {
  const action = parseConsoleLine(line);
  assert.ok(action && action.kind !== "clear" && action.kind !== "help", line);
  return runConsoleAction(action, p.call);
};

test("a typed name is read, and a pair or set writes it", async () => {
  const p = player({ deband: "no" });
  assert.equal(await run("deband", p), "deband = no");
  assert.equal(await run("deband=yes", p), "deband = yes");
  assert.equal(await run("set sub-font 'Arial Black'", p), "sub-font = Arial Black");
  assert.equal(p.calls.length, 2);
});

test("add and cycle work from the value the player has", async () => {
  const p = player({ contrast: 5, deinterlace: "no" });
  assert.equal(await run("add contrast -2.5", p), "contrast = 2.5");
  assert.equal(await run("cycle deinterlace", p), "deinterlace = yes");
  await assert.rejects(run("cycle contrast", p), /not yes or no/);
  await assert.rejects(run("add deinterlace 1", p), /not a number/);
});

test("commands that would end or replace playback are not offered", () => {
  for (const line of ["loadfile /x", "stop now", "run sh -c x", "quit 0", "load-script /x"])
    assert.equal(parseConsoleLine(line), null, line);
  assert.deepEqual(parseConsoleLine("seek 30 relative"), {
    kind: "command",
    args: ["seek", "30", "relative"],
  });
});

test("every example is understood, and an empty line is not", () => {
  for (const line of CONSOLE_EXAMPLES) assert.ok(parseConsoleLine(line), line);
  assert.equal(parseConsoleLine("   "), null);
});

test("log lines keep their source and level", () => {
  assert.deepEqual(parseLogLine("[vo/gpu] error: no such shader"), {
    from: "vo/gpu",
    level: "error",
    text: "no such shader",
  });
  assert.deepEqual(parseLogLine("plain"), { from: "", level: "info", text: "plain" });
  assert.equal(parseLogLine("  "), null);
});
