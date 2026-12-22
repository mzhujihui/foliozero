/**
 * Pure UI state transition helpers for FolioZero Inspector & Experience Darkroom.
 * Shared by apps/inspector/app.js and unit-tested directly in apps/inspector/inspector.test.mjs.
 */

export function getDisplayedKelvin(state) {
  return state.revealPreviewKelvin !== null && state.revealPreviewKelvin !== undefined
    ? state.revealPreviewKelvin
    : state.kelvinDraft;
}

/**
 * Cancels any in-flight Step 1 reveal preview without mutating the committed kelvinDraft.
 * Returns true if a preview was active and cleared.
 */
export function clearRevealPreviewState(state) {
  const hadPreview = state.revealPreviewKelvin !== null && state.revealPreviewKelvin !== undefined;
  state.revealPreviewKelvin = null;
  return hadPreview;
}

/**
 * Resolves the next kelvinDraft when undoing a daylight sync snapshot.
 * Restores previousDraft ONLY if the user has not manually edited kelvinDraft
 * after the sync was committed (kelvinDraft === committedDraft).
 */
export function resolveDraftAfterUndo(currentDraft, undoEntry) {
  const { previousDraft = null, committedDraft = null } = undoEntry ?? {};
  const canRestorePrevious =
    previousDraft !== null &&
    previousDraft !== undefined &&
    committedDraft !== null &&
    committedDraft !== undefined &&
    Math.round(Number(currentDraft)) === Math.round(Number(committedDraft));

  if (canRestorePrevious) {
    return {
      nextDraft: previousDraft,
      restoredPreviousDraft: true,
    };
  }
  return {
    nextDraft: currentDraft,
    restoredPreviousDraft: false,
  };
}

/**
 * Applies a slider scrub input and reports whether compareOriginal was just exited
 * so callers can restore applied split-spread / filmstrip / evidence visuals once.
 */
export function applySliderScrubInput(state, nextKelvin) {
  const exitedCompare = Boolean(state.compareOriginal);
  state.revealPreviewKelvin = null;
  state.kelvinDraft = Number(nextKelvin);
  state.compareOriginal = false;
  return { exitedCompare };
}
