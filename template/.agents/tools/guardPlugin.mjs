// The agent guard for OpenCode and Kilo, which run no shell pre-tool hook but load plugins.
// guard.py --write writes .opencode/plugins/agent-guard.ts and .kilo/plugins/agent-guard.ts, each
// one top-level re-export of this file: a formatter (Prettier, any indent width) leaves those
// alone, so guard.py --check can compare them byte for byte. Every tool call goes through
// guard.py; a block, a missing guard.py or a missing python3 refuses the call.
// Plain JavaScript, no imports beyond node: (both agents run it in their own runtime).
// Upstream-owned.
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";

const ROOT = fileURLToPath(new URL("../..", import.meta.url));
const GUARD = fileURLToPath(new URL("guard.py", import.meta.url));

/** guard.py's reason to block the call (payload: the JSON it reads), or undefined */
function guard(payload) {
    if (!existsSync(GUARD)) return `agent guard missing: ${GUARD}`;
    const r = spawnSync("python3", [GUARD], {
        cwd: ROOT,
        encoding: "utf8",
        timeout: 60000,
        input: JSON.stringify(payload),
    });
    if (r.status === 0) return undefined;
    return (r.stderr || "").trim() || `agent guard failed: ${r.error?.message ?? "exit " + r.status}`;
}

/** OpenCode 2 (its default export, the shape of Plugin.define): every permission check, of any
 * agent and of subagents, passes the `evaluate` hook */
export const opencodeGuard = {
    id: "copier-agent-workflow-guard",
    setup: async (ctx) => {
        await ctx.permission.hook("evaluate", (ev) => {
            if (ev.effect === "deny") return;
            const why = guard({ opencode: { action: ev.action, resources: ev.resources } });
            if (why === undefined) return;
            ev.effect = "deny";
            ev.message = why;
        });
    },
};

/** Kilo (OpenCode 1 plugin API): a throw in tool.execute.before refuses the call */
export const AgentGuard = async () => ({
    "tool.execute.before": async (input, output) => {
        const why = guard({ kilo: { tool: input.tool, args: output.args } });
        if (why !== undefined) throw new Error(why);
    },
});
