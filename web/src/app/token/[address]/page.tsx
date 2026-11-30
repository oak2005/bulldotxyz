'use client';

import React from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import {
  ArrowLeft,
  ArrowRight,
  ExternalLink,
  Flame,
  Rocket,
  ShieldCheck,
} from 'lucide-react';
import { useProtocol } from '../../../context/ProtocolContext';
import { VERIFIED_B20_STOCKS } from '../../../config/stocks';
import { CONTRACT_CONFIGS } from '../../../config/contracts';
import { baseSepolia } from 'wagmi/chains';
import { zeroAddress } from 'viem';
import { PriceChart } from '../../../components/PriceChart';
import { CurveProgressCard } from '../../../components/CurveProgressCard';
import { PricesAndExposurePanel } from '../../../components/PricesAndExposurePanel';
import { LiquidityViewer } from '../../../components/LiquidityViewer';
import { TokenEmblem, StockEquityBadge } from '../../../components/BrandAssets';
import { SpotlightCard, TactileLink } from '../../../components/MotionPrimitives';

export default function TokenDetailPage() {
  const routeParams = useParams<{ address?: string | string[] }>();
  const rawParam = routeParams?.address;
  const rawAddress = Array.isArray(rawParam) ? rawParam[0] ?? '' : rawParam ?? '';
  let address = rawAddress;
  try {
    address = decodeURIComponent(String(rawAddress));
  } catch {
    address = String(rawAddress);
  }
  const { communityTokens, isLoadingPools, isSepolia } = useProtocol();
  const explorerUrl = isSepolia ? 'https://sepolia.basescan.org' : 'https://basescan.org';

  const token = communityTokens.find(
    (t) =>
      (t.tokenAddress || '').toLowerCase() === address.toLowerCase() ||
      (t.curveAddress || '').toLowerCase() === address.toLowerCase() ||
      (t.symbol || '').toLowerCase() === address.toLowerCase()
  );

  if (isLoadingPools && !token) {
    return (
      <div className="max-w-5xl mx-auto py-16 text-center space-y-3">
        <div className="w-8 h-8 border-2 border-[#00E599] border-t-transparent rounded-full animate-spin mx-auto" />
        <p className="font-mono text-xs text-muted">Loading on-chain token state...</p>
      </div>
    );
  }

  if (!token) {
    return (
      <div className="max-w-3xl mx-auto py-12">
        <SpotlightCard className="p-10 text-center space-y-4">
          <h1 className="font-display text-2xl font-semibold text-white">Token Pool Not Found</h1>
          <p className="text-xs text-muted font-mono">{address}</p>
          <div className="pt-2 flex justify-center gap-3">
            <TactileLink href="/explore" variant="secondary" className="px-4 py-2 text-xs">
              Back to Explore
            </TactileLink>
            <TactileLink href="/" variant="emerald" className="px-4 py-2 text-xs">
              Trade Home
            </TactileLink>
          </div>
        </SpotlightCard>
      </div>
    );
  }

  const stockMeta =
    VERIFIED_B20_STOCKS.find((s) => s.symbol === token.pairedStockSymbol) || VERIFIED_B20_STOCKS[0];
  const sepoliaConfig = CONTRACT_CONFIGS[baseSepolia.id];

  return (
    <div className="max-w-6xl mx-auto space-y-6">
      {/* Breadcrumb & Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-4 border-b border-white/[0.08]">
        <div className="space-y-2">
          <Link
            href="/explore"
            className="inline-flex items-center space-x-1.5 text-xs text-muted hover:text-white font-mono"
          >
            <ArrowLeft className="w-3.5 h-3.5" strokeWidth={1.6} />
            <span>Back to Pools</span>
          </Link>

          <div className="flex items-center flex-wrap gap-3">
            <TokenEmblem symbol={token.symbol} size="lg" />
            <div>
              <div className="flex items-center flex-wrap gap-2">
                <h1 className="font-display text-2xl sm:text-3xl font-semibold text-white tracking-tight">
                  {token.name}
                </h1>
                <span className="font-mono text-sm text-muted">${token.symbol}</span>
                <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-[10px] font-mono uppercase tracking-micro bg-[#00E599]/10 text-[#00E599] border border-[#00E599]/30">
                  <ShieldCheck className="w-3 h-3" strokeWidth={1.6} />
                  Official Factory Token
                </span>
                {token.isGraduated ? (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-[10px] font-mono uppercase tracking-micro bg-[#00E599]/10 text-[#00E599] border border-[#00E599]/30">
                    <Flame className="w-3 h-3" strokeWidth={1.6} />
                    Uniswap v4 Live
                  </span>
                ) : (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-[10px] font-mono uppercase tracking-micro bg-[#0052FF]/15 text-[#7CA8FF] border border-[#0052FF]/35">
                    <Rocket className="w-3 h-3" strokeWidth={1.6} />
                    Bonding Curve ({token.sharesAccumulated.toFixed(1)}/{token.targetShares} sh)
                  </span>
                )}
              </div>

              <div className="flex flex-wrap items-center gap-3 text-xs text-muted mt-1 font-mono">
                <span className="inline-flex items-center gap-1.5">
                  <StockEquityBadge symbol={stockMeta.symbol} size="sm" />
                  <span>
                    Paired: <strong className="text-white">{token.pairedStockSymbol}</strong> ({token.stockMultiplier.toFixed(4)}x multiplier)
                  </span>
                </span>
                <a
                  href={`${explorerUrl}/token/${token.tokenAddress}`}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-[#7CA8FF] hover:text-white inline-flex items-center gap-1 underline"
                >
                  <span>{token.tokenAddress.slice(0, 8)}...{token.tokenAddress.slice(-6)}</span>
                  <ExternalLink className="w-3 h-3" strokeWidth={1.6} />
                </a>
              </div>
            </div>
          </div>
        </div>

        <div className="flex items-center gap-2.5 self-start sm:self-center">
          <TactileLink href={`/?pair=${token.tokenAddress}`} variant="emerald" className="px-4 py-2.5 text-xs space-x-1.5">
            <span>Swap ${token.symbol}</span>
            <ArrowRight className="w-3.5 h-3.5" strokeWidth={1.75} />
          </TactileLink>
          <TactileLink href="/dashboard" variant="secondary" className="px-4 py-2.5 text-xs">
            Fee &amp; Treasury Hub
          </TactileLink>
        </div>
      </div>

      {/* Main Analytics Grid */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        <div className="lg:col-span-7 space-y-6">
          <PriceChart
            tokenSymbol={token.symbol}
            stockSymbol={token.pairedStockSymbol}
            stockPriceUsd={token.stockPriceUsd}
            multiplier={token.stockMultiplier}
            ratePerStock={token.ratePerStock}
            volumeB20={token.volumeB20}
            pricePoints={token.pricePoints}
            isGraduated={token.isGraduated}
          />

          <CurveProgressCard token={token} />

          <PricesAndExposurePanel token={token} showDetailsLink={false} />
        </div>

        <div className="lg:col-span-5 space-y-6">
          <LiquidityViewer
            tokenSymbol={token.symbol}
            stockSymbol={token.pairedStockSymbol}
            stockPriceUsd={token.stockPriceUsd}
            multiplier={token.stockMultiplier}
            isGraduated={token.isGraduated}
            b20Reserve={token.b20Reserve}
            tokenReserve={token.tokenReserve}
            sharesAccumulated={token.sharesAccumulated}
            targetShares={token.targetShares}
            tokenAddress={token.tokenAddress}
            curveAddress={token.curveAddress !== zeroAddress ? token.curveAddress : undefined}
            poolManagerAddress={sepoliaConfig.poolManager}
          />

          {/* Per-Stock Threshold & Curve Parameters */}
          <SpotlightCard className="p-5 space-y-3 text-xs">
            <h3 className="font-display font-semibold text-white text-sm">
              Curve Thresholds &amp; Community Treasury
            </h3>
            <div className="space-y-2 font-mono text-[11px]">
              <div className="flex justify-between">
                <span className="text-muted">Graduation Target (USD Equiv.):</span>
                <span className="text-white tabular-nums">
                  {token.targetShares.toFixed(1)} sh (≈ ${token.graduationTargetUsd.toLocaleString(undefined, { maximumFractionDigits: 0 })} USD)
                </span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted">Initial Virtual Equity Reserve:</span>
                <span className="text-ink tabular-nums">
                  {token.initialVirtualShares.toFixed(1)} sh (≈ ${(token.initialVirtualShares * token.stockPriceUsd).toLocaleString(undefined, { maximumFractionDigits: 0 })} USD)
                </span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted">Max-Wallet Speed Bump (Pre-Grad):</span>
                <span className="text-ink">
                  {(token.maxWalletBps || 0) > 0 ? `${((token.maxWalletBps || 0) / 100).toFixed(1)}% / addr` : 'None'}
                </span>
              </div>
              <div className="flex justify-between pt-2 border-t border-white/[0.06]">
                <span className="text-muted">Community Stock Treasury Split:</span>
                <span className="text-[#00E599]">
                  {token.treasuryShareBps > 0
                    ? `${(token.treasuryShareBps / 100).toFixed(0)}% of Creator Fees`
                    : token.isTreasuryRedirected
                    ? '100% Burn Redirect'
                    : 'Not Configured (0%)'}
                </span>
              </div>
            </div>
          </SpotlightCard>
        </div>
      </div>
    </div>
  );
}
