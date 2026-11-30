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
      84532: '0x61A3e5447539502B7446eadC22cfCe196006A64A', // Base Sepolia Live V4 MockB20Stock
      8453: '0x0000000000000000000000000000000000000001',  // Pending Base Mainnet Official B20
    },
    oracleFeed: {
      84532: '0xaf9bA4323b3d38aeaf54a8da257cDc59f4a46DeA', // MockEquityPriceFeed COIN/USD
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
      84532: '0xB84667C521AA8E0444e5b15CC887d64B6658a8B4', // Base Sepolia Live V4 MockB20Stock
      8453: '0x0000000000000000000000000000000000000002',  // Pending Base Mainnet Official B20
    },
    oracleFeed: {
      84532: '0x7BC4147ea7e39a8Eb404D5CCAd9153e9745B19Ed', // MockEquityPriceFeed NVDA/USD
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
      84532: '0x544D885D4D5D7aE6Ce15945D50F80C06317Fa99d', // Base Sepolia Live V4 MockB20Stock
      8453: '0x0000000000000000000000000000000000000003',
    },
    oracleFeed: {
      84532: '0x6401FBD9f999DF8040A38FACf38a64Dd9166D978', // MockEquityPriceFeed AAPL/USD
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
      84532: '0x17E47B790832F1d09b3c99A166DC97fc18030e5c', // Base Sepolia Live V4 MockB20Stock
      8453: '0x0000000000000000000000000000000000000004',
    },
    oracleFeed: {
      84532: '0x9Ecb91E35841B0C31086F4C307bfBe659d0118cC', // MockEquityPriceFeed TSLA/USD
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
