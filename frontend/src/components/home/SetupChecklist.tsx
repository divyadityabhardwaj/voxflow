import { useState } from "react";
import type { DictationReadiness } from "../../hooks/useDictationReadiness";
import { useToast } from "../../contexts/ToastContext";

// One next action, rather than a list of settings to work through.
export default function SetupChecklist({ readiness, busy }: { readiness: DictationReadiness; busy: boolean }) {
  const { setup, error, fix, reset } = readiness;
  const [working, setWorking] = useState<"fix" | "reset" | null>(null);
  const { showToast } = useToast();
  if (!setup?.issue && !error) return null;
  const act = async () => {
    setWorking("fix");
    try { await fix(); }
    catch (err) { showToast(`Couldn't open setup: ${String(err)}`, "error"); }
    finally { setWorking(null); }
  };
  const resetStale = async () => {
    setWorking("reset");
    try {
      const hint = await reset();
      if (hint) showToast(hint, "warning");
    } catch (err) {
      showToast(`Couldn't open System Settings: ${String(err)}`, "error");
    } finally {
      setWorking(null);
    }
  };
  return (
    <section aria-label="Dictation setup" className="card p-4 w-full flex items-center gap-4">
      <div className="flex-1 min-w-0">
        <h2 className="text-[13px] font-semibold text-text">
          {error ? "Couldn't check your setup" : setup?.issue?.title}
        </h2>
        <p id="setup-problem" className="text-xs text-secondary mt-1">
          {error ? "Try checking again before starting a dictation." : setup?.issue?.description}
        </p>
      </div>
      <div className="flex items-center gap-2 shrink-0">
        {!error && setup?.issue?.canReset && (
          <button
            type="button"
            className="btn-ghost"
            disabled={busy || working !== null}
            onClick={resetStale}
            title="Clear a stale macOS permission entry after an update"
          >
            {working === "reset" ? "Resetting…" : "Reset"}
          </button>
        )}
        <button type="button" className="btn-secondary" disabled={busy || working !== null} onClick={act}>
          {working === "fix" ? "Opening…" : error ? "Try again" : "Fix"}
        </button>
      </div>
    </section>
  );
}
