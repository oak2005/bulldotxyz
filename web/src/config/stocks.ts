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
      84532: '0x420cd9F34938c5De324829da7Ae40B9EE9DdfbB2', // Base Sepolia Live V3 MockB20Stock
      8453: '0x0000000000000000000000000000000000000001',  // Pending Base Mainnet Official B20
    },
    oracleFeed: {
      84532: '0x89eD3E999dd6727D6182ab2664B4779e8595a2c1', // MockEquityPriceFeed COIN/USD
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
      84532: '0x5a9c27171B9Db2c96b3368E0Ee30B815322F9746', // Base Sepolia Live V3 MockB20Stock
      8453: '0x0000000000000000000000000000000000000002',  // Pending Base Mainnet Official B20
    },
    oracleFeed: {
      84532: '0xf8dE91C4f2c9E30CA1a73eE2AfDFFEf6BF6893a8', // MockEquityPriceFeed NVDA/USD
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
      84532: '0x552ddD976dd1017baF43cCf68389a6749a95f338', // Base Sepolia Live V3 MockB20Stock
      8453: '0x0000000000000000000000000000000000000003',
    },
    oracleFeed: {
      84532: '0xb8e95e1b3c6379659A299EDF88a9fB11e81c76A5', // MockEquityPriceFeed AAPL/USD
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
      84532: '0xCD5F17a2B0E3709F0C46F21D57Ef814be48C43E0', // Base Sepolia Live V3 MockB20Stock
      8453: '0x0000000000000000000000000000000000000004',
    },
    oracleFeed: {
      84532: '0xDCFeEa92B47D75b474650F16DfbC8403F971752C', // MockEquityPriceFeed TSLA/USD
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
