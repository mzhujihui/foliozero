export interface ScoringDimensionInput {
  key: string;
  label: string;
  direction: "higher_is_better" | "lower_is_better";
  defaultWeight: number;
  unit?: string;
}

export interface HardFilterInput {
  key: string;
  op: "lte" | "gte" | "eq";
  value: number | boolean | string;
}

export interface ScoringExpressionInput {
  formula: "weighted_sum";
  normalization?: "min_max";
  dimensions: ScoringDimensionInput[];
  hardFilters?: HardFilterInput[];
}

export interface RankableItemInput {
  id: string;
  label: string;
  eliminated?: boolean;
  attributes: Record<string, number | boolean | string>;
}

export interface RankedItemOutput {
  id: string;
  label: string;
  eliminated: boolean;
  filteredOut: boolean;
  score: number;
}

export declare function passesHardFilters(
  item: RankableItemInput,
  hardFilters?: HardFilterInput[],
): boolean;

export declare function rankItems(
  items: RankableItemInput[],
  scoring: ScoringExpressionInput,
  weightsOverride?: Record<string, number> | null,
): RankedItemOutput[];
