'use client';

import React from 'react';
import Link from 'next/link';
import {
  Activity,
  AlertTriangle,
  ArrowUpRight,
  Clock,
  Layers,
  ShieldCheck,
  TrendingDown,
  TrendingUp,
} from 'lucide-react';
import { SpotlightCard } from './MotionPrimitives';
import { TokenPair } from '../context/ProtocolContext';

interface PricesAndExposurePanelProps {
  token: TokenPair;
  showDetailsLink?: boolean;
}

export function PricesAndExposurePanel({
  token,
  showDetailsLink = true,
}: PricesAndExposurePanelProps) {
  const rate = token.ratePerStock > 0 ? token.ratePerStock : 1;
  const priceInStock = 1 / rate;
  const spotRefUsd = token.equitySpotUsd || token.stockPriceUsd;
  const totalReturnRefUsd = token.equityTotalReturnUsd || spotRefUsd * (token.stockMultiplier || 1);
  const priceUsd = priceInStock * spotRefUsd;
  const multiplier = token.stockMultiplier || 1;
  const canonicalSharesInPool = multiplier > 0 ? token.b20Reserve / multiplier : token.b20Reserve;
  const poolStockUsd = token.b20Reserve * spotRefUsd;
  const totalPoolTvlUsd = poolStockUsd * 2;
  const tokenSupplySharePct = (token.tokenReserve / 1_000_000_000) * 100;

  // Constant-product exposure shift if stock equity reprices +10% or -10% vs external USD peg:
  // Under USD arbitrage (newStockPrice = P * k_move), k = x * y stays fixed, while P_token_in_stock = x / y shifts by 1/k_move
  // to maintain USD parity on $TOKEN => newStockReserve = x / sqrt(k_move), newTokenReserve = y * sqrt(k_move)
  const buildScenario = (label: string, pctChange: number) => {
    const moveFactor = 1 + pctChange;
    const sqrtFactor = Math.sqrt(moveFactor);
    const shockedStockUsd = spotRefUsd * moveFactor;

    // 1. AMM arbitrage rebalancing scenario (USD-anchored token vs repriced stock)
    const rebalancedStock = token.b20Reserve > 0 ? token.b20Reserve / sqrtFactor : 0;
    const rebalancedTokens = token.tokenReserve > 0 ? token.tokenReserve * sqrtFactor : 0;
    const rebalancedPoolUsd = rebalancedStock * shockedStockUsd * 2;
    const lpValueDeltaUsd = rebalancedPoolUsd - totalPoolTvlUsd;
    const lpValueDeltaPct = totalPoolTvlUsd > 0 ? (lpValueDeltaUsd / totalPoolTvlUsd) * 100 : pctChange * 100;

    // 2. Unrebalanced pair ratio (fixed meme-in-stock price, full stock spot beta pass-through)
    const passThroughPoolUsd = token.b20Reserve * shockedStockUsd * 2;
    const passThroughDeltaPct = pctChange * 100;

    return {
      label,
      pctChange,
      shockedStockUsd,
      rebalancedStock,
      stockDelta: rebalancedStock - token.b20Reserve,
      rebalancedTokens,
      rebalancedPoolUsd,
      lpValueDeltaUsd,
      lpValueDeltaPct,
      passThroughPoolUsd,
      passThroughDeltaPct,
    };
  };

  const down10 = buildScenario('-10% Stock Drop', -0.1);
  const up10 = buildScenario('+10% Stock Rally', 0.1);

  return (
    <SpotlightCard className="p-5 sm:p-6 space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center space-x-2">
          <Activity className="w-4 h-4 text-[#00E599]" strokeWidth={1.75} />
          <h2 className="font-display font-semibold text-white text-base tracking-tight">
            Prices, Reference Feed &amp; Stock Exposure
          </h2>
        </div>

        <div className="flex items-center gap-2">
          <span
            className={`inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[10px] font-mono uppercase tracking-micro border ${
              token.isMarketOpen
                ? 'bg-[#00E599]/10 text-[#00E599] border-[#00E599]/30'
                : 'bg-amber-950/60 text-amber-300 border-amber-700/60'
            }`}
          >
            <Clock className="w-3 h-3" strokeWidth={1.6} />
            {token.isMarketOpen ? 'US Market Open' : 'Equity Market Closed'}
          </span>

          {showDetailsLink && (
            <Link
              href={`/token/${token.tokenAddress}`}
              className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-[11px] font-mono text-[#7CA8FF] bg-[#0052FF]/12 border border-[#0052FF]/35 hover:text-white transition-colors"
            >
              <span>Token Page</span>
              <ArrowUpRight className="w-3 h-3" strokeWidth={1.75} />
            </Link>
          )}
        </div>
      </div>

      {/* Market Closed Warning Banner */}
      {!token.isMarketOpen && (
        <div className="p-3.5 bg-amber-950/45 border border-amber-700/60 rounded-xl flex items-start space-x-2.5 text-xs text-amber-200 leading-relaxed">
          <AlertTriangle className="w-4 h-4 text-amber-400 shrink-0 mt-0.5" strokeWidth={1.75} />
          <div>
            <span className="font-semibold text-amber-100 block">
              US Equity Market Closed ({token.marketStatusNote || 'After-Hours / Weekend'})
            </span>
            <p className="text-[11px] text-amber-200/85 mt-0.5">
              Chainlink reference prices pause at the last regular equity close while this AMM continues trading 24/7. Spot on-chain quotes may diverge from the next cash market open.
            </p>
          </div>
        </div>
      )}

      {/* 3-Card Price & Reference Feed Row */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 text-xs">
        <div className="p-3.5 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1">
          <span className="text-[10px] uppercase tracking-micro text-muted block">
            Token Price in {token.pairedStockSymbol}
          </span>
          <div className="font-mono text-sm font-semibold text-white tabular-nums">
            {priceInStock < 0.000001 ? priceInStock.toExponential(3) : priceInStock.toFixed(8)} {token.pairedStockSymbol}
          </div>
          <span className="font-mono text-[11px] text-[#00E599] block tabular-nums">
            ≈ ${priceUsd < 0.0001 ? priceUsd.toFixed(8) : priceUsd.toFixed(6)} USD
          </span>
        </div>

        <div className="p-3.5 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1">
          <span className="text-[10px] uppercase tracking-micro text-muted flex items-center justify-between">
            <span>Stock Ref Price (Feed)</span>
            <ShieldCheck className="w-3 h-3 text-[#7CA8FF]" strokeWidth={1.6} />
          </span>
          <div className="font-mono text-sm font-semibold text-white tabular-nums">
            ${spotRefUsd.toFixed(2)} USD
          </div>
          <span className="font-mono text-[11px] text-muted block tabular-nums">
            1 {token.pairedStockSymbol} ≈ {Math.round(rate).toLocaleString()} ${token.symbol}
          </span>
        </div>

        <div className="p-3.5 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1">
          <span className="text-[10px] uppercase tracking-micro text-muted block">
            Total-Return &amp; Multiplier
          </span>
          <div className="font-mono text-sm font-semibold text-[#00E599] tabular-nums">
            ${totalReturnRefUsd.toFixed(2)} USD
          </div>
          <span className="font-mono text-[11px] text-muted block tabular-nums">
            B20 Multiplier: {multiplier.toFixed(4)}x
          </span>
        </div>
      </div>

      {/* Pool Two-Sided Reserves */}
      <div className="p-4 rounded-xl bg-[#080B10]/85 border border-white/[0.07] space-y-3">
        <div className="flex items-center justify-between text-xs">
          <span className="font-medium text-ink flex items-center gap-1.5">
            <Layers className="w-3.5 h-3.5 text-[#7CA8FF]" strokeWidth={1.6} />
            Two-Sided Pool Reserves ({token.isGraduated ? 'Uniswap v4 PoolManager' : 'Bonding Curve Virtual + Real'})
          </span>
          <span className="font-mono text-[11px] text-white tabular-nums">
            Est. Depth: ${totalPoolTvlUsd.toLocaleString(undefined, { maximumFractionDigits: 2 })}
          </span>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
          <div className="p-3 rounded-lg bg-[#0E141C] border border-white/[0.06] flex items-center justify-between">
            <div>
              <span className="text-[11px] text-muted block">Side A • Equity Stock</span>
              <span className="font-mono font-semibold text-white text-sm tabular-nums">
                {token.b20Reserve.toFixed(4)} {token.pairedStockSymbol}
              </span>
            </div>
            <div className="text-right font-mono text-[11px] text-muted tabular-nums">
              <span className="block text-[#00E599]">${poolStockUsd.toFixed(2)}</span>
              <span>{canonicalSharesInPool.toFixed(2)} sh</span>
            </div>
          </div>

          <div className="p-3 rounded-lg bg-[#0E141C] border border-white/[0.06] flex items-center justify-between">
            <div>
              <span className="text-[11px] text-muted block">Side B • Community Token</span>
              <span className="font-mono font-semibold text-white text-sm tabular-nums">
                {Math.floor(token.tokenReserve).toLocaleString()} ${token.symbol}
              </span>
            </div>
            <div className="text-right font-mono text-[11px] text-muted tabular-nums">
              <span className="block text-ink">{tokenSupplySharePct.toFixed(1)}% supply</span>
              <span>${poolStockUsd.toFixed(2)}</span>
            </div>
          </div>
        </div>
      </div>

      {/* +/- 10% Equity Move Exposure Stress Panel */}
      <div className="space-y-2.5">
        <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
          <span className="font-semibold text-white">Pool Exposure if {token.pairedStockSymbol} Moves ±10%</span>
          <span className="text-[10px] font-mono text-muted">
            Static stock-denominated beta vs. USD-parity AMM rebalance (x·y=k)
          </span>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
          {[down10, up10].map((sc) => {
            const isUp = sc.pctChange > 0;
            const Icon = isUp ? TrendingUp : TrendingDown;
            return (
              <div
                key={sc.label}
                className={`p-3.5 rounded-xl border space-y-2 ${
                  isUp
                    ? 'bg-[#00E599]/[0.06] border-[#00E599]/25'
                    : 'bg-red-950/30 border-red-800/40'
                }`}
              >
                <div className="flex items-center justify-between">
                  <span
                    className={`font-semibold flex items-center gap-1.5 ${
                      isUp ? 'text-[#00E599]' : 'text-red-300'
                    }`}
                  >
                    <Icon className="w-3.5 h-3.5" strokeWidth={1.75} />
                    <span>{sc.label}</span>
                  </span>
                  <span className="font-mono text-[11px] text-white tabular-nums">
                    ${sc.shockedStockUsd.toFixed(2)}/sh
                  </span>
                </div>

                <div className="space-y-1 text-[11px] font-mono text-muted tabular-nums">
                  <div className="flex justify-between">
                    <span>No Arb (Beta Pass-Through):</span>
                    <span className={isUp ? 'text-[#00E599]' : 'text-red-300'}>
                      ${sc.passThroughPoolUsd.toLocaleString(undefined, { maximumFractionDigits: 2 })} ({isUp ? '+' : ''}
                      {sc.passThroughDeltaPct.toFixed(1)}%)
                    </span>
                  </div>
                  <div className="flex justify-between">
                    <span>USD-Anchored Arb Pool Depth:</span>
                    <span className={isUp ? 'text-[#00E599]' : 'text-red-300'}>
                      ${sc.rebalancedPoolUsd.toLocaleString(undefined, { maximumFractionDigits: 2 })} ({isUp ? '+' : ''}
                      {sc.lpValueDeltaPct.toFixed(2)}%)
                    </span>
                  </div>
                  <div className="flex justify-between">
                    <span>AMM Rebalanced Equity Side:</span>
                    <span className="text-ink">
                      {sc.rebalancedStock.toFixed(3)} {token.pairedStockSymbol} ({sc.stockDelta >= 0 ? '+' : ''}
                      {sc.stockDelta.toFixed(3)})
                    </span>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </SpotlightCard>
  );
}
