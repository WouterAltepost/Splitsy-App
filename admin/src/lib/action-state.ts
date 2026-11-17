/** What every portal server action returns to its form. `at` makes repeated identical results distinct. */
export interface ActionState {
  ok: boolean;
  message: string;
  at: number;
}

export const idle: ActionState = { ok: true, message: "", at: 0 };
