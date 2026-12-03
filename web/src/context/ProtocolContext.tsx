'use client';

import React, { createContext, useContext, useState, useEffect, useCallback } from 'react';
import {
  useAccount,
  useChainId,
  usePublicClient,
  useSwitchChain,
  useWriteContract,
} from 'wagmi';
import { base, baseSepolia } from 'wagmi/chains';
import {
  Address,
  decodeEventLog,
  encodeAbiParameters,
  encodePacked,
  formatUnits,
  isAddress,
  keccak256,
  parseAbiParameters,
  parseUnits,
  zeroAddress,
} from 'viem';
import { VERIFIED_B20_STOCKS, getUsEquityMarketStatus } from '../config/stocks';
import { CONTRACT_CONFIGS } from '../config/contracts';
import {
  AGGREGATOR_V3_ABI,
  B20_REGISTRY_ABI,
  BONDING_CURVE_ABI,
  ERC20_ABI,
  FACTORY_ABI,
  FEE_VAULT_ABI,
  ROUTER_ABI,
  STOCK_ABI,
} from '../config/abis';
import { useUsRestriction } from './UsRestrictionContext';

export const TESTNET_TREASURY_ADDRESS = '0xc96147c68ca8e153e70B3bC4745b8d974bDd212A';
export const DEAD_ADDRESS = '0x000000000000000000000000000000000000dEaD' as const;
export const MAX_TREASURY_FEE_BPS = 10; // 0.10% (can never exceed 0.1%)

export interface PricePoint {
  time: string;
  priceB20: number;
  priceUsd: number;
}

export interface StockCurveThreshold {
  initialVirtualShares: number;
  targetShares: number;
  multiplier: number;
  spotUsd: number;
  totalReturnUsd: number;
  isMarketOpen: boolean;
  marketStatusNote: string;
}

export interface TokenPair {
  tokenAddress: Address;
  curveAddress: Address;
  pairedStockAddress: Address;
  name: string;
  symbol: string;
  pairedStockSymbol: string;
  isGraduated: boolean;
  ratePerStock: number;
  stockPriceUsd: number;
  stockMultiplier: number;
  equitySpotUsd: number;
  equityTotalReturnUsd: number;
  isMarketOpen: boolean;
  marketStatusNote: string;
  b20Reserve: number;
  tokenReserve: number;
  creatorFeeBps: number;
  mode: 'CURVE' | 'INSTANT' | 'GRADUATED';
  sharesAccumulated: number;
  initialVirtualShares: number;
  targetShares: number;
  graduationTargetUsd: number;
  maxWalletBps?: number;
  maxWalletTokens?: number;
  creatorAddress?: string;
  feeRecipient?: string;
  tokenManager?: string;
  isManagerRenounced?: boolean;
  isTreasuryRedirected?: boolean;
  hasActiveLiquidity?: boolean;
  pendingGraduation?: boolean;
  pendingInstantPool?: boolean;
  claimableRawFees?: number;
  totalCollectedRawFees?: number;
  treasuryBurnedShares?: number;
  treasuryAddress: string;
  treasuryShareBps: number;
  treasuryFeesRaw: number;
  treasuryPendingRaw: number;
  treasuryPurchasedRaw: number;
  treasuryPurchasedShares: number;
  treasuryPurchaseCount: number;
  volumeB20: number;
  pricePoints: PricePoint[];
}

export interface SwapQuoteResult {
  amountOutWei: bigint;
  amountOut: number;
  intermediateStockOut: number;
  feeWei: bigint;
  fee: number;
  creatorFee: number;
  protocolFee: number;
  poolFee: number;
  ethHopFee: number;
  priceImpactBps: number;
}

interface ProtocolContextType {
  isMainnet: boolean;
  isSepolia: boolean;
  isMainnetPaused: boolean;
  isLoadingPools: boolean;
  treasuryFeeBps: number;
  treasuryFeeRecipient: string;
  ethBalance: number;
  ethStockPoolReady: Record<string, boolean>;
  stockBalances: Record<string, number>;
  stockStates: Record<string, StockCurveThreshold>;
  tokenBalances: Record<string, number>;
  communityTokens: TokenPair[];
  refreshProtocolState: () => Promise<void>;
  claimFaucet: (stockSymbol?: string) => Promise<string>;
  getSwapQuote: (
    tokenAddress: Address,
    stockAddress: Address,
    amountHuman: string,
    isTokenToStock: boolean,
    useEthRoute?: boolean
  ) => Promise<SwapQuoteResult>;
  executeApproval: (assetAddress: Address, amountHuman: string) => Promise<string>;
  executeSwap: (params: {
    tokenAddress: Address;
    stockAddress: Address;
    fromAmount: string;
    minAmountOutWei: bigint;
    isTokenToStock: boolean;
    useEthRoute?: boolean;
  }) => Promise<string>;
  executeLaunch: (params: {
    name: string;
    symbol: string;
    stockSymbol: string;
    mode: 'CURVE' | 'INSTANT';
    initialDeposit: number;
    creatorFeeBps: number;
    antiDumpMode: string;
    feeDestination: 'CREATOR' | 'STOCK_TREASURY' | 'CUSTOM';
    customRecipient?: string;
    treasuryShareBps?: number;
  }) => Promise<{ txHash: string; token: TokenPair }>;
  executeClaimFees: (tokenIdentifier: string) => Promise<string>;
  executeBurnFeesToTreasury: (tokenIdentifier: string) => Promise<string>;
  executeSettleTreasury: (tokenIdentifier: string) => Promise<string>;
  executeContributeToTreasury: (tokenIdentifier: string, rawAmount: string) => Promise<string>;
  executeRedirectFees: (tokenIdentifier: string, newRecipient: string) => Promise<string>;
  executeRenounceManagement: (tokenIdentifier: string) => Promise<string>;
  executeRetryGraduation: (tokenIdentifier: string) => Promise<string>;
  isFaucetOpen: boolean;
  setIsFaucetOpen: (open: boolean) => void;
  faucetSuccessMsg: string | null;
  faucetTxHash: string | null;
  clearFaucetMsg: () => void;
}

const ProtocolContext = createContext<ProtocolContextType | null>(null);

function toWeiSafe(amount: number | string): bigint {
  const str = typeof amount === 'number' ? amount.toFixed(18) : amount.trim();
  if (!str || Number.isNaN(Number(str)) || Number(str) <= 0) return BigInt(0);
  const num = Number(str);
  const fixed = num.toFixed(18).replace(/\.?0+$/, '') || '0';
  return parseUnits(fixed, 18);
}

export function formatWalletError(err: any): string {
  const raw = err?.cause?.data || err?.data || '';
  const msg = `${err?.shortMessage || ''} ${err?.message || ''} ${typeof raw === 'string' ? raw : ''}`.trim();

  if (msg.includes('User rejected') || msg.includes('User denied') || err?.name === 'UserRejectedRequestError') {
    return 'Transaction cancelled in wallet.';
  }
  if (
    msg.includes('AddressBlocked') ||
    msg.includes('0x8b063d73') ||
    msg.toLowerCase().includes('isauthorized') ||
    msg.toLowerCase().includes('blocked')
  ) {
    return 'Blocked by Coinbase B20 compliance policy (isAuthorized = false). This address is restricted from holding or transferring tokenized equity tokens.';
  }
  if (msg.includes('MaxWalletExceeded')) {
    return 'Trade exceeds the curve-phase max-wallet speed bump. Reduce trade size or graduate pool.';
  }
  if (msg.includes('SlippageExceeded')) {
    return 'Slippage tolerance exceeded. Increase slippage or lower trade size.';
  }
  if (msg.includes('CurveAlreadyGraduated')) {
    return 'This bonding curve has graduated to Uniswap v4. Refresh quotes to route directly via PoolManager.';
  }
  if (msg.includes('InvalidCurveConfig')) {
    return 'Invalid stock threshold parameters: target shares exceed 800M curve token capacity.';
  }
  if (msg.includes('ZeroAmount')) {
    return 'No claimable fees or treasury balance available on-chain yet.';
  }
  if (msg.includes('Unauthorized')) {
    return 'Only the designated token manager or treasury wallet can perform this action.';
  }
  if (msg.includes('PoolNotInitialized')) {
    return 'ETH/Stock Uniswap v4 pool is not seeded yet on this network. Use Direct Stock swap or seed the pool first.';
  }
  if (msg.includes('InsufficientBalance') || msg.includes('TransferFailed')) {
    return 'Insufficient token balance, allowance, or B20 transfer restriction prevented settlement.';
  }
  return err?.shortMessage || err?.message || 'Transaction failed.';
}

