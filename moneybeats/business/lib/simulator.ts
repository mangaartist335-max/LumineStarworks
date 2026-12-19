// The commercial pricing simulator: an illustrative planning tool, never
// actual revenue. Integer cents throughout.

export interface SimulatorInput {
  rewardMinor: number;
  participants: number;
  campaignsPerMonth: number;
  listenerAllocationBps: number;
}

export interface SimulatorResult {
  pricePerCampaignMinor: number;
  monthlyGrossMinor: number;
  listenerRewardsMinor: number;
  moneyBeatsRetainsMinor: number;
}

export function simulate(input: SimulatorInput): SimulatorResult {
  const bps = Math.min(Math.max(Math.round(input.listenerAllocationBps), 1000), 9000);
  const budget = Math.round(input.rewardMinor) * Math.round(input.participants);
  // Same rule as the server: the service share rounds up to the next cent.
  const service = Math.ceil((budget * (10000 - bps)) / bps);
  const price = budget + service;
  const campaigns = Math.max(0, Math.round(input.campaignsPerMonth));
  return {
    pricePerCampaignMinor: price,
    monthlyGrossMinor: price * campaigns,
    listenerRewardsMinor: budget * campaigns,
    moneyBeatsRetainsMinor: service * campaigns,
  };
}
