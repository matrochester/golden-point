/**
 * Tunable Golden Point rules. The rarity classifier, speed bonus, and
 * streak transitions are pure functions in M1. They should read these
 * values instead of hardcoding a second copy.
 *
 * Rarity share, locked in on the submission at answer time:
 * (count + seedWeight) / (players + totalSeedWeight)
 *
 * Tiers are tested from common toward legendary. A share on a boundary
 * belongs to the more common tier. Common is >= 20%, so 20% is not
 * uncommon. The same rule applies at 8%, 3%, and 1%.
 */
export const GAME_MODES = ["modern", "heritage"] as const;

export type GameMode = (typeof GAME_MODES)[number];

export const PROMPT_FORMATS = ["rarity", "single", "pick3"] as const;

export type PromptFormat = (typeof PROMPT_FORMATS)[number];

export const RARITY_TIERS = [
  { tier: "common", minShare: 0.2, points: 10 },
  { tier: "uncommon", minShare: 0.08, points: 25 },
  { tier: "rare", minShare: 0.03, points: 50 },
  { tier: "epic", minShare: 0.01, points: 100 },
  { tier: "legendary", minShare: 0, points: 200 },
] as const;

export type RarityTier = (typeof RARITY_TIERS)[number]["tier"];

export const GAME_RULES = {
  promptsPerSet: 7,
  answerWindowSeconds: 25,
  modes: GAME_MODES,
  formats: PROMPT_FORMATS,
  dailyResetTimeZone: "Australia/Sydney",
} as const;