const DEFAULT_STOCK_BALANCES: Record<string, number> = {
  bCOIN: 0,
  bNVDA: 0,
  bAAPL: 0,
  bTSLA: 0,
};

const POOL_MANAGER_EXTSLOAD_ABI = [
  {
    type: 'function',
    name: 'extsload',
    inputs: [{ name: 'slot', type: 'bytes32' }],
    outputs: [{ name: '', type: 'bytes32' }],
    stateMutability: 'view',
  },
] as const;

const POOLS_SLOT =
  '0x0000000000000000000000000000000000000000000000000000000000000006' as const;
const Q96 = BigInt(1) << BigInt(96);
const MASK_160 = (BigInt(1) << BigInt(160)) - BigInt(1);
const MASK_128 = (BigInt(1) << BigInt(128)) - BigInt(1);

async function readV4TokenStockReservesDirect(
  client: NonNullable<ReturnType<typeof usePublicClient>>,
  poolManager: Address,
  token: Address,
  stock: Address
): Promise<{ sqrtPriceX96: bigint; liquidity: bigint; virtualToken: bigint; virtualStock: bigint }> {
  const tokenIs0 = token.toLowerCase() < stock.toLowerCase();
  const c0 = tokenIs0 ? token : stock;
  const c1 = tokenIs0 ? stock : token;
  const poolId = keccak256(
    encodeAbiParameters(parseAbiParameters('address, address, uint24, int24, address'), [
      c0,
      c1,
      3000,
      60,
      zeroAddress,
    ])
  );
  const stateSlot = keccak256(encodePacked(['bytes32', 'bytes32'], [poolId, POOLS_SLOT]));
  const liqSlot = ('0x' + (BigInt(stateSlot) + BigInt(3)).toString(16).padStart(64, '0')) as `0x${string}`;

  const [slot0Raw, liqRaw] = await Promise.all([
    client.readContract({
      address: poolManager,
      abi: POOL_MANAGER_EXTSLOAD_ABI,
      functionName: 'extsload',
      args: [stateSlot],
    }),
    client.readContract({
      address: poolManager,
      abi: POOL_MANAGER_EXTSLOAD_ABI,
      functionName: 'extsload',
      args: [liqSlot],
    }),
  ]);

  const sqrtPriceX96 = BigInt(slot0Raw) & MASK_160;
  const liquidity = BigInt(liqRaw) & MASK_128;
  if (sqrtPriceX96 === BigInt(0) || liquidity === BigInt(0)) {
    return { sqrtPriceX96, liquidity: BigInt(0), virtualToken: BigInt(0), virtualStock: BigInt(0) };
  }

  const r0 = (liquidity * Q96) / sqrtPriceX96;
  const r1 = (liquidity * sqrtPriceX96) / Q96;
  return {
    sqrtPriceX96,
    liquidity,
    virtualToken: tokenIs0 ? r0 : r1,
    virtualStock: tokenIs0 ? r1 : r0,
  };
}

