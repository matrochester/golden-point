import { describe, expect, it } from "vitest";

import { GAME_RULES, RARITY_TIERS } from "@/lib/scoring";

describe("Golden Point rules", () => {
  it("locks the tunable rarity table and the daily limits", () => {
    expect(GAME_RULES.promptsPerSet).toBe(7);
    expect(GAME_RULES.answerWindowSeconds).toBe(25);
    expect(GAME_RULES.dailyResetTimeZone).toBe("Australia/Sydney");
    expect(GAME_RULES.modes).toEqual(["modern", "heritage"]);
    expect(GAME_RULES.formats).toEqual(["rarity", "single", "pick3"]);
    expect(RARITY_TIERS).toEqual([
      { tier: "common", minShare: 0.2, points: 10 },
      { tier: "uncommon", minShare: 0.08, points: 25 },
      { tier: "rare", minShare: 0.03, points: 50 },
      { tier: "epic", minShare: 0.01, points: 100 },
      { tier: "legendary", minShare: 0, points: 200 },
    ]);
  });
});
