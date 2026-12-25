// Keep writes ordered so an older request cannot overwrite a newer adjustment.
export function createPresetAutosave(save, report, delay = 500) {
  const pending = new Map(), saved = new Map();
  let timer, running, active;
  async function drain() {
    while (pending.size) {
      const [id, job] = pending.entries().next().value;
      pending.delete(id); active = id;
      try {
        await save(id, job.settings);
        saved.set(id, job.signature);
        report(id, 'saved');
      } catch (error) { report(id, 'error', error); }
      finally { active = null; }
    }
  }
  async function flush() {
    clearTimeout(timer);
    if (running) await running;
    if (!pending.size) return;
    running = drain();
    try { await running; } finally { running = null; }
  }
  return {
    markSaved(id, settings) { saved.set(id, JSON.stringify(settings)); },
    schedule(id, settings) {
      if (!id) return;
      const signature = JSON.stringify(settings);
      if (active !== id && saved.get(id) === signature) { pending.delete(id); return; }
      pending.set(id, { signature, settings: JSON.parse(signature) });
      report(id, 'pending');
      clearTimeout(timer); timer = setTimeout(flush, delay);
    },
    flush,
  };
}
