import { Address } from 'viem';

export interface B20StockMetadata {
  symbol: string;
  name: string;
  ticker: string;
  address: Record<number, Address>;
  oracleFeed?: Record<number, Address>;
  decimals: number;
  iconUrl: string;
  referencePriceUsd: number;
  /** Per-stock scaled virtual shares anchor (~$10k-$12.5k target curve scale) */
  defaultInitialVirtualShares: number;
  /** Per-stock scaled graduation target in canonical shares */
  defaultTargetShares: number;
  /** Simulated annual dividend yield bps for total-return baseline display when feed unavailable */
  annualYieldBps: number;
}

export const VERIFIED_B20_STOCKS: B20StockMetadata[] = [
  {
    symbol: 'bCOIN',
    name: 'Coinbase Global, Inc.',
    ticker: 'COIN',
    decimals: 18,
    iconUrl: '/tokens/coin.svg',
    referencePriceUsd: 250.0,
    defaultInitialVirtualShares: 24,
    defaultTargetShares: 40, // ~$10,000 graduation equivalent at $250/sh
    annualYieldBps: 0,
    address: {
      84532: '0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad', // Base Sepolia Live V5 MockB20Stock
      8453: '0x0000000000000000000000000000000000000001',  // Base Mainnet placeholder (paused)
    },
    oracleFeed: {
      84532: '0xF005E7FED6436CF4Fb688AaFdAa840b58824e657', // MockEquityPriceFeed COIN/USD
    },
  },
  {
    symbol: 'bNVDA',
    name: 'NVIDIA Corporation',
    ticker: 'NVDA',
    decimals: 18,
    iconUrl: '/tokens/nvda.svg',
    referencePriceUsd: 140.0,
    defaultInitialVirtualShares: 42,
    defaultTargetShares: 71, // ~$9,940 graduation equivalent at $140/sh
    annualYieldBps: 3,
    address: {
      84532: '0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB', // Base Sepolia Live V5 MockB20Stock
      8453: '0x0000000000000000000000000000000000000002',  // Base Mainnet placeholder (paused)
    },
    oracleFeed: {
      84532: '0x55F87d464E74a175b11F4Aa49d14d21d45167007', // MockEquityPriceFeed NVDA/USD
    },
  },
  {
    symbol: 'bAAPL',
    name: 'Apple Inc.',
    ticker: 'AAPL',
    decimals: 18,
    iconUrl: '/tokens/aapl.svg',
    referencePriceUsd: 230.0,
    defaultInitialVirtualShares: 26,
    defaultTargetShares: 43, // ~$9,890 graduation equivalent at $230/sh
    annualYieldBps: 45,
    address: {
      84532: '0xD9F9Fe1490ab530049C94a96aDf554F9712A6711', // Base Sepolia Live V5 MockB20Stock
      8453: '0x0000000000000000000000000000000000000003',
    },
    oracleFeed: {
      84532: '0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684', // MockEquityPriceFeed AAPL/USD
    },
  },
  {
    symbol: 'bTSLA',
    name: 'Tesla, Inc.',
    ticker: 'TSLA',
    decimals: 18,
    iconUrl: '/tokens/tsla.svg',
    referencePriceUsd: 340.0,
    defaultInitialVirtualShares: 17,
    defaultTargetShares: 29, // ~$9,860 graduation equivalent at $340/sh
    annualYieldBps: 0,
    address: {
      84532: '0x22E92da49D089219a0c5422d8D32235c0bd800F4', // Base Sepolia Live V5 MockB20Stock
      8453: '0x0000000000000000000000000000000000000004',
    },
    oracleFeed: {
      84532: '0x3f28CCF46691836218253Be7F988D1d02e0cf355', // MockEquityPriceFeed TSLA/USD
    },
  },
];

export interface EquityMarketStatus {
  isOpen: boolean;
  label: string;
  detail: string;
}

/**
 * Evaluates regular US equity trading hours (Mon-Fri 09:30-16:00 America/New_York).
 */
export function getUsEquityMarketStatus(now: Date = new Date()): EquityMarketStatus {
  try {
    const parts = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/New_York',
      weekday: 'short',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    }).formatToParts(now);

    const weekday = parts.find((p) => p.type === 'weekday')?.value || 'Mon';
    const hour = Number(parts.find((p) => p.type === 'hour')?.value || '0');
    const minute = Number(parts.find((p) => p.type === 'minute')?.value || '0');
    const minsFromMidnight = hour * 60 + minute;

    const isWeekend = weekday === 'Sat' || weekday === 'Sun';
    const isRegularSession = !isWeekend && minsFromMidnight >= 9 * 60 + 30 && minsFromMidnight < 16 * 60;

    if (isRegularSession) {
      return {
        isOpen: true,
        label: 'US Equity Session Open',
        detail: 'NYSE/NASDAQ regular hours active (09:30–16:00 ET). Spot equity oracle feeds are updating.',
      };
    }

    return {
      isOpen: false,
      label: isWeekend ? 'Equity Market Closed (Weekend)' : 'Equity Market Closed (After-Hours)',
      detail:
        'US cash equity markets are closed (open Mon–Fri 09:30–16:00 ET). Underlying reference price reflects last close while AMM pool trades 24/7 — wider spreads or divergence from opening print may occur.',
    };
  } catch {
    return {
      isOpen: false,
      label: 'Equity Market Schedule Unavailable',
      detail: 'Verify US equity market hours before trading large size against stale equity prints.',
    };
  }
}
