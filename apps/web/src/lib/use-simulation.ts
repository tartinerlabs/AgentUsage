"use client";

import { useSyncExternalStore } from "react";
import {
  getServerSnapshot,
  getSnapshot,
  type SimState,
  subscribe,
} from "./simulation";

/** The replay's current state. The server renders its starting state. */
export function useSimulation(): SimState {
  return useSyncExternalStore(subscribe, getSnapshot, getServerSnapshot);
}
