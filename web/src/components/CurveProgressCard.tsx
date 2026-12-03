'use client';

import React, { useState } from 'react';
import { motion } from 'framer-motion';
import { AlertTriangle, CheckCircle2, Flame, RefreshCw, Rocket } from 'lucide-react';
import { SpotlightCard, TactileButton } from './MotionPrimitives';
import { TokenPair, useProtocol, formatWalletError } from '../context/ProtocolContext';
import { useUsRestriction } from '../context/UsRestrictionContext';

interface CurveProgressCardProps {
  token: TokenPair;
}

export function CurveProgressCard({ token }: CurveProgressCardProps) {
  const { executeRetryGraduation } = useProtocol();
  const { isUsRestricted, restrictionTooltip, withAttestation } = useUsRestriction();
  const [isRetrying, setIsRetrying] = useState(false);
  const [retryError, setRetryError] = useState<string | null>(null);

  const needsGraduationRetry = Boolean(token.pendingGraduation || token.pendingInstantPool);

  const handleRetryGraduation = () => {
    if (isUsRestricted) return;
    withAttestation(async () => {
      setIsRetrying(true);
      setRetryError(null);
      try {
        await executeRetryGraduation(token.tokenAddress);
      } catch (err: any) {
        setRetryError(formatWalletError(err));
      } finally {
        setIsRetrying(false);
      }
    });
  };
  const targetSh = token.targetShares > 0 ? token.targetShares : 40;
  const currentSh = token.isGraduated ? targetSh : Math.max(0, token.sharesAccumulated || 0);
  const rawPct = token.isGraduated ? 100 : Math.min(100, (currentSh / targetSh) * 100);
  const pctLabel = token.isGraduated
    ? '100%'
    : rawPct > 0 && rawPct < 1
    ? `${rawPct.toFixed(2)}%`
    : `${rawPct.toFixed(1)}%`;

  const targetUsd = token.graduationTargetUsd > 0 ? token.graduationTargetUsd : targetSh * token.stockPriceUsd;
  const raisedUsd = currentSh * token.stockPriceUsd;
  const remainingSh = Math.max(0, targetSh - currentSh);
  const remainingUsd = Math.max(0, remainingSh * token.stockPriceUsd);

  // Curve allocates 800M for trading + 200M reserved for Uniswap v4 migration LP
  const curveTokensAvailable = !token.isGraduated ? Math.max(0, token.tokenReserve - 200_000_000) : 0;
  const curveTokensSold = !token.isGraduated ? Math.max(0, 800_000_000 - curveTokensAvailable) : 800_000_000;
  const curveSoldPct = Math.min(100, (curveTokensSold / 800_000_000) * 100);

  return (
    <SpotlightCard
      accent={token.isGraduated ? 'emerald' : 'blue'}
      className="p-4 sm:p-5 space-y-3.5"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center space-x-2">
          {token.isGraduated ? (
            <Flame className="w-4 h-4 text-[#00E599]" strokeWidth={1.75} />
          ) : (
            <Rocket className="w-4 h-4 text-[#7CA8FF]" strokeWidth={1.75} />
          )}
          <h3 className="font-display font-semibold text-white text-sm tracking-tight">
            {token.isGraduated
              ? token.mode === 'INSTANT'
                ? 'Instant Uniswap v4 Pool Active'
                : 'Bonding Curve Graduated to Uniswap v4'
              : 'Bonding Curve Graduation Progress'}
          </h3>
        </div>

        <span
          className={`inline-flex items-center gap-1 px-2.5 py-0.5 rounded-md font-mono text-xs font-semibold tabular-nums border ${
            token.isGraduated
              ? 'bg-[#00E599]/12 text-[#00E599] border-[#00E599]/35'
              : 'bg-[#0052FF]/15 text-[#7CA8FF] border-[#0052FF]/35'
          }`}
        >
          {token.isGraduated && <CheckCircle2 className="w-3.5 h-3.5" strokeWidth={1.75} />}
          <span>{pctLabel}</span>
        </span>
      </div>

      {/* Animated Progress Bar */}
      <div className="w-full h-3 bg-[#080B10] border border-white/[0.08] rounded-full overflow-hidden p-0.5">
        <motion.div
          initial={{ width: 0 }}
          animate={{ width: `${token.isGraduated ? 100 : Math.max(rawPct > 0 ? 2 : 0, rawPct)}%` }}
          transition={{ duration: 0.55, ease: [0.22, 1, 0.36, 1] }}
          className={`h-full rounded-full ${
            token.isGraduated
              ? 'bg-gradient-to-r from-[#00C784] to-[#00E599]'
              : 'bg-gradient-to-r from-[#0052FF] via-[#3A7BFF] to-[#00E599]'
          }`}
        />
      </div>

      {/* Metrics Strip */}
      {token.isGraduated ? (
        <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] font-mono text-muted tabular-nums">
          <span>
            {token.mode === 'INSTANT'
              ? `Seeded ${token.b20Reserve.toFixed(2)} ${token.pairedStockSymbol} in Uniswap v4`
              : `Completed ${targetSh.toFixed(1)} ${token.pairedStockSymbol} shares ($${targetUsd.toLocaleString(undefined, { maximumFractionDigits: 0 })} equiv.)`}
          </span>
          <span className="text-[#00E599]">LP Permanently Locked in PoolManager</span>
        </div>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5 pt-0.5 text-[11px] font-mono tabular-nums">
          <div className="p-2.5 rounded-lg bg-[#080B10] border border-white/[0.06]">
            <span className="text-muted block text-[10px]">Canonical Shares</span>
            <span className="text-white font-semibold">
              {currentSh.toFixed(2)} / {targetSh.toFixed(1)} sh
            </span>
          </div>

          <div className="p-2.5 rounded-lg bg-[#080B10] border border-white/[0.06]">
            <span className="text-muted block text-[10px]">Equity Raised / Target</span>
            <span className="text-[#00E599] font-semibold">
              ${raisedUsd.toLocaleString(undefined, { maximumFractionDigits: 0 })} / ${targetUsd.toLocaleString(undefined, { maximumFractionDigits: 0 })}
            </span>
          </div>

          <div className="p-2.5 rounded-lg bg-[#080B10] border border-white/[0.06]">
            <span className="text-muted block text-[10px]">Left to Graduate</span>
            <span className="text-[#7CA8FF] font-semibold">
              {remainingSh.toFixed(2)} sh (~${remainingUsd.toLocaleString(undefined, { maximumFractionDigits: 0 })})
            </span>
          </div>
        </div>
      )}

      {!token.isGraduated && (
        <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-muted">
          <span>
            Curve allocation sold: <strong className="font-mono text-ink">{curveSoldPct.toFixed(1)}%</strong> ({Math.round(curveTokensSold / 1_000_000).toLocaleString()}M / 800M)
          </span>
          <span className="font-mono">
            Auto-migrates 200M+ tokens + {token.pairedStockSymbol} at 100%
          </span>
        </div>
      )}

      {needsGraduationRetry && (
        <div className="p-3 rounded-xl bg-amber-950/35 border border-amber-700/50 space-y-2.5">
          <div className="flex items-start justify-between gap-3">
            <div className="flex items-start space-x-2 text-xs text-amber-200">
              <AlertTriangle className="w-4 h-4 text-amber-400 shrink-0 mt-0.5" strokeWidth={1.75} />
              <span>
                {token.pendingInstantPool
                  ? 'Instant Uniswap v4 pool seeding is pending on-chain retry.'
                  : 'Threshold met — Uniswap v4 pool graduation is pending permissionless retry.'}
              </span>
            </div>
            <div title={isUsRestricted ? restrictionTooltip : undefined} className="shrink-0">
              <TactileButton
                variant="emerald"
                disabled={isUsRestricted || isRetrying}
                title={isUsRestricted ? restrictionTooltip : undefined}
                onClick={handleRetryGraduation}
                className="px-3 py-1.5 text-[11px] space-x-1.5 whitespace-nowrap"
              >
                {isRetrying ? (
                  <>
                    <RefreshCw className="w-3.5 h-3.5 animate-spin" strokeWidth={1.75} />
                    <span>Retrying...</span>
                  </>
                ) : (
                  <span>
                    {token.pendingInstantPool ? 'Retry Pool Seed' : 'Retry Graduation'}
                  </span>
                )}
              </TactileButton>
            </div>
          </div>
          {retryError && (
            <p className="text-[11px] text-red-300 font-mono">{retryError}</p>
          )}
        </div>
      )}
    </SpotlightCard>
  );
}