export function ProtocolProvider({ children }: { children: React.ReactNode }) {
  const { isConnected, address, chainId: connectedChainId } = useAccount();
  const configChainId = useChainId();
  const chainId = isConnected && connectedChainId ? connectedChainId : configChainId;
  const { switchChainAsync } = useSwitchChain();
  const publicClient = usePublicClient({ chainId: baseSepolia.id });
  const { writeContractAsync } = useWriteContract();
  const { isUsRestricted } = useUsRestriction();

  const isMainnet = isConnected && chainId === base.id;
  const isSepolia = !isMainnet;
  const isMainnetPaused = true;

  const [ethBalance, setEthBalance] = useState<number>(0);
  const [ethStockPoolReady, setEthStockPoolReady] = useState<Record<string, boolean>>({});
  const [stockBalances, setStockBalances] = useState<Record<string, number>>(DEFAULT_STOCK_BALANCES);
  const [stockStates, setStockStates] = useState<Record<string, StockCurveThreshold>>({});
  const [tokenBalances, setTokenBalances] = useState<Record<string, number>>({});
  const [communityTokens, setCommunityTokens] = useState<TokenPair[]>([]);
  const [treasuryFeeBps, setTreasuryFeeBps] = useState<number>(MAX_TREASURY_FEE_BPS);
  const [treasuryFeeRecipient, setTreasuryFeeRecipient] = useState<string>(TESTNET_TREASURY_ADDRESS);
  const [isLoadingPools, setIsLoadingPools] = useState<boolean>(true);
  const [isFaucetOpen, setIsFaucetOpen] = useState(false);
  const [faucetSuccessMsg, setFaucetSuccessMsg] = useState<string | null>(null);
  const [faucetTxHash, setFaucetTxHash] = useState<string | null>(null);

  const sepoliaConfig = CONTRACT_CONFIGS[baseSepolia.id];

  const ensureSepoliaWallet = async () => {
    if (isUsRestricted) {
      throw new Error('This testnet demo is read-only and not available to US persons.');
    }
    if (!isConnected || !address) {
      throw new Error('Please connect your wallet first.');
    }
    if (!publicClient) {
      throw new Error('Base Sepolia RPC client not ready. Please try again.');
    }
    if (chainId !== baseSepolia.id) {
      if (chainId === base.id) {
        throw new Error('Base Mainnet is currently paused. Switch your wallet to Base Sepolia Testnet.');
      }
      if (switchChainAsync) {
        try {
          await switchChainAsync({ chainId: baseSepolia.id });
        } catch {
          throw new Error('Please approve switching your wallet network to Base Sepolia Testnet (84532).');
        }
      } else {
        throw new Error('Please switch your wallet network to Base Sepolia Testnet (84532).');
      }
    }
  };

  const refreshProtocolState = useCallback(async () => {
    if (!publicClient) return;

    if (isMainnet && isMainnetPaused) {
      setCommunityTokens([]);
      setEthBalance(0);
      setEthStockPoolReady({});
      setStockBalances(DEFAULT_STOCK_BALANCES);
      setTokenBalances({});
      setTreasuryFeeBps(0);
      setTreasuryFeeRecipient(zeroAddress);
      setIsLoadingPools(false);
      return;
    }

    const activeUserOnSepolia = isConnected && address && chainId === baseSepolia.id ? address : undefined;
    const marketSchedule = getUsEquityMarketStatus();

    try {
      // 1. Read ETH/Stock pools, multipliers, registry price feeds, and per-stock curve thresholds
      const b20RegistryAddr = await publicClient
        .readContract({
          address: sepoliaConfig.factory,
          abi: FACTORY_ABI,
          functionName: 'b20Registry',
        })
        .catch(() => sepoliaConfig.b20Registry);

      const perStockResults = await Promise.all(
        VERIFIED_B20_STOCKS.map(async (stock) => {
          const stockAddr = stock.address[baseSepolia.id];
          const [poolRes, multRaw, curveCfg, stockInfo] = await Promise.all([
            publicClient
              .readContract({
                address: sepoliaConfig.router,
                abi: ROUTER_ABI,
                functionName: 'getEthStockReserves',
                args: [stockAddr],
              })
              .then((res) => BigInt(res[1]) > BigInt(0))
              .catch(() => false),
            publicClient
              .readContract({
                address: stockAddr,
                abi: STOCK_ABI,
                functionName: 'multiplier',
              })
              .catch(() => BigInt(1e18)),
            publicClient
              .readContract({
                address: sepoliaConfig.factory,
                abi: FACTORY_ABI,
                functionName: 'getStockCurveConfig',
                args: [stockAddr],
              })
              .catch(() => [BigInt(0), BigInt(0), false] as const),
            b20RegistryAddr && b20RegistryAddr !== zeroAddress
              ? publicClient
                  .readContract({
                    address: b20RegistryAddr as Address,
                    abi: B20_REGISTRY_ABI,
                    functionName: 'getStockInfo',
                    args: [stockAddr],
                  })
                  .catch(() => null)
              : Promise.resolve(null),
          ]);

          const mult = Number(formatUnits(multRaw, 18)) || 1;
          let spotUsd = stock.referencePriceUsd;
          let totalReturnUsd = spotUsd * (mult * (1 + stock.annualYieldBps / 10_000));
          let isMarketOpen = marketSchedule.isOpen;
          let marketStatusNote = marketSchedule.label;

          const feedAddr = stockInfo?.oracleFeed || stock.oracleFeed?.[baseSepolia.id];
          if (feedAddr && feedAddr !== zeroAddress) {
            try {
              const [roundData, trRaw, feedOpen] = await Promise.all([
                publicClient.readContract({
                  address: feedAddr as Address,
                  abi: AGGREGATOR_V3_ABI,
                  functionName: 'latestRoundData',
                }),
                publicClient
                  .readContract({
                    address: feedAddr as Address,
                    abi: AGGREGATOR_V3_ABI,
                    functionName: 'totalReturnAnswer',
                  })
                  .catch(() => BigInt(0)),
                publicClient
                  .readContract({
                    address: feedAddr as Address,
                    abi: AGGREGATOR_V3_ABI,
                    functionName: 'isMarketOpen',
                  })
                  .catch(() => marketSchedule.isOpen),
              ]);
              const feedSpot = Number(roundData[1]) / 1e8;
              if (feedSpot > 0) {
                spotUsd = feedSpot;
                totalReturnUsd = trRaw > BigInt(0) ? Number(trRaw) / 1e8 : spotUsd * mult;
              }
              isMarketOpen = Boolean(feedOpen);
              marketStatusNote = isMarketOpen ? 'Chainlink Feed Active' : 'Equity Market Closed (Feed Paused)';
            } catch {}
          }

          const configured = Boolean(curveCfg[2]);
          const initShares = configured
            ? Number(formatUnits(curveCfg[0], 18))
            : stock.defaultInitialVirtualShares;
          const targetShares = configured
            ? Number(formatUnits(curveCfg[1], 18))
            : stock.defaultTargetShares;

          return {
            symbol: stock.symbol,
            poolReady: poolRes,
            threshold: {
              initialVirtualShares: initShares,
              targetShares,
              multiplier: mult,
              spotUsd,
              totalReturnUsd,
              isMarketOpen,
              marketStatusNote,
            } satisfies StockCurveThreshold,
          };
        })
      );

      const nextPoolReady: Record<string, boolean> = {};
      const nextStockStates: Record<string, StockCurveThreshold> = {};
      perStockResults.forEach((item) => {
        nextPoolReady[item.symbol] = item.poolReady;
        nextStockStates[item.symbol] = item.threshold;
      });
      setEthStockPoolReady(nextPoolReady);
      setStockStates(nextStockStates);

      if (activeUserOnSepolia) {
        const [nativeBalRaw, ...stockBalResults] = await Promise.all([
          publicClient.getBalance({ address: activeUserOnSepolia }).catch(() => BigInt(0)),
          ...VERIFIED_B20_STOCKS.map((stock) =>
            publicClient
              .readContract({
                address: stock.address[baseSepolia.id],
                abi: STOCK_ABI,
                functionName: 'balanceOf',
                args: [activeUserOnSepolia],
              })
              .catch(() => BigInt(0))
          ),
        ]);
        setEthBalance(Number(formatUnits(nativeBalRaw, 18)));
        const nextStockBalances: Record<string, number> = {};
        VERIFIED_B20_STOCKS.forEach((stock, idx) => {
          nextStockBalances[stock.symbol] = Number(formatUnits(stockBalResults[idx], 18));
        });
        setStockBalances(nextStockBalances);
      } else {
        setEthBalance(0);
        setStockBalances(DEFAULT_STOCK_BALANCES);
      }

      // 2. Read live protocol fee settings & all launched tokens from BulldotFactory
      const [feeBpsRaw, feeRecipRaw, tokenCountRaw] = await Promise.all([
        publicClient
          .readContract({
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'protocolFeeBps',
          })
          .catch(() => BigInt(MAX_TREASURY_FEE_BPS)),
        publicClient
          .readContract({
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'protocolFeeRecipient',
          })
          .catch(() => TESTNET_TREASURY_ADDRESS as Address),
        publicClient
          .readContract({
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'allTokensCount',
          })
          .catch(() => BigInt(0)),
      ]);

      setTreasuryFeeBps(Number(feeBpsRaw));
      setTreasuryFeeRecipient(feeRecipRaw);

      const totalTokens = Number(tokenCountRaw);
      if (totalTokens === 0) {
        setCommunityTokens([]);
        setTokenBalances({});
        setIsLoadingPools(false);
        return;
      }

      const tokenAddresses = await Promise.all(
        Array.from({ length: totalTokens }, (_, idx) =>
          publicClient.readContract({
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'allLaunchedTokens',
            args: [BigInt(totalTokens - 1 - idx)],
          })
        )
      );

      const curveAddresses = await Promise.all(
        tokenAddresses.map((tokenAddr) =>
          publicClient.readContract({
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'tokenToCurve',
            args: [tokenAddr],
          })
        )
      );

      const latestBlock = await publicClient.getBlockNumber().catch(() => sepoliaConfig.deploymentBlock);
      const safeLogFromBlock =
        latestBlock > sepoliaConfig.deploymentBlock + BigInt(9000)
          ? latestBlock - BigInt(9000)
          : sepoliaConfig.deploymentBlock;

      let instantLogs: any[] = [];
      if (curveAddresses.some((c) => c === zeroAddress)) {
        try {
          instantLogs = await publicClient.getLogs({
            address: sepoliaConfig.factory,
            event: FACTORY_ABI[1],
            fromBlock: safeLogFromBlock,
            toBlock: latestBlock,
          });
        } catch {}
      }

      const nextTokenBalances: Record<string, number> = {};

      const pairs = await Promise.all(
        tokenAddresses.map(async (tokenAddr, idx): Promise<TokenPair | null> => {
          const curveAddr = curveAddresses[idx];
          try {
            const [name, symbol, userBalRaw, vaultFeeRecipient, vaultManager] = await Promise.all([
              publicClient.readContract({ address: tokenAddr, abi: ERC20_ABI, functionName: 'name' }),
              publicClient.readContract({ address: tokenAddr, abi: ERC20_ABI, functionName: 'symbol' }),
              activeUserOnSepolia
                ? publicClient
                    .readContract({
                      address: tokenAddr,
                      abi: ERC20_ABI,
                      functionName: 'balanceOf',
                      args: [activeUserOnSepolia],
                    })
                    .catch(() => BigInt(0))
                : Promise.resolve(BigInt(0)),
              publicClient
                .readContract({
                  address: sepoliaConfig.feeVault,
                  abi: FEE_VAULT_ABI,
                  functionName: 'feeRecipients',
                  args: [tokenAddr],
                })
                .catch(() => zeroAddress),
              publicClient
                .readContract({
                  address: sepoliaConfig.feeVault,
                  abi: FEE_VAULT_ABI,
                  functionName: 'tokenManagers',
                  args: [tokenAddr],
                })
                .catch(() => zeroAddress),
            ]);

            nextTokenBalances[symbol] = Number(formatUnits(userBalRaw, 18));

            let pairedStockAddr: Address = VERIFIED_B20_STOCKS[0].address[baseSepolia.id];
            let creator = zeroAddress as Address;
            let feeRecipient = vaultFeeRecipient;
            let creatorFeeBps = 100;
            let b20Reserve = 0;
            let tokenReserve = 1_000_000_000;
            let sharesAccumulated = 0;
            let initialVirtualShares = 30;
            let targetShares = 50;
            let isGraduated = false;
            let ratePerStock = 35_766_667;
            let maxWalletTokens = 0;
            let maxWalletBps = 0;
            let mode: 'CURVE' | 'INSTANT' | 'GRADUATED' = 'CURVE';
            let volumeB20 = 0;
            let pricePoints: PricePoint[] = [];
            let hasActiveLiquidity = true;
            let pendingGraduation = false;
            let pendingInstantPool = false;

            if (curveAddr !== zeroAddress) {
              const [
                stockAddr,
                curveCreator,
                curveFeeBpsRaw,
                curveMaxWalletRaw,
                liquidityData,
                initVirtRaw,
                pendingGradRaw,
              ] = await Promise.all([
                publicClient.readContract({
                  address: curveAddr,
                  abi: BONDING_CURVE_ABI,
                  functionName: 'b20Stock',
                }),
                publicClient.readContract({
                  address: curveAddr,
                  abi: BONDING_CURVE_ABI,
                  functionName: 'creator',
                }),
                publicClient.readContract({
                  address: curveAddr,
                  abi: BONDING_CURVE_ABI,
                  functionName: 'creatorFeeBps',
                }),
                publicClient.readContract({
                  address: curveAddr,
                  abi: BONDING_CURVE_ABI,
                  functionName: 'maxWalletTokens',
                }),
                publicClient.readContract({
                  address: curveAddr,
                  abi: BONDING_CURVE_ABI,
                  functionName: 'getPoolLiquidity',
                }),
                publicClient
                  .readContract({
                    address: curveAddr,
                    abi: BONDING_CURVE_ABI,
                    functionName: 'initialVirtualShares',
                  })
                  .catch(() => BigInt(0)),
                publicClient
                  .readContract({
                    address: curveAddr,
                    abi: BONDING_CURVE_ABI,
                    functionName: 'pendingGraduation',
                  })
                  .catch(() => false),
              ]);

              pendingGraduation = Boolean(pendingGradRaw);

              pairedStockAddr = stockAddr;
              creator = curveCreator;
              creatorFeeBps = Number(curveFeeBpsRaw);
              maxWalletTokens = Number(formatUnits(curveMaxWalletRaw, 18));
              maxWalletBps = Math.round((maxWalletTokens / 800_000_000) * 10_000);

              const [rawB20Bal, tokenBal, virtualB20, virtualTokens, sharesAcc, targetSh, grad] =
                liquidityData;
              b20Reserve = Number(formatUnits(rawB20Bal, 18));
              tokenReserve = Number(formatUnits(tokenBal, 18));
              sharesAccumulated = Number(formatUnits(sharesAcc, 18));
              targetShares = Number(formatUnits(targetSh, 18));
              initialVirtualShares =
                initVirtRaw > BigInt(0) ? Number(formatUnits(initVirtRaw, 18)) : 30;
              isGraduated = grad;
              mode = grad ? 'GRADUATED' : 'CURVE';

              const vB20Num = Number(formatUnits(virtualB20, 18));
              const vTokNum = Number(formatUnits(virtualTokens, 18));
              if (vB20Num > 0 && vTokNum > 0) {
                ratePerStock = vTokNum / vB20Num;
              }
              if (grad) {
                const v4Res = await readV4TokenStockReservesDirect(
                  publicClient,
                  sepoliaConfig.poolManager,
                  tokenAddr,
                  pairedStockAddr
                ).catch(() => ({
                  sqrtPriceX96: BigInt(0),
                  liquidity: BigInt(0),
                  virtualToken: BigInt(0),
                  virtualStock: BigInt(0),
                }));
                hasActiveLiquidity = v4Res.liquidity > BigInt(0);
                if (hasActiveLiquidity) {
                  b20Reserve = Number(formatUnits(v4Res.virtualStock, 18));
                  tokenReserve = Number(formatUnits(v4Res.virtualToken, 18));
                  if (b20Reserve > 0) ratePerStock = tokenReserve / b20Reserve;
                }
              }
            } else {
              mode = 'INSTANT';
              isGraduated = true;

              const [directStock, instantPendingRaw] = await Promise.all([
                publicClient
                  .readContract({
                    address: sepoliaConfig.factory,
                    abi: FACTORY_ABI,
                    functionName: 'tokenToStock',
                    args: [tokenAddr],
                  })
                  .catch(() => zeroAddress),
                publicClient
                  .readContract({
                    address: sepoliaConfig.factory,
                    abi: FACTORY_ABI,
                    functionName: 'pendingInstantPool',
                    args: [tokenAddr],
                  })
                  .catch(() => false),
              ]);
              pendingInstantPool = Boolean(instantPendingRaw);

              if (directStock && directStock !== zeroAddress) {
                pairedStockAddr = directStock;
              } else {
                const match = instantLogs.find(
                  (l) => l.args?.token?.toLowerCase() === tokenAddr.toLowerCase()
                );
                if (match?.args) {
                  pairedStockAddr = match.args.b20Stock;
                  creator = match.args.creator;
                  if (feeRecipient === zeroAddress) feeRecipient = match.args.feeRecipient;
                  creatorFeeBps = Number(match.args.creatorFeeBps || 0);
                  b20Reserve = Number(formatUnits(match.args.initialB20Amount || BigInt(0), 18));
                  tokenReserve = Number(formatUnits(match.args.initialTokenAmount || BigInt(0), 18));
                  if (b20Reserve > 0) ratePerStock = tokenReserve / b20Reserve;
                  sharesAccumulated = b20Reserve;
                } else {
                  const candidates = await Promise.all(
                    VERIFIED_B20_STOCKS.map((s) =>
                      readV4TokenStockReservesDirect(
                        publicClient,
                        sepoliaConfig.poolManager,
                        tokenAddr,
                        s.address[baseSepolia.id]
                      )
                        .then((r) => ({ addr: s.address[baseSepolia.id], res: r }))
                        .catch(() => ({
                          addr: s.address[baseSepolia.id],
                          res: {
                            sqrtPriceX96: BigInt(0),
                            liquidity: BigInt(0),
                            virtualToken: BigInt(0),
                            virtualStock: BigInt(0),
                          },
                        }))
                    )
                  );
                  const foundPool = candidates.find((c) => c.res.sqrtPriceX96 > BigInt(0));
                  if (foundPool) pairedStockAddr = foundPool.addr;
                }
              }

              const v4Res = await readV4TokenStockReservesDirect(
                publicClient,
                sepoliaConfig.poolManager,
                tokenAddr,
                pairedStockAddr
              ).catch(() => ({
                sqrtPriceX96: BigInt(0),
                liquidity: BigInt(0),
                virtualToken: BigInt(0),
                virtualStock: BigInt(0),
              }));
              hasActiveLiquidity = v4Res.liquidity > BigInt(0);
              if (hasActiveLiquidity) {
                b20Reserve = Number(formatUnits(v4Res.virtualStock, 18));
                tokenReserve = Number(formatUnits(v4Res.virtualToken, 18));
                sharesAccumulated = b20Reserve;
                if (b20Reserve > 0) ratePerStock = tokenReserve / b20Reserve;
              }
            }

            const matchedStock =
              VERIFIED_B20_STOCKS.find(
                (s) => s.address[baseSepolia.id].toLowerCase() === pairedStockAddr.toLowerCase()
              ) || VERIFIED_B20_STOCKS[0];

            const liveStockState = nextStockStates[matchedStock.symbol] || {
              initialVirtualShares: matchedStock.defaultInitialVirtualShares,
              targetShares: matchedStock.defaultTargetShares,
              multiplier: 1,
              spotUsd: matchedStock.referencePriceUsd,
              totalReturnUsd: matchedStock.referencePriceUsd,
              isMarketOpen: marketSchedule.isOpen,
              marketStatusNote: marketSchedule.label,
            };

            const [feeMetrics, treasuryMetrics] = await Promise.all([
              publicClient
                .readContract({
                  address: sepoliaConfig.feeVault,
                  abi: FEE_VAULT_ABI,
                  functionName: 'getFeeMetrics',
                  args: [tokenAddr, pairedStockAddr],
                })
                .catch(() => [BigInt(0), BigInt(0), BigInt(0), BigInt(0), BigInt(1e18)] as const),
              publicClient
                .readContract({
                  address: sepoliaConfig.feeVault,
                  abi: FEE_VAULT_ABI,
                  functionName: 'getCommunityTreasuryMetrics',
                  args: [tokenAddr, pairedStockAddr],
                })
                .catch(() => null),
            ]);

            const totalReceived = Number(formatUnits(feeMetrics[0], 18));
            const rawClaimed = Number(formatUnits(feeMetrics[2], 18));
            const pendingRaw = Number(formatUnits(feeMetrics[3], 18));
            const multFromVault = Number(formatUnits(feeMetrics[4], 18));
            const stockMultiplier = multFromVault > 0 ? multFromVault : liveStockState.multiplier;
            const isDead = feeRecipient.toLowerCase() === DEAD_ADDRESS.toLowerCase();

            const treasuryAddress = treasuryMetrics ? treasuryMetrics[0] : isDead ? DEAD_ADDRESS : zeroAddress;
            const treasuryShareBps = treasuryMetrics ? Number(treasuryMetrics[1]) : isDead ? 10_000 : 0;
            const treasuryFeesRaw = treasuryMetrics
              ? Number(formatUnits(treasuryMetrics[2], 18))
              : isDead
              ? totalReceived
              : 0;
            const treasuryPendingRaw = treasuryMetrics
              ? Number(formatUnits(treasuryMetrics[4], 18))
              : isDead
              ? pendingRaw
              : 0;
            const treasuryPurchasedRaw = treasuryMetrics
              ? Number(formatUnits(treasuryMetrics[5], 18))
              : isDead
              ? rawClaimed
              : 0;
            const treasuryPurchasedShares = treasuryMetrics
              ? Number(formatUnits(treasuryMetrics[6], 18))
              : isDead
              ? rawClaimed / Math.max(1e-9, stockMultiplier)
              : 0;
            const treasuryPurchaseCount = treasuryMetrics ? Number(treasuryMetrics[7]) : isDead && rawClaimed > 0 ? 1 : 0;

            const spotPriceB20 = ratePerStock > 0 ? 1 / ratePerStock : 0;
            const spotPriceUsd = spotPriceB20 * liveStockState.spotUsd;

            if (curveAddr !== zeroAddress) {
              try {
                const [buyLogs, sellLogs] = await Promise.all([
                  publicClient.getLogs({
                    address: curveAddr,
                    event: BONDING_CURVE_ABI[0],
                    fromBlock: safeLogFromBlock,
                    toBlock: latestBlock,
                  }),
                  publicClient.getLogs({
                    address: curveAddr,
                    event: BONDING_CURVE_ABI[1],
                    fromBlock: safeLogFromBlock,
                    toBlock: latestBlock,
                  }),
                ]);

                const combined = [
                  ...buyLogs.map((l) => ({
                    blockNumber: l.blockNumber || BigInt(0),
                    b20Vol: Number(formatUnits((l.args as any)?.b20AmountIn || BigInt(0), 18)),
                    tokVol: Number(formatUnits((l.args as any)?.tokensOut || BigInt(0), 18)),
                  })),
                  ...sellLogs.map((l) => ({
                    blockNumber: l.blockNumber || BigInt(0),
                    b20Vol: Number(formatUnits((l.args as any)?.b20Out || BigInt(0), 18)),
                    tokVol: Number(formatUnits((l.args as any)?.tokenAmountIn || BigInt(0), 18)),
                  })),
                ].sort((a, b) => Number(a.blockNumber - b.blockNumber));

                volumeB20 = combined.reduce((acc, ev) => acc + ev.b20Vol, 0);

                if (combined.length > 0) {
                  pricePoints = combined.map((ev, i) => {
                    const tradePriceB20 = ev.tokVol > 0 ? ev.b20Vol / ev.tokVol : spotPriceB20;
                    return {
                      time: i === combined.length - 1 ? 'Now' : `Block #${ev.blockNumber.toString().slice(-4)}`,
                      priceB20: tradePriceB20,
                      priceUsd: tradePriceB20 * liveStockState.spotUsd,
                    };
                  });
                }
              } catch {}
            }

            if (pricePoints.length === 0) {
              pricePoints = [
                { time: 'Launch', priceB20: spotPriceB20, priceUsd: spotPriceUsd },
                { time: 'Now', priceB20: spotPriceB20, priceUsd: spotPriceUsd },
              ];
            } else if (pricePoints.length === 1) {
              pricePoints.push({ time: 'Now', priceB20: spotPriceB20, priceUsd: spotPriceUsd });
            }

            return {
              tokenAddress: tokenAddr,
              curveAddress: curveAddr,
              pairedStockAddress: pairedStockAddr,
              name,
              symbol,
              pairedStockSymbol: matchedStock.symbol,
              isGraduated,
              ratePerStock,
              stockPriceUsd: liveStockState.spotUsd,
              stockMultiplier,
              equitySpotUsd: liveStockState.spotUsd,
              equityTotalReturnUsd: liveStockState.totalReturnUsd,
              isMarketOpen: liveStockState.isMarketOpen,
              marketStatusNote: liveStockState.marketStatusNote,
              b20Reserve,
              tokenReserve,
              creatorFeeBps,
              mode,
              sharesAccumulated,
              initialVirtualShares,
              targetShares,
              graduationTargetUsd: targetShares * liveStockState.spotUsd,
              maxWalletBps,
              maxWalletTokens,
              creatorAddress: creator,
              feeRecipient,
              tokenManager: vaultManager,
              isManagerRenounced: vaultManager === zeroAddress,
              isTreasuryRedirected: isDead || treasuryShareBps > 0,
              hasActiveLiquidity,
              pendingGraduation,
              pendingInstantPool,
              claimableRawFees: pendingRaw,
              totalCollectedRawFees: totalReceived,
              treasuryBurnedShares: isDead ? rawClaimed : treasuryPurchasedShares,
              treasuryAddress,
              treasuryShareBps,
              treasuryFeesRaw,
              treasuryPendingRaw,
              treasuryPurchasedRaw,
              treasuryPurchasedShares,
              treasuryPurchaseCount,
              volumeB20,
              pricePoints,
            };
          } catch (err) {
            console.error(`Failed loading token ${tokenAddr}:`, err);
            return null;
          }
        })
      );

      setTokenBalances(nextTokenBalances);
      setCommunityTokens(pairs.filter((p): p is TokenPair => p !== null));
    } catch (err) {
      console.error('Failed refreshing Base Sepolia state:', err);
    } finally {
      setIsLoadingPools(false);
    }
  }, [publicClient, isConnected, address, chainId, isMainnet, isMainnetPaused, sepoliaConfig]);

  useEffect(() => {
    refreshProtocolState();
    const interval = setInterval(() => {
      refreshProtocolState();
    }, 15_000);
    return () => clearInterval(interval);
  }, [refreshProtocolState]);

  const claimFaucet = async (stockSymbol: string = 'bCOIN'): Promise<string> => {
    await ensureSepoliaWallet();
    const stock = VERIFIED_B20_STOCKS.find((s) => s.symbol === stockSymbol);
    if (!stock) throw new Error(`Unknown stock symbol: ${stockSymbol}`);

    try {
      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: stock.address[baseSepolia.id],
        abi: STOCK_ABI,
        functionName: 'faucet',
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();

      setFaucetTxHash(hash);
      setFaucetSuccessMsg(
        `Verified on Base Sepolia! Minted +100 ${stockSymbol} on-chain. Tx: ${hash.slice(0, 10)}...${hash.slice(-6)}`
      );
      setTimeout(() => {
        setFaucetSuccessMsg(null);
        setFaucetTxHash(null);
      }, 10_000);
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const clearFaucetMsg = () => {
    setFaucetSuccessMsg(null);
    setFaucetTxHash(null);
  };

  // Unified Pre-Trade Fee & Output Quote (uses V3 getDetailedQuote with deterministic V2 fallback breakdown)
  const getSwapQuote = async (
    tokenAddress: Address,
    stockAddress: Address,
    amountHuman: string,
    isTokenToStock: boolean,
    useEthRoute: boolean = false
  ): Promise<SwapQuoteResult> => {
    const emptyQuote: SwapQuoteResult = {
      amountOutWei: BigInt(0),
      amountOut: 0,
      intermediateStockOut: 0,
      feeWei: BigInt(0),
      fee: 0,
      creatorFee: 0,
      protocolFee: 0,
      poolFee: 0,
      ethHopFee: 0,
      priceImpactBps: 0,
    };
    if (!publicClient || !tokenAddress) return emptyQuote;
    const amountWei = toWeiSafe(amountHuman);
    if (amountWei === BigInt(0)) return emptyQuote;

    const tokenMeta = communityTokens.find(
      (t) => t.tokenAddress.toLowerCase() === tokenAddress.toLowerCase()
    );
    if (tokenMeta && tokenMeta.hasActiveLiquidity === false) {
      return emptyQuote;
    }

    // 1. Try V3 BulldotRouter.getDetailedQuote first
    try {
      const detailed = await publicClient.readContract({
        address: sepoliaConfig.router,
        abi: ROUTER_ABI,
        functionName: 'getDetailedQuote',
        args: [tokenAddress, stockAddress, amountWei, isTokenToStock, useEthRoute],
      });
      return {
        amountOutWei: detailed.amountOut,
        amountOut: Number(formatUnits(detailed.amountOut, 18)),
        intermediateStockOut: Number(formatUnits(detailed.intermediateStockOut, 18)),
        feeWei: detailed.totalFeeB20,
        fee: Number(formatUnits(detailed.totalFeeB20, 18)),
        creatorFee: Number(formatUnits(detailed.creatorFeeB20, 18)),
        protocolFee: Number(formatUnits(detailed.protocolFeeB20, 18)),
        poolFee: Number(formatUnits(detailed.poolFeeB20, 18)),
        ethHopFee: Number(formatUnits(detailed.ethHopFeeB20, 18)),
        priceImpactBps: Number(detailed.priceImpactBps),
      };
    } catch {
      // Fall through cleanly to V2 router compatibility
    }

    try {
      const ethCfg = await publicClient
        .readContract({
          address: sepoliaConfig.router,
          abi: ROUTER_ABI,
          functionName: 'ethPoolConfigs',
          args: [stockAddress],
        })
        .catch(() => [500, 10, false] as const);
      const ethPoolFeeRate = (ethCfg[2] ? Number(ethCfg[0]) : 3000) / 1_000_000;

      const cBps = tokenMeta?.creatorFeeBps ?? 100;
      const pBps = tokenMeta?.isGraduated ? 0 : treasuryFeeBps;
      const isCurve = tokenMeta ? !tokenMeta.isGraduated : true;

      if (useEthRoute) {
        const [outWei, estStockWei, feeWei, priceImpactBpsRaw] = await publicClient.readContract({
          address: sepoliaConfig.router,
          abi: ROUTER_ABI,
          functionName: isTokenToStock ? 'getQuoteTokensToEth' : 'getQuoteEthToTokens',
          args: [tokenAddress, stockAddress, amountWei],
        });
        const interStock = Number(formatUnits(estStockWei, 18));
        const totalFee = Number(formatUnits(feeWei, 18));
        const ethHopFee = interStock * ethPoolFeeRate;
        const remainingFee = Math.max(0, totalFee - ethHopFee);
        let creatorFee = 0;
        let protocolFee = 0;
        let poolFee = 0;
        if (isCurve && cBps + pBps > 0) {
          protocolFee = remainingFee * (pBps / (cBps + pBps));
          creatorFee = remainingFee - protocolFee;
        } else {
          poolFee = remainingFee;
        }

        return {
          amountOutWei: outWei,
          amountOut: Number(formatUnits(outWei, 18)),
          intermediateStockOut: interStock,
          feeWei,
          fee: totalFee,
          creatorFee,
          protocolFee,
          poolFee,
          ethHopFee,
          priceImpactBps: Number(priceImpactBpsRaw),
        };
      }

      const [amountOutWei, feeWei, priceImpactBpsRaw] = await publicClient.readContract({
        address: sepoliaConfig.router,
        abi: ROUTER_ABI,
        functionName: 'getQuote',
        args: [tokenAddress, amountWei, isTokenToStock],
      });
      const totalFee = Number(formatUnits(feeWei, 18));
      let creatorFee = 0;
      let protocolFee = 0;
      let poolFee = 0;
      if (isCurve && cBps + pBps > 0) {
        protocolFee = totalFee * (pBps / (cBps + pBps));
        creatorFee = totalFee - protocolFee;
      } else {
        poolFee = totalFee;
      }

      return {
        amountOutWei,
        amountOut: Number(formatUnits(amountOutWei, 18)),
        intermediateStockOut: 0,
        feeWei,
        fee: totalFee,
        creatorFee,
        protocolFee,
        poolFee,
        ethHopFee: 0,
        priceImpactBps: Number(priceImpactBpsRaw),
      };
    } catch {
      return emptyQuote;
    }
  };

  const executeApproval = async (assetAddress: Address, amountHuman: string): Promise<string> => {
    await ensureSepoliaWallet();
    if (assetAddress === zeroAddress) {
      return 'NATIVE_ETH_NO_APPROVAL';
    }
    const amountWei = toWeiSafe(amountHuman);
    if (amountWei === BigInt(0)) throw new Error('Invalid approval amount.');

    try {
      const currentAllowance = await publicClient!.readContract({
        address: assetAddress,
        abi: ERC20_ABI,
        functionName: 'allowance',
        args: [address!, sepoliaConfig.router],
      });

      if (currentAllowance >= amountWei) {
        return 'ALREADY_APPROVED';
      }

      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: assetAddress,
        abi: ERC20_ABI,
        functionName: 'approve',
        args: [sepoliaConfig.router, amountWei],
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeSwap = async ({
    tokenAddress,
    stockAddress,
    fromAmount,
    minAmountOutWei,
    isTokenToStock,
    useEthRoute = false,
  }: {
    tokenAddress: Address;
    stockAddress: Address;
    fromAmount: string;
    minAmountOutWei: bigint;
    isTokenToStock: boolean;
    useEthRoute?: boolean;
  }): Promise<string> => {
    await ensureSepoliaWallet();
    const amountInWei = toWeiSafe(fromAmount);
    if (amountInWei === BigInt(0)) throw new Error('Invalid trade amount.');

    const deadline = BigInt(Math.floor(Date.now() / 1000) + 1200);

    try {
      let hash: `0x${string}`;

      if (useEthRoute && !isTokenToStock) {
        hash = await writeContractAsync({
          chainId: baseSepolia.id,
          address: sepoliaConfig.router,
          abi: ROUTER_ABI,
          functionName: 'swapEthForTokens',
          args: [tokenAddress, stockAddress, minAmountOutWei, address!, deadline],
          value: amountInWei,
        });
      } else if (useEthRoute && isTokenToStock) {
        hash = await writeContractAsync({
          chainId: baseSepolia.id,
          address: sepoliaConfig.router,
          abi: ROUTER_ABI,
          functionName: 'swapTokensForEth',
          args: [tokenAddress, stockAddress, amountInWei, minAmountOutWei, address!, deadline],
        });
      } else {
        hash = await writeContractAsync({
          chainId: baseSepolia.id,
          address: sepoliaConfig.router,
          abi: ROUTER_ABI,
          functionName: isTokenToStock ? 'swapTokensForB20' : 'swapB20ForTokens',
          args: [tokenAddress, stockAddress, amountInWei, minAmountOutWei, address!, deadline],
        });
      }

      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeLaunch = async ({
    name,
    symbol,
    stockSymbol,
    mode,
    initialDeposit,
    creatorFeeBps,
    antiDumpMode,
    feeDestination,
    customRecipient,
    treasuryShareBps = 0,
  }: {
    name: string;
    symbol: string;
    stockSymbol: string;
    mode: 'CURVE' | 'INSTANT';
    initialDeposit: number;
    creatorFeeBps: number;
    antiDumpMode: string;
    feeDestination: 'CREATOR' | 'STOCK_TREASURY' | 'CUSTOM';
    customRecipient?: string;
    treasuryShareBps?: number;
  }): Promise<{ txHash: string; token: TokenPair }> => {
    await ensureSepoliaWallet();

    const selectedStock = VERIFIED_B20_STOCKS.find((s) => s.symbol === stockSymbol);
    if (!selectedStock) throw new Error(`Invalid stock selected: ${stockSymbol}`);
    const stockAddress = selectedStock.address[baseSepolia.id];
    const stockCfg = stockStates[selectedStock.symbol];
    const marketSchedule = getUsEquityMarketStatus();

    let recipient: Address = address!;
    let treasuryAddr: Address = DEAD_ADDRESS;
    if (feeDestination === 'STOCK_TREASURY') {
      recipient = treasuryShareBps > 0 && treasuryShareBps < 10_000 ? address! : DEAD_ADDRESS;
      treasuryAddr = DEAD_ADDRESS;
    } else if (feeDestination === 'CUSTOM') {
      if (!customRecipient || !isAddress(customRecipient)) {
        throw new Error('Please enter a valid 0x Ethereum address for the recipient / treasury.');
      }
      recipient = customRecipient as Address;
      treasuryAddr = customRecipient as Address;
    }

    try {
      let hash: `0x${string}`;

      if (mode === 'CURVE') {
        const maxWalletBps = antiDumpMode === '2%' ? 200 : antiDumpMode === '1%' ? 100 : 0;
        const curveParams = {
          name: name.trim(),
          symbol: symbol.trim().toUpperCase(),
          b20Stock: stockAddress,
          feeRecipient: recipient,
          creatorFeeBps,
          maxWalletBps,
        };

        if (treasuryShareBps > 0 && treasuryShareBps < 10_000) {
          // Test if Factory supports atomic V3 split treasury before opening wallet prompt
          const canSplit = await publicClient!
            .simulateContract({
              account: address!,
              address: sepoliaConfig.factory,
              abi: FACTORY_ABI,
              functionName: 'createBondingCurveWithTreasury',
              args: [curveParams, treasuryAddr, treasuryShareBps],
            })
            .then(() => true)
            .catch(() => false);

          if (canSplit) {
            hash = await writeContractAsync({
              chainId: baseSepolia.id,
              address: sepoliaConfig.factory,
              abi: FACTORY_ABI,
              functionName: 'createBondingCurveWithTreasury',
              args: [curveParams, treasuryAddr, treasuryShareBps],
            });
          } else {
            throw new Error(
              'Partial Treasury Split (<100%) is unavailable on this Factory deployment. Set Treasury Share to 100% Burn Redirect or 0%.'
            );
          }
        } else {
          hash = await writeContractAsync({
            chainId: baseSepolia.id,
            address: sepoliaConfig.factory,
            abi: FACTORY_ABI,
            functionName: 'createBondingCurve',
            args: [curveParams],
          });
        }
      } else {
        const depositWei = toWeiSafe(initialDeposit);
        if (depositWei === BigInt(0)) {
          throw new Error('Instant pool launch requires a non-zero equity deposit.');
        }

        const factoryAllowance = await publicClient!.readContract({
          address: stockAddress,
          abi: ERC20_ABI,
          functionName: 'allowance',
          args: [address!, sepoliaConfig.factory],
        });

        if (factoryAllowance < depositWei) {
          const approveHash = await writeContractAsync({
            chainId: baseSepolia.id,
            address: stockAddress,
            abi: ERC20_ABI,
            functionName: 'approve',
            args: [sepoliaConfig.factory, depositWei],
          });
          await publicClient!.waitForTransactionReceipt({ hash: approveHash });
        }

        hash = await writeContractAsync({
          chainId: baseSepolia.id,
          address: sepoliaConfig.factory,
          abi: FACTORY_ABI,
          functionName: 'createInstantPool',
          args: [
            {
              name: name.trim(),
              symbol: symbol.trim().toUpperCase(),
              b20Stock: stockAddress,
              b20Amount: depositWei,
              feeRecipient: recipient,
              creatorFeeBps,
            },
          ],
        });
      }

      const receipt = await publicClient!.waitForTransactionReceipt({ hash });

      let launchedTokenAddr: Address = zeroAddress;
      let launchedCurveAddr: Address = zeroAddress;
      for (const log of receipt.logs) {
        if (log.address.toLowerCase() !== sepoliaConfig.factory.toLowerCase()) continue;
        try {
          const decoded = decodeEventLog({
            abi: FACTORY_ABI,
            data: log.data,
            topics: log.topics,
          });
          if (decoded.eventName === 'BondingCurveLaunched') {
            launchedTokenAddr = (decoded.args as any).token;
            launchedCurveAddr = (decoded.args as any).curve;
            break;
          } else if (decoded.eventName === 'InstantPoolLaunched') {
            launchedTokenAddr = (decoded.args as any).token;
            break;
          }
        } catch {}
      }

      await refreshProtocolState();

      const fallbackToken: TokenPair = {
        tokenAddress: launchedTokenAddr,
        curveAddress: launchedCurveAddr,
        pairedStockAddress: stockAddress,
        name: name.trim(),
        symbol: symbol.trim().toUpperCase(),
        pairedStockSymbol: stockSymbol,
        isGraduated: mode === 'INSTANT',
        ratePerStock: mode === 'INSTANT' ? 1_000_000_000 / Math.max(1e-9, initialDeposit) : 35_766_667,
        stockPriceUsd: stockCfg?.spotUsd || selectedStock.referencePriceUsd,
        stockMultiplier: stockCfg?.multiplier || 1,
        equitySpotUsd: stockCfg?.spotUsd || selectedStock.referencePriceUsd,
        equityTotalReturnUsd: stockCfg?.totalReturnUsd || selectedStock.referencePriceUsd,
        isMarketOpen: stockCfg?.isMarketOpen ?? marketSchedule.isOpen,
        marketStatusNote: stockCfg?.marketStatusNote || marketSchedule.label,
        b20Reserve: mode === 'INSTANT' ? initialDeposit : 0,
        tokenReserve: 1_000_000_000,
        creatorFeeBps,
        mode: mode === 'INSTANT' ? 'INSTANT' : 'CURVE',
        sharesAccumulated: mode === 'INSTANT' ? initialDeposit : 0,
        initialVirtualShares: stockCfg?.initialVirtualShares || selectedStock.defaultInitialVirtualShares,
        targetShares: stockCfg?.targetShares || selectedStock.defaultTargetShares,
        graduationTargetUsd:
          (stockCfg?.targetShares || selectedStock.defaultTargetShares) *
          (stockCfg?.spotUsd || selectedStock.referencePriceUsd),
        maxWalletBps: antiDumpMode === '2%' ? 200 : antiDumpMode === '1%' ? 100 : 0,
        creatorAddress: address,
        feeRecipient: recipient,
        tokenManager: address,
        isManagerRenounced: false,
        isTreasuryRedirected:
          recipient.toLowerCase() === DEAD_ADDRESS.toLowerCase() || treasuryShareBps > 0,
        claimableRawFees: 0,
        totalCollectedRawFees: 0,
        treasuryBurnedShares: 0,
        treasuryAddress: treasuryShareBps > 0 ? treasuryAddr : zeroAddress,
        treasuryShareBps,
        treasuryFeesRaw: 0,
        treasuryPendingRaw: 0,
        treasuryPurchasedRaw: 0,
        treasuryPurchasedShares: 0,
        treasuryPurchaseCount: 0,
        volumeB20: 0,
        pricePoints: [],
      };

      return { txHash: hash, token: fallbackToken };
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const resolveToken = (tokenIdentifier: string): TokenPair => {
    const found = communityTokens.find(
      (t) =>
        t.tokenAddress.toLowerCase() === tokenIdentifier.toLowerCase() ||
        t.symbol.toUpperCase() === tokenIdentifier.toUpperCase()
    );
    if (!found) throw new Error('Token pool not found on-chain.');
    return found;
  };

  const executeClaimFees = async (tokenIdentifier: string): Promise<string> => {
    await ensureSepoliaWallet();
    const token = resolveToken(tokenIdentifier);
    try {
      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: sepoliaConfig.feeVault,
        abi: FEE_VAULT_ABI,
        functionName: 'claimFees',
        args: [token.tokenAddress, token.pairedStockAddress],
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeBurnFeesToTreasury = executeClaimFees;

  const executeSettleTreasury = async (tokenIdentifier: string): Promise<string> => {
    await ensureSepoliaWallet();
    const token = resolveToken(tokenIdentifier);
    try {
      const canSettleV3 = await publicClient!
        .simulateContract({
          account: address!,
          address: sepoliaConfig.feeVault,
          abi: FEE_VAULT_ABI,
          functionName: 'settleTreasuryAllocation',
          args: [token.tokenAddress, token.pairedStockAddress],
        })
        .then(() => true)
        .catch(() => false);

      const hash = canSettleV3
        ? await writeContractAsync({
            chainId: baseSepolia.id,
            address: sepoliaConfig.feeVault,
            abi: FEE_VAULT_ABI,
            functionName: 'settleTreasuryAllocation',
            args: [token.tokenAddress, token.pairedStockAddress],
          })
        : await writeContractAsync({
            chainId: baseSepolia.id,
            address: sepoliaConfig.feeVault,
            abi: FEE_VAULT_ABI,
            functionName: 'claimFees',
            args: [token.tokenAddress, token.pairedStockAddress],
          });

      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeContributeToTreasury = async (
    tokenIdentifier: string,
    rawAmount: string
  ): Promise<string> => {
    await ensureSepoliaWallet();
    const token = resolveToken(tokenIdentifier);
    const amountWei = toWeiSafe(rawAmount);
    if (amountWei === BigInt(0)) throw new Error('Enter a valid non-zero contribution amount.');

    try {
      const currentAllowance = await publicClient!.readContract({
        address: token.pairedStockAddress,
        abi: ERC20_ABI,
        functionName: 'allowance',
        args: [address!, sepoliaConfig.feeVault],
      });
      if (currentAllowance < amountWei) {
        const approveHash = await writeContractAsync({
          chainId: baseSepolia.id,
          address: token.pairedStockAddress,
          abi: ERC20_ABI,
          functionName: 'approve',
          args: [sepoliaConfig.feeVault, amountWei],
        });
        await publicClient!.waitForTransactionReceipt({ hash: approveHash });
      }

      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: sepoliaConfig.feeVault,
        abi: FEE_VAULT_ABI,
        functionName: 'contributeToStockTreasury',
        args: [token.tokenAddress, token.pairedStockAddress, amountWei],
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeRedirectFees = async (tokenIdentifier: string, newRecipient: string): Promise<string> => {
    await ensureSepoliaWallet();
    if (!isAddress(newRecipient)) {
      throw new Error('Please enter a valid 0x Ethereum address.');
    }
    const token = resolveToken(tokenIdentifier);
    try {
      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: sepoliaConfig.feeVault,
        abi: FEE_VAULT_ABI,
        functionName: 'redirectFeeRecipient',
        args: [token.tokenAddress, newRecipient as Address],
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeRenounceManagement = async (tokenIdentifier: string): Promise<string> => {
    await ensureSepoliaWallet();
    const token = resolveToken(tokenIdentifier);
    try {
      const hash = await writeContractAsync({
        chainId: baseSepolia.id,
        address: sepoliaConfig.feeVault,
        abi: FEE_VAULT_ABI,
        functionName: 'renounceTokenManager',
        args: [token.tokenAddress],
      });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  const executeRetryGraduation = async (tokenIdentifier: string): Promise<string> => {
    await ensureSepoliaWallet();
    const token = resolveToken(tokenIdentifier);
    try {
      const hash =
        token.curveAddress !== zeroAddress
          ? await writeContractAsync({
              chainId: baseSepolia.id,
              address: token.curveAddress,
              abi: BONDING_CURVE_ABI,
              functionName: 'graduate',
            })
          : await writeContractAsync({
              chainId: baseSepolia.id,
              address: sepoliaConfig.factory,
              abi: FACTORY_ABI,
              functionName: 'retryInstantPool',
              args: [token.tokenAddress],
            });
      await publicClient!.waitForTransactionReceipt({ hash });
      await refreshProtocolState();
      return hash;
    } catch (err) {
      throw new Error(formatWalletError(err));
    }
  };

  return (
    <ProtocolContext.Provider
      value={{
        isMainnet,
        isSepolia,
        isMainnetPaused,
        isLoadingPools,
        treasuryFeeBps,
        treasuryFeeRecipient,
        ethBalance,
        ethStockPoolReady,
        stockBalances,
        stockStates,
        tokenBalances,
        communityTokens,
        refreshProtocolState,
        claimFaucet,
        getSwapQuote,
        executeApproval,
        executeSwap,
        executeLaunch,
        executeClaimFees,
        executeBurnFeesToTreasury,
        executeSettleTreasury,
        executeContributeToTreasury,
        executeRedirectFees,
        executeRenounceManagement,
        executeRetryGraduation,
        isFaucetOpen,
        setIsFaucetOpen,
        faucetSuccessMsg,
        faucetTxHash,
        clearFaucetMsg,
      }}
    >
      {children}
    </ProtocolContext.Provider>
  );
}

export function useProtocol() {
  const context = useContext(ProtocolContext);
  if (!context) {
    throw new Error('useProtocol must be used within a ProtocolProvider');
  }
  return context;
}
