'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { motion } from 'framer-motion';
import { useAccount, useSwitchChain } from 'wagmi';
import { baseSepolia } from 'wagmi/chains';
import {
  SpotlightCard,
  TactileButton,
  TactileLink,
  Reveal,
  snappySpring,
} from '../../components/MotionPrimitives';
import { TokenEmblem } from '../../components/BrandAssets';
import {
  ShieldCheck,
  ArrowRightLeft,
  CheckCircle2,
  Building2,
  ExternalLink,
  Flame,
  RefreshCw,
  AlertTriangle,
  Pause,
  Lock,
  Rocket,
  Coins,
} from 'lucide-react';
import { useProtocol, TokenPair, formatWalletError } from '../../context/ProtocolContext';
import { useUsRestriction } from '../../context/UsRestrictionContext';

export default function DashboardPage() {
  const { isConnected, address } = useAccount();
  const { switchChain } = useSwitchChain();

  const {
    isMainnet,
    isSepolia,
    isMainnetPaused,
    communityTokens,
    executeClaimFees,
    executeBurnFeesToTreasury,
    executeSettleTreasury,
    executeContributeToTreasury,
    executeRedirectFees,
    executeRenounceManagement,
  } = useProtocol();
  const { isUsRestricted, restrictionTooltip, withAttestation } = useUsRestriction();

  const explorerUrl = isSepolia ? 'https://sepolia.basescan.org' : 'https://basescan.org';

  const [activeTab, setActiveTab] = useState<'METRICS' | 'REDIRECT' | 'COMMUNITY'>('METRICS');
  const [selectedTokenIndex, setSelectedTokenIndex] = useState(0);
  const [newRecipient, setNewRecipient] = useState('');
  const [contribAmounts, setContribAmounts] = useState<Record<string, string>>({});
  const [settlingToken, setSettlingToken] = useState<string | null>(null);
  const [contributingToken, setContributingToken] = useState<string | null>(null);
  const [isClaiming, setIsClaiming] = useState(false);
  const [isRedirecting, setIsRedirecting] = useState(false);
  const [isRenouncing, setIsRenouncing] = useState(false);
  const [lastTxHash, setLastTxHash] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const currentToken: TokenPair = communityTokens[selectedTokenIndex] || communityTokens[0];
  const claimable = currentToken?.claimableRawFees || 0;
  const totalCollected = currentToken?.totalCollectedRawFees || 0;
  const isTokenManager = Boolean(
    address &&
      currentToken?.tokenManager &&
      address.toLowerCase() === currentToken.tokenManager.toLowerCase()
  );
  const isFeeRecipient = Boolean(
    address &&
      currentToken?.feeRecipient &&
      address.toLowerCase() === currentToken.feeRecipient.toLowerCase()
  );
  const canClaimFees = Boolean(
    currentToken &&
      claimable > 0 &&
      (currentToken.isTreasuryRedirected || isTokenManager || isFeeRecipient)
  );

  // Aggregate public Community Stock Treasury metrics across all aligned pools
  const treasuryAlignedTokens = communityTokens.filter(
    (t) =>
      t.isTreasuryRedirected ||
      t.treasuryShareBps > 0 ||
      t.treasuryFeesRaw > 0 ||
      t.treasuryPurchasedRaw > 0
  );

  const totalTreasuryReceivedUsd = treasuryAlignedTokens.reduce(
    (acc, t) => acc + (t.treasuryFeesRaw || (t.isTreasuryRedirected ? t.totalCollectedRawFees || 0 : 0)) * t.stockPriceUsd,
    0
  );
  const totalTreasuryPurchasedUsd = treasuryAlignedTokens.reduce(
    (acc, t) => acc + (t.treasuryPurchasedRaw || t.treasuryBurnedShares || 0) * t.stockPriceUsd,
    0
  );
  const totalTreasuryPendingUsd = treasuryAlignedTokens.reduce(
    (acc, t) => acc + (t.treasuryPendingRaw || (t.isTreasuryRedirected ? t.claimableRawFees || 0 : 0)) * t.stockPriceUsd,
    0
  );

  const handleClaim = () => {
    if (isUsRestricted || !currentToken || !canClaimFees) return;
    withAttestation(async () => {
      setIsClaiming(true);
      setErrorMessage(null);

      try {
        const hash = currentToken.isTreasuryRedirected
          ? await executeBurnFeesToTreasury(currentToken.tokenAddress)
          : await executeClaimFees(currentToken.tokenAddress);
        setLastTxHash(hash);
        setTimeout(() => setLastTxHash(null), 8000);
      } catch (err: any) {
        setErrorMessage(formatWalletError(err));
      } finally {
        setIsClaiming(false);
      }
    });
  };

  const handleSettleTreasury = (tokenAddress: string) => {
    if (isUsRestricted) return;
    withAttestation(async () => {
      setSettlingToken(tokenAddress);
      setErrorMessage(null);
      try {
        const hash = await executeSettleTreasury(tokenAddress);
        setLastTxHash(hash);
        setTimeout(() => setLastTxHash(null), 8000);
      } catch (err: any) {
        setErrorMessage(formatWalletError(err));
      } finally {
        setSettlingToken(null);
      }
    });
  };

  const handleContributeTreasury = (tokenAddress: string) => {
    if (isUsRestricted) return;
    const rawAmt = contribAmounts[tokenAddress] || '0';
    withAttestation(async () => {
      setContributingToken(tokenAddress);
      setErrorMessage(null);
      try {
        const hash = await executeContributeToTreasury(tokenAddress, rawAmt);
        setLastTxHash(hash);
        setContribAmounts((prev) => ({ ...prev, [tokenAddress]: '' }));
        setTimeout(() => setLastTxHash(null), 8000);
      } catch (err: any) {
        setErrorMessage(formatWalletError(err));
      } finally {
        setContributingToken(null);
      }
    });
  };

  const handleRedirect = () => {
    if (isUsRestricted || !newRecipient || !currentToken) return;
    withAttestation(async () => {
      setIsRedirecting(true);
      setErrorMessage(null);

      try {
        const hash = await executeRedirectFees(currentToken.tokenAddress, newRecipient);
        setLastTxHash(hash);
        setNewRecipient('');
        setTimeout(() => setLastTxHash(null), 8000);
      } catch (err: any) {
        setErrorMessage(formatWalletError(err));
      } finally {
        setIsRedirecting(false);
      }
    });
  };

  const handleRenounce = () => {
    if (isUsRestricted || !currentToken) return;
    withAttestation(async () => {
      const confirmed = window.confirm(
        `Permanently renounce manager rights for $${currentToken.symbol}? Fee routing becomes immutable.`
      );
      if (!confirmed) return;

      setIsRenouncing(true);
      setErrorMessage(null);

      try {
        const hash = await executeRenounceManagement(currentToken.tokenAddress);
        setLastTxHash(hash);
        setTimeout(() => setLastTxHash(null), 8000);
      } catch (err: any) {
        setErrorMessage(formatWalletError(err));
      } finally {
        setIsRenouncing(false);
      }
    });
  };

  return (
    <div className="max-w-5xl mx-auto space-y-6">
      <Reveal className="border-b border-white/[0.08] pb-5">
        <span className="font-mono text-[10px] uppercase tracking-micro text-[#00E599]">
          Non-Custodial Fee Vault
        </span>
        <h1 className="font-display text-3xl font-semibold text-white tracking-display mt-0.5">
          Creator &amp; Community Stock Treasury Hub
        </h1>
        <p className="text-sm text-muted mt-1">
          Track creator fee splits, public Community Stock Treasury receipts, settled equity purchases, and live B20 balances.
        </p>
      </Reveal>

      {/* Spring Tabs */}
      <div className="flex flex-wrap gap-1.5 bg-[#0E141C] border border-white/[0.08] rounded-xl p-1 w-fit">
        {[
          { id: 'METRICS' as const, label: 'Fee Claims' },
          { id: 'REDIRECT' as const, label: 'Fee Redirection' },
          { id: 'COMMUNITY' as const, label: `Stock Treasuries (${treasuryAlignedTokens.length})` },
        ].map((tab) => {
          const active = activeTab === tab.id;
          return (
            <button
              key={tab.id}
              onClick={() => setActiveTab(tab.id)}
              className={`relative px-4 py-2 rounded-lg text-xs font-medium transition-colors ${
                active ? 'text-white' : 'text-muted hover:text-ink'
              }`}
            >
              {active && (
                <motion.span
                  layoutId="dashboard-tab-pill"
                  transition={snappySpring}
                  className="absolute inset-0 rounded-lg bg-[#0052FF]"
                />
              )}
              <span className="relative z-10">{tab.label}</span>
            </button>
          );
        })}
      </div>

      {activeTab !== 'COMMUNITY' && communityTokens.length > 0 && (
        <div className="bg-[#0E141C] border border-white/[0.08] rounded-xl p-3 flex items-center justify-between gap-3">
          <span className="text-[11px] uppercase tracking-micro text-muted font-medium">
            Managed Token:
          </span>
          <div className="flex items-center space-x-2 overflow-x-auto">
            {communityTokens.map((token, idx) => (
              <button
                key={token.tokenAddress}
                onClick={() => setSelectedTokenIndex(idx)}
                className={`px-3 py-1 rounded-lg font-mono text-xs font-medium transition-colors whitespace-nowrap ${
                  selectedTokenIndex === idx
                    ? 'bg-[#00E599] text-[#05120D] font-semibold'
                    : 'bg-[#080B10] text-muted hover:text-white border border-white/[0.08]'
                }`}
              >
                ${token.symbol}
              </button>
            ))}
          </div>
        </div>
      )}

      {lastTxHash && (
        <div className="p-3 bg-[#00E599]/10 border border-[#00E599]/35 rounded-xl text-xs text-[#00E599] flex items-center justify-between">
          <div className="flex items-center space-x-2">
            <CheckCircle2 className="w-4 h-4" strokeWidth={1.75} />
            <span>Vault action confirmed on Base Sepolia</span>
          </div>
          <a
            href={`${explorerUrl}/tx/${lastTxHash}`}
            target="_blank"
            rel="noopener noreferrer"
            className="flex items-center space-x-1 underline hover:text-white font-mono"
          >
            <span>BaseScan</span>
            <ExternalLink className="w-3 h-3" strokeWidth={1.6} />
          </a>
        </div>
      )}

      {errorMessage && (
        <div className="p-3 bg-red-950/50 border border-red-800/70 rounded-xl text-xs text-red-300 flex items-center space-x-2">
          <AlertTriangle className="w-4 h-4 text-red-400 shrink-0" strokeWidth={1.6} />
          <span>{errorMessage}</span>
        </div>
      )}

      {communityTokens.length === 0 ? (
        <SpotlightCard className="p-10 sm:p-14 text-center space-y-4">
          <div className="w-12 h-12 bg-[#00E599]/10 border border-[#00E599]/30 rounded-2xl flex items-center justify-center mx-auto text-[#00E599]">
            <Building2 className="w-6 h-6" strokeWidth={1.6} />
          </div>
          <div className="max-w-md mx-auto space-y-1.5">
            <h3 className="font-display text-xl font-semibold text-white">No Managed Pools Yet</h3>
            <p className="text-xs text-muted leading-relaxed">
              Launch a community token on Base Sepolia to track creator fees, execute equity buybacks, or configure a public Stock Treasury split.
            </p>
          </div>
          <div className="pt-2">
            <TactileLink href="/launch" variant="emerald" className="px-5 py-2.5 text-xs space-x-1.5">
              <Rocket className="w-4 h-4" strokeWidth={1.75} />
              <span>Launch Token</span>
            </TactileLink>
          </div>
        </SpotlightCard>
      ) : (
        <>
          {activeTab === 'METRICS' && currentToken && (
            <div className="space-y-4">
              <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                <SpotlightCard className="p-5 space-y-2">
                  <span className="text-xs text-muted block font-medium">Lifetime Fees Collected</span>
                  <div className="font-mono text-2xl font-semibold text-white tabular-nums">
                    {totalCollected.toFixed(4)} {currentToken.pairedStockSymbol}
                  </div>
                  <p className="text-[11px] font-mono text-muted flex items-center gap-1">
                    <ShieldCheck className="w-3.5 h-3.5 text-[#7CA8FF]" strokeWidth={1.6} />
                    ~${(totalCollected * currentToken.stockPriceUsd).toFixed(2)} USD ({currentToken.stockMultiplier.toFixed(4)}x mult)
                  </p>
                </SpotlightCard>

                <SpotlightCard className="p-5 space-y-2">
                  <span className="text-xs text-muted block font-medium">Fee Recipient &amp; Treasury Split</span>
                  <div className="text-sm font-mono font-semibold text-white truncate">
                    {currentToken.isTreasuryRedirected && currentToken.treasuryShareBps === 10_000 ? (
                      <span className="text-[#00E599] flex items-center gap-1.5 font-sans text-xs">
                        <Building2 className="w-4 h-4" strokeWidth={1.6} />
                        100% Stock Treasury Burn
                      </span>
                    ) : (
                      currentToken.feeRecipient || 'Creator Address'
                    )}
                  </div>
                  <p className="text-[11px] text-[#00E599] flex items-center gap-1">
                    <CheckCircle2 className="w-3.5 h-3.5" strokeWidth={1.6} />
                    {currentToken.treasuryShareBps > 0
                      ? `${(currentToken.treasuryShareBps / 100).toFixed(0)}% routed to Stock Treasury`
                      : 'Autonomous FeeVault routing'}
                  </p>
                </SpotlightCard>

                <SpotlightCard
                  accent="emerald"
                  outerClassName="border-[#00E599]/35"
                  className="p-5 space-y-3"
                >
                  <span className="text-xs text-[#00E599] font-semibold block">Available to Claim</span>
                  <div className="font-mono text-2xl font-semibold text-white tabular-nums">
                    {claimable.toFixed(4)} {currentToken.pairedStockSymbol}
                  </div>
                  <span className="font-mono text-[11px] text-muted block">
                    ≈ ${(claimable * currentToken.stockPriceUsd).toFixed(2)} USD
                  </span>

                  {isMainnet && isMainnetPaused ? (
                    <TactileButton
                      variant="secondary"
                      onClick={() => switchChain?.({ chainId: baseSepolia.id })}
                      className="w-full py-2.5 text-xs space-x-1.5"
                    >
                      <Pause className="w-3.5 h-3.5 text-amber-400" strokeWidth={1.6} />
                      <span>Mainnet Paused</span>
                    </TactileButton>
                  ) : (
                    <div title={isUsRestricted ? restrictionTooltip : undefined}>
                      <TactileButton
                        variant={currentToken.isTreasuryRedirected ? 'emerald' : 'primary'}
                        disabled={isUsRestricted || !isConnected || isClaiming || !canClaimFees}
                        title={isUsRestricted ? restrictionTooltip : undefined}
                        onClick={handleClaim}
                        className="w-full py-2.5 text-xs space-x-1.5"
                      >
                        {isClaiming ? (
                          <>
                            <RefreshCw className="w-3.5 h-3.5 animate-spin" strokeWidth={1.75} />
                            <span>Confirming...</span>
                          </>
                        ) : currentToken.isTreasuryRedirected ? (
                          <>
                            <Flame className="w-3.5 h-3.5" strokeWidth={1.75} />
                            <span>Burn to Treasury (Permissionless)</span>
                          </>
                        ) : (
                          <span>Claim Equity Fees</span>
                        )}
                      </TactileButton>
                    </div>
                  )}
                </SpotlightCard>
              </div>
            </div>
          )}

          {activeTab === 'REDIRECT' && currentToken && (
            <SpotlightCard outerClassName="max-w-xl" className="p-6 space-y-5">
              <div>
                <h2 className="font-display text-lg font-semibold text-white">
                  Redirect Fees for ${currentToken.symbol}
                </h2>
                <p className="text-xs text-muted mt-1">
                  Route future equity fees via <span className="font-mono text-white">BulldotFeeVault</span> to Stock Treasury burn (<span className="font-mono">0x...dEaD</span>), a DAO multisig, or your wallet.
                </p>
              </div>

              <div className="p-3 rounded-xl bg-[#080B10] border border-white/[0.08] space-y-1">
                <span className="text-[11px] text-muted block">Current Recipient (Read from BulldotFeeVault)</span>
                <span className="font-mono text-xs text-white break-all block">
                  {currentToken.feeRecipient || 'Unregistered'}
                </span>
              </div>

              <div className="space-y-4">
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
                  <button
                    type="button"
                    onClick={() => setNewRecipient('0x000000000000000000000000000000000000dEaD')}
                    className={`p-3 rounded-xl border text-left transition-colors ${
                      newRecipient === '0x000000000000000000000000000000000000dEaD'
                        ? 'border-[#00E599]/60 bg-[#00E599]/10 text-white'
                        : 'border-white/[0.08] bg-[#080B10]/70 text-muted hover:text-white'
                    }`}
                  >
                    <Building2 className="w-4 h-4 text-[#00E599] mb-1.5" strokeWidth={1.6} />
                    <span className="font-semibold block text-sm text-white">Stock Treasury</span>
                    <span className="text-[11px] text-muted">Burns equity yield forever</span>
                  </button>

                  <button
                    type="button"
                    onClick={() => setNewRecipient(address || '')}
                    className={`p-3 rounded-xl border text-left transition-colors ${
                      newRecipient === address
                        ? 'border-[#0052FF]/70 bg-[#0052FF]/12 text-white'
                        : 'border-white/[0.08] bg-[#080B10]/70 text-muted hover:text-white'
                    }`}
                  >
                    <ArrowRightLeft className="w-4 h-4 text-[#7CA8FF] mb-1.5" strokeWidth={1.6} />
                    <span className="font-semibold block text-sm text-white">Connected Wallet</span>
                    <span className="text-[11px] text-muted">Set destination to self</span>
                  </button>
                </div>

                <div>
                  <span className="text-xs text-muted block mb-1">Custom 0x Recipient</span>
                  <input
                    type="text"
                    value={newRecipient}
                    onChange={(e) => setNewRecipient(e.target.value)}
                    placeholder="0x... Target Address"
                    className="w-full bg-[#080B10] border border-white/[0.08] rounded-xl px-4 py-2.5 text-xs text-white focus:outline-none focus:border-[#0052FF] font-mono"
                  />
                </div>

                <div className="space-y-2 pt-1">
                  {isMainnet && isMainnetPaused ? (
                    <TactileButton
                      variant="secondary"
                      onClick={() => switchChain?.({ chainId: baseSepolia.id })}
                      className="w-full py-3 text-xs space-x-1.5"
                    >
                      <Pause className="w-3.5 h-3.5 text-amber-400" strokeWidth={1.6} />
                      <span>Mainnet Paused — Switch to Base Sepolia</span>
                    </TactileButton>
                  ) : currentToken.isManagerRenounced ? (
                    <div className="p-3 rounded-xl bg-amber-950/40 border border-amber-800/60 text-xs text-amber-200 flex items-center space-x-2">
                      <Lock className="w-4 h-4 text-amber-400 shrink-0" strokeWidth={1.6} />
                      <span>Manager rights permanently renounced on-chain. Fee routing is immutable.</span>
                    </div>
                  ) : (
                    <>
                      {!isTokenManager && isConnected && (
                        <div className="p-2.5 rounded-xl bg-[#080B10] border border-white/[0.08] text-[11px] text-amber-300 font-mono">
                          Wallet is not token manager ({currentToken.tokenManager?.slice(0, 6)}...{currentToken.tokenManager?.slice(-4)}).
                        </div>
                      )}
                      <div title={isUsRestricted ? restrictionTooltip : undefined}>
                        <TactileButton
                          variant="primary"
                          disabled={isUsRestricted || !isConnected || !isTokenManager || isRedirecting || !newRecipient}
                          title={isUsRestricted ? restrictionTooltip : undefined}
                          onClick={handleRedirect}
                          className="w-full py-3 text-xs space-x-2"
                        >
                          {isRedirecting ? (
                            <>
                              <RefreshCw className="w-3.5 h-3.5 animate-spin" strokeWidth={1.75} />
                              <span>Confirming Redirection...</span>
                            </>
                          ) : (
                            <span>Update Fee Recipient</span>
                          )}
                        </TactileButton>
                      </div>

                      <div title={isUsRestricted ? restrictionTooltip : undefined}>
                        <TactileButton
                          variant="danger"
                          disabled={isUsRestricted || !isConnected || !isTokenManager || isRenouncing}
                          title={isUsRestricted ? restrictionTooltip : undefined}
                          onClick={handleRenounce}
                          className="w-full py-2.5 text-xs space-x-1.5"
                        >
                          <Lock className="w-3.5 h-3.5" strokeWidth={1.6} />
                          <span>Renounce Manager Rights Forever</span>
                        </TactileButton>
                      </div>
                    </>
                  )}
                </div>
              </div>
            </SpotlightCard>
          )}

          {activeTab === 'COMMUNITY' && (
            <div className="space-y-4">
              {/* Public Community Stock Treasury Summary */}
              <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
                <SpotlightCard className="p-5 space-y-1">
                  <span className="text-[10px] uppercase tracking-micro text-muted block">
                    Total Treasury Fees Received
                  </span>
                  <div className="font-mono text-xl font-semibold text-white tabular-nums">
                    ${totalTreasuryReceivedUsd.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })} USD
                  </div>
                  <span className="text-[11px] text-muted">Across {treasuryAlignedTokens.length} stock-treasury pools</span>
                </SpotlightCard>

                <SpotlightCard accent="emerald" className="p-5 space-y-1">
                  <span className="text-[10px] uppercase tracking-micro text-[#00E599] block">
                    Total Stock Settled / Purchased
                  </span>
                  <div className="font-mono text-xl font-semibold text-[#00E599] tabular-nums">
                    ${totalTreasuryPurchasedUsd.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })} USD
                  </div>
                  <span className="text-[11px] text-muted">On-chain verified B20 treasury holdings</span>
                </SpotlightCard>

                <SpotlightCard className="p-5 space-y-1">
                  <span className="text-[10px] uppercase tracking-micro text-muted block">
                    Pending Vault Balances
                  </span>
                  <div className="font-mono text-xl font-semibold text-[#7CA8FF] tabular-nums">
                    ${totalTreasuryPendingUsd.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })} USD
                  </div>
                  <span className="text-[11px] text-muted">Ready for settlement or burn</span>
                </SpotlightCard>
              </div>

              {treasuryAlignedTokens.length === 0 ? (
                <SpotlightCard className="p-8 text-center text-xs text-muted space-y-3">
                  <Building2 className="w-6 h-6 text-[#00E599] mx-auto" strokeWidth={1.6} />
                  <p>
                    No active tokens have configured a Community Stock Treasury split yet. Launch a pool with a disclosed treasury percentage on `/launch` or redirect an existing pool to `0x...dEaD`.
                  </p>
                </SpotlightCard>
              ) : (
                <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                  {treasuryAlignedTokens.map((token) => {
                    const feesRecv =
                      token.treasuryFeesRaw > 0
                        ? token.treasuryFeesRaw
                        : token.isTreasuryRedirected
                        ? token.totalCollectedRawFees || 0
                        : 0;
                    const pendingBal =
                      token.treasuryPendingRaw > 0
                        ? token.treasuryPendingRaw
                        : token.isTreasuryRedirected
                        ? token.claimableRawFees || 0
                        : 0;
                    const purchasedBal =
                      token.treasuryPurchasedRaw > 0
                        ? token.treasuryPurchasedRaw
                        : token.treasuryBurnedShares || 0;

                    return (
                      <SpotlightCard key={token.tokenAddress} className="p-5 space-y-4">
                        <div className="flex items-start justify-between gap-2">
                          <div className="flex items-center space-x-2.5">
                            <TokenEmblem symbol={token.symbol} size="md" />
                            <div>
                              <Link
                                href={`/token/${token.tokenAddress}`}
                                className="font-mono font-semibold text-white text-sm hover:text-[#00E599] transition-colors"
                              >
                                ${token.symbol}
                              </Link>
                              <span className="text-xs text-muted ml-1.5">{token.name}</span>
                              <div className="text-[10px] font-mono text-muted mt-0.5">
                                {token.treasuryShareBps > 0 && token.treasuryAddress
                                  ? `${(token.treasuryShareBps / 100).toFixed(0)}% Creator Split → ${token.treasuryAddress.slice(
                                      0,
                                      6
                                    )}...${token.treasuryAddress.slice(-4)}`
                                  : '100% Treasury Burn Vault'}
                              </div>
                            </div>
                          </div>
                          <span className="text-[10px] font-mono bg-[#00E599]/10 text-[#00E599] px-2 py-0.5 rounded border border-[#00E599]/30">
                            {token.pairedStockSymbol}
                          </span>
                        </div>

                        <div className="p-3 rounded-xl bg-[#080B10] border border-white/[0.06] text-xs space-y-1.5 font-mono text-muted">
                          <div className="flex justify-between">
                            <span>Fees Received:</span>
                            <span className="text-white tabular-nums">
                              {feesRecv.toFixed(4)} {token.pairedStockSymbol} (${(feesRecv * token.stockPriceUsd).toFixed(2)})
                            </span>
                          </div>
                          <div className="flex justify-between">
                            <span>Stock Purchases Settled ({token.treasuryPurchaseCount || (purchasedBal > 0 ? 1 : 0)} tx):</span>
                            <span className="text-[#00E599] tabular-nums">
                              {purchasedBal.toFixed(4)} {token.pairedStockSymbol}
                            </span>
                          </div>
                          <div className="flex justify-between">
                            <span>Pending Balance:</span>
                            <span className="text-[#7CA8FF] tabular-nums">
                              {pendingBal.toFixed(4)} {token.pairedStockSymbol}
                            </span>
                          </div>
                        </div>

                        <div className="flex flex-wrap gap-2">
                          <div className="flex-1 flex" title={isUsRestricted ? restrictionTooltip : undefined}>
                            <TactileButton
                              variant="emerald"
                              disabled={isUsRestricted || !isConnected || pendingBal <= 0 || settlingToken === token.tokenAddress}
                              title={isUsRestricted ? restrictionTooltip : undefined}
                              onClick={() => handleSettleTreasury(token.tokenAddress)}
                              className="w-full py-2 text-xs space-x-1"
                            >
                              {settlingToken === token.tokenAddress ? (
                                <RefreshCw className="w-3.5 h-3.5 animate-spin" strokeWidth={1.75} />
                              ) : (
                                <Flame className="w-3.5 h-3.5" strokeWidth={1.75} />
                              )}
                              <span>Settle Pending</span>
                            </TactileButton>
                          </div>

                          <div className="flex items-center gap-1.5 flex-1">
                            <input
                              type="number"
                              min="0"
                              step="0.1"
                              disabled={isUsRestricted}
                              title={isUsRestricted ? restrictionTooltip : undefined}
                              placeholder={`+ ${token.pairedStockSymbol}`}
                              value={contribAmounts[token.tokenAddress] || ''}
                              onChange={(e) =>
                                setContribAmounts((prev) => ({
                                  ...prev,
                                  [token.tokenAddress]: e.target.value,
                                }))
                              }
                              className="w-24 px-2.5 py-2 rounded-lg bg-[#080B10] border border-white/[0.08] text-xs font-mono text-white focus:outline-none focus:border-[#00E599] disabled:opacity-50"
                            />
                            <span title={isUsRestricted ? restrictionTooltip : undefined}>
                              <TactileButton
                                variant="secondary"
                                disabled={
                                  isUsRestricted ||
                                  !isConnected ||
                                  !(parseFloat(contribAmounts[token.tokenAddress] || '0') > 0) ||
                                  contributingToken === token.tokenAddress
                                }
                                title={isUsRestricted ? restrictionTooltip : undefined}
                                onClick={() => handleContributeTreasury(token.tokenAddress)}
                                className="px-3 py-2 text-xs space-x-1"
                              >
                                <Coins className="w-3.5 h-3.5 text-[#00E599]" strokeWidth={1.6} />
                                <span>Fund</span>
                              </TactileButton>
                            </span>
                          </div>
                        </div>
                      </SpotlightCard>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </>
      )}
    </div>
  );
}
