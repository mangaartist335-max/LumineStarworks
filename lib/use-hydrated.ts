"use client";

import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/**
 * False on the server and while the page hydrates, true after. Use it for
 * anything that depends on the visitor's clock, time zone or language, so the
 * first browser render matches the server's HTML exactly.
 */
export function useHydrated(): boolean {
  return useSyncExternalStore(subscribe, () => true, () => false);
}
