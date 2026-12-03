'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { motion } from 'framer-motion';
import {
  BookOpen,
  Rocket,
  ArrowRightLeft,
  ShieldCheck,
  FileCode2,
  ExternalLink,
  Copy,
  Check,
  ArrowRight,
  Lock,
  Flame,
  Building2,
  Activity,
  Scale,
} from 'lucide-react';
import { SpotlightCard, TactileLink, Reveal, snappySpring } from '../../components/MotionPrimitives';
import { BaseNetworkMark, UniswapMark, StockEquityBadge } from '../../components/BrandAssets';
import { CONTRACT_CONFIGS } from '../../config/contracts';
import { VERIFIED_B20_STOCKS } from '../../config/stocks';
import { TESTNET_TREASURY_ADDRESS } from '../../context/ProtocolContext';

type DocSection = 'overview' | 'launching' | 'swapping' | 'safety' | 'contracts';

export default function DocsPage() {
  const [activeSection, setActiveSection] = useState<DocSection>('overview');
  const [copiedAddr, setCopiedAddr] = useState<string | null>(null);

  const sepolia = CONTRACT_CONFIGS[84532];
  const explorer = sepolia.explorerUrl;

  const copyAddress = async (addr: string) => {
    try {
      await navigator.clipboard.writeText(addr);
      setCopiedAddr(addr);
      setTimeout(() => setCopiedAddr(null), 2000);
    } catch {}
  };

  const sections: { id: DocSection; label: string; icon: React.ElementType }[] = [
    { id: 'overview', label: 'How It Works', icon: BookOpen },
    { id: 'launching', label: 'Launch Modes', icon: Rocket },
    { id: 'swapping', label: 'ETH & Stock Swaps', icon: ArrowRightLeft },
    { id: 'safety', label: 'Fees & Safety', icon: ShieldCheck },
    { id: 'contracts', label: 'Live Contracts', icon: FileCode2 },
  ];

  const deployedRows = [
    { label: 'BulldotFactory (V5)', role: 'Token, Per-Stock Config & Treasury Gateway', address: sepolia.factory },
    { label: 'BulldotRouter (V5)', role: 'Atomic ETH <-> Stock <-> Token Router & Quoter', address: sepolia.router },
    { label: 'BulldotFeeVault (V5)', role: 'Creator Vault & Community Stock Treasury', address: sepolia.feeVault },
    { label: 'BulldotCurveDeployer (V5)', role: 'Canonical-Share Bonding Curve Deployer', address: sepolia.curveDeployer },
    { label: 'B20 Registry (Mock V5)', role: 'Testnet Mock B20 Allowlist & Feed Registry', address: sepolia.b20Registry },
    { label: 'Uniswap v4 PoolManager', role: 'Canonical Base Sepolia v4 Singleton', address: sepolia.poolManager },
    { label: 'Uniswap v4 PositionManager', role: 'Canonical Base Sepolia v4 Position Manager', address: sepolia.positionManager },
    { label: 'Testnet Treasury (<=0.1%)', role: 'Base Sepolia Protocol Fee Recipient', address: TESTNET_TREASURY_ADDRESS },
  ];

  return (
    <div className="max-w-6xl mx-auto space-y-8">
      {/* Header & Live Status */}
      <Reveal className="flex flex-col md:flex-row md:items-end justify-between gap-4 border-b border-white/[0.08] pb-6">
        <div className="space-y-2.5 max-w-2xl">
          <div className="flex flex-wrap items-center gap-2.5">
            <span className="px-2.5 py-0.5 rounded-md text-[10px] font-mono uppercase tracking-micro bg-[#0052FF]/15 text-[#7CA8FF] border border-[#0052FF]/35">
              Guide &amp; Reference
            </span>
            <span className="inline-flex items-center space-x-1.5 text-[11px] font-mono text-[#00E599]">
              <BaseNetworkMark size={13} />
              <span>Base Sepolia Live (84532)</span>
            </span>
            <Link
              href="/terms"
              className="inline-flex items-center space-x-1 text-[11px] font-mono text-amber-300 hover:text-white transition-colors"
            >
              <Scale className="w-3 h-3" strokeWidth={1.6} />
              <span>Unaudited Testnet Demo • Mock Assets</span>
            </Link>
          </div>
          <h1 className="font-display text-3xl sm:text-4xl font-semibold text-white tracking-display">
            Understanding bulldot.xyz
          </h1>
          <p className="text-sm text-muted leading-relaxed">
            A practical guide to Base Sepolia token launches quoted against mock B20 tokenized stocks, 2-hop Uniswap v4 ETH routing, creator fee controls, and deployed V5 contracts.
          </p>
        </div>

        <div className="flex items-center space-x-2.5 shrink-0">
          <TactileLink href="/launch" variant="emerald" className="px-4 py-2.5 text-xs space-x-1.5">
            <span>Launch a Token</span>
            <ArrowRight className="w-3.5 h-3.5" strokeWidth={1.75} />
          </TactileLink>
          <TactileLink href="/" variant="secondary" className="px-4 py-2.5 text-xs">
            Open Swap
          </TactileLink>
        </div>
      </Reveal>

      {/* Main Split Navigation + Content */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        <aside className="lg:col-span-3 flex lg:flex-col gap-1.5 overflow-x-auto pb-2 lg:pb-0 lg:sticky lg:top-24">
          {sections.map((sec) => {
            const Icon = sec.icon;
            const active = activeSection === sec.id;
            return (
              <button
                key={sec.id}
                onClick={() => setActiveSection(sec.id)}
                className={`relative px-3.5 py-2.5 rounded-xl text-xs font-medium text-left transition-colors whitespace-nowrap flex items-center space-x-2.5 ${
                  active ? 'text-white' : 'text-muted hover:text-ink'
                }`}
              >
                {active && (
                  <motion.span
                    layoutId="docs-nav-pill"
                    transition={snappySpring}
                    className="absolute inset-0 rounded-xl bg-[#141C27] border border-[#0052FF]/45 shadow-[0_0_20px_-6px_rgba(0,82,255,0.45)]"
                  />
                )}
                <Icon
                  className={`relative z-10 w-4 h-4 shrink-0 ${
                    active ? 'text-[#00E599]' : 'text-muted'
                  }`}
                  strokeWidth={1.6}
                />
                <span className="relative z-10">{sec.label}</span>
              </button>
            );
          })}
        </aside>

        <div className="lg:col-span-9 space-y-6">
          {activeSection === 'overview' && (
            <Reveal className="space-y-6">
              <SpotlightCard className="p-6 sm:p-8 space-y-5">
                <span className="font-mono text-[10px] uppercase tracking-micro text-[#00E599]">
                  01 / Overview
                </span>
                <h2 className="font-display text-2xl font-semibold text-white tracking-tight">
                  Mock B20 Tokenized Stocks as Pool Quote Assets
                </h2>
                <p className="text-sm text-muted leading-relaxed">
                  Instead of quoting every new community token solely in ETH, <strong className="text-ink">bulldot.xyz</strong> quotes every Base Sepolia market against allowlisted <strong className="text-ink">mock B20 tokenized stocks</strong> (<span className="font-mono text-ink">bCOIN</span>, <span className="font-mono text-ink">bNVDA</span>, <span className="font-mono text-ink">bAAPL</span>, <span className="font-mono text-ink">bTSLA</span>). The V5 contracts model split multipliers, compliance transfer safeguards, and Uniswap v4 settlement—all testnet assets are synthetic mocks carrying zero real-world value or company rights.
                </p>

                <div className="grid grid-cols-1 md:grid-cols-2 gap-4 pt-2">
                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-2">
                    <div className="flex items-center space-x-2 text-ink font-semibold text-xs">
                      <Lock className="w-4 h-4 text-[#00E599]" strokeWidth={1.6} />
                      <span>Locked LP &amp; Fee Ownership</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Uniswap v4 LP positions are owned by immutable curve/factory lock contracts with zero withdraw or collect methods. Post-graduation <strong>0.30% LP swap fees</strong> remain permanently locked inside PoolManager—neither creators nor protocol admins claim them.
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-2">
                    <div className="flex items-center space-x-2 text-ink font-semibold text-xs">
                      <Building2 className="w-4 h-4 text-[#7CA8FF]" strokeWidth={1.6} />
                      <span>Community Stock Treasury Split</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Every buy routes demand through the paired mock B20 stock, and creators can allocate <span className="font-mono text-ink">0%–100%</span> of creator fees directly to a public Stock Treasury ledger inside <span className="font-mono text-ink">BulldotFeeVault</span>.
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-2">
                    <div className="flex items-center space-x-2 text-ink font-semibold text-xs">
                      <Activity className="w-4 h-4 text-[#00E599]" strokeWidth={1.6} />
                      <span>Price-Continuous V5 Graduation</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Curves normalize deposits into canonical shares across stock splits and graduate directly into Uniswap v4 at the final curve spot price (within <span className="font-mono text-ink">&lt;0.1%</span>), without a listing cliff.
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-2">
                    <div className="flex items-center space-x-2 text-ink font-semibold text-xs">
                      <ShieldCheck className="w-4 h-4 text-[#7CA8FF]" strokeWidth={1.6} />
                      <span>Pre-Init Defense &amp; Access Rules</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Foreign pre-initialized Uniswap v4 pools safely enter permissionless retry (<span className="font-mono text-ink">pendingGraduation</span> / <span className="font-mono text-ink">pendingInstantPool</span>). Detected US visitors stay read-only; non-US users attest prior to transacting.
                    </p>
                  </div>
                </div>
              </SpotlightCard>

              <SpotlightCard accent="emerald" className="p-6 space-y-4">
                <div className="flex items-center justify-between flex-wrap gap-2">
                  <div>
                    <h3 className="font-display text-base font-semibold text-white">
                      Supported Mock B20 Quote Tokens (Base Sepolia)
                    </h3>
                    <p className="text-[11px] text-muted mt-0.5">
                      Mock testnet contracts with zero real-world value; not affiliated with Coinbase or underlying issuers.
                    </p>
                  </div>
                  <span className="text-[11px] font-mono text-[#00E599]">
                    Header Stock Faucet (Non-US Demo)
                  </span>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  {VERIFIED_B20_STOCKS.map((stock) => (
                    <div
                      key={stock.symbol}
                      className="p-3.5 rounded-xl bg-[#080B10] border border-white/[0.07] flex items-center justify-between"
                    >
                      <div className="flex items-center space-x-3">
                        <StockEquityBadge symbol={stock.symbol} size="md" />
                        <div>
                          <div className="text-xs font-semibold text-white">{stock.symbol}</div>
                          <div className="text-[11px] text-muted">{stock.name}</div>
                        </div>
                      </div>
                      <a
                        href={`${explorer}/token/${stock.address[84532]}`}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="font-mono text-[11px] text-[#7CA8FF] hover:text-white flex items-center space-x-1"
                      >
                        <span>
                          {stock.address[84532].slice(0, 6)}...{stock.address[84532].slice(-4)}
                        </span>
                        <ExternalLink className="w-3 h-3" strokeWidth={1.6} />
                      </a>
                    </div>
                  ))}
                </div>
              </SpotlightCard>
            </Reveal>
          )}

          {activeSection === 'launching' && (
            <Reveal>
              <SpotlightCard className="p-6 sm:p-8 space-y-6">
                <span className="font-mono text-[10px] uppercase tracking-micro text-[#7CA8FF]">
                  02 / Dual Launch Modes
                </span>
                <h2 className="font-display text-2xl font-semibold text-white tracking-tight">
                  Two Ways to Deploy on Base
                </h2>
                <p className="text-sm text-muted leading-relaxed">
                  Every launched token has a fixed 1,000,000,000 supply with zero mint authority after deployment. Choose the launch path that fits your community:
                </p>

                <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                  <div className="p-5 rounded-xl bg-[#080B10] border border-[#0052FF]/35 space-y-3">
                    <div className="flex items-center space-x-2 text-[#7CA8FF] font-display font-semibold text-base">
                      <Rocket className="w-4 h-4" strokeWidth={1.75} />
                      <span>Fair Launch Bonding Curve</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Launch with zero upfront capital. Curves normalize deposits in canonical shares up to each stock&apos;s mock feed threshold, then graduate permanently into Uniswap v4 liquidity—or pause cleanly for permissionless <span className="font-mono text-ink">graduate()</span> retry if pre-initialized with off-price foreign LP.
                    </p>
                    <ul className="space-y-1.5 text-[11px] text-ink/85 font-mono pt-1">
                      <li>• 0 upfront B20 required</li>
                      <li>• Optional per-address wallet speed bump (1% or 2%)</li>
                      <li>• Speed bump expires cleanly at v4 graduation</li>
                    </ul>
                  </div>

                  <div className="p-5 rounded-xl bg-[#080B10] border border-[#00E599]/35 space-y-3">
                    <div className="flex items-center space-x-2 text-[#00E599] font-display font-semibold text-base">
                      <Flame className="w-4 h-4" strokeWidth={1.75} />
                      <span>Instant Uniswap v4 Pool</span>
                    </div>
                    <p className="text-xs text-muted leading-relaxed">
                      Seed initial B20 stock liquidity immediately upon creation. The entire 1B token supply and your stock deposit enter a 0.30% Uniswap v4 pool straight away and lock permanently.
                    </p>
                    <ul className="space-y-1.5 text-[11px] text-ink/85 font-mono pt-1">
                      <li>• Immediate Uniswap v4 price discovery</li>
                      <li>• 100% full-range LP locked inside PoolManager</li>
                      <li>• No max-wallet cap restriction</li>
                    </ul>
                  </div>
                </div>
              </SpotlightCard>
            </Reveal>
          )}

          {activeSection === 'swapping' && (
            <Reveal>
              <SpotlightCard className="p-6 sm:p-8 space-y-6">
                <span className="font-mono text-[10px] uppercase tracking-micro text-[#00E599]">
                  03 / Swapping &amp; Routing
                </span>
                <h2 className="font-display text-2xl font-semibold text-white tracking-tight">
                  Trade With Native ETH or Direct B20 Stocks
                </h2>
                <p className="text-sm text-muted leading-relaxed">
                  Connect an EVM wallet on Base Sepolia (outside restricted US IP regions) to swap using Native ETH—no manual stock conversion required first—or switch to <strong className="text-ink">Direct</strong> stock routing using mock B20 shares from the header faucet. Eligible users complete a one-time testnet attestation before their first transaction.
                </p>

                <div className="space-y-3">
                  <div className="p-4 rounded-xl bg-[#080B10] border border-[#0052FF]/35 space-y-2">
                    <div className="flex items-center justify-between text-xs font-semibold text-white">
                      <span>One-Transaction ETH Buy</span>
                      <span className="font-mono text-[#00E599] text-[11px]">Default Route</span>
                    </div>
                    <div className="font-mono text-xs text-muted flex flex-wrap items-center gap-2 pt-1">
                      <span className="px-2 py-1 rounded bg-[#141C27] text-white">Native ETH</span>
                      <span className="text-[#00E599]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-[#7CA8FF] inline-flex items-center gap-1">
                        <UniswapMark size={12} /> B20 Stock Pool
                      </span>
                      <span className="text-[#00E599]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-[#00E599]">
                        Token Pool
                      </span>
                      <span className="text-[#00E599]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-white">Your Wallet</span>
                    </div>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-[#00E599]/30 space-y-2">
                    <div className="flex items-center justify-between text-xs font-semibold text-white">
                      <span>One-Transaction Sell Back to ETH</span>
                      <span className="font-mono text-[#7CA8FF] text-[11px]">Reverse Route</span>
                    </div>
                    <div className="font-mono text-xs text-muted flex flex-wrap items-center gap-2 pt-1">
                      <span className="px-2 py-1 rounded bg-[#141C27] text-white">Community Token</span>
                      <span className="text-[#7CA8FF]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-[#00E599]">
                        Paired Stock
                      </span>
                      <span className="text-[#7CA8FF]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-[#7CA8FF] inline-flex items-center gap-1">
                        <UniswapMark size={12} /> ETH Payout
                      </span>
                      <span className="text-[#7CA8FF]">&rarr;</span>
                      <span className="px-2 py-1 rounded bg-[#141C27] text-white">Native ETH</span>
                    </div>
                  </div>
                </div>

                <div className="p-4 rounded-xl bg-[#141C27]/70 border border-white/[0.07] text-xs text-muted leading-relaxed">
                  <strong className="text-ink">Slippage, Fee Quotes &amp; Refunds:</strong> Before every trade, <span className="font-mono text-ink">BulldotRouter</span> quotes itemized Creator, Pool, ETH-Hop, and Protocol fees. Excess B20 or ETH pushing a bonding curve past its per-stock share graduation threshold refunds in the same call.
                </div>
              </SpotlightCard>
            </Reveal>
          )}

          {activeSection === 'safety' && (
            <Reveal>
              <SpotlightCard className="p-6 sm:p-8 space-y-5">
                <span className="font-mono text-[10px] uppercase tracking-micro text-[#7CA8FF]">
                  04 / Fees, Policies &amp; Risks
                </span>
                <h2 className="font-display text-2xl font-semibold text-white tracking-tight">
                  Split-Resilient Math, Compliance Policies &amp; Disclosures
                </h2>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1.5">
                    <div className="text-white font-semibold">Splits &amp; Dividend Multipliers</div>
                    <p className="text-muted leading-relaxed">
                      Stock splits and dividend adjustments update the B20 <span className="font-mono text-ink">tokensToShares()</span> multiplier. Bonding curves track normalized canonical shares so splits never exhaust curve reserves or brick sell solvency, while spot prices converge via arbitrage.
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1.5">
                    <div className="text-white font-semibold">B20 Policy &amp; US-Person Rules</div>
                    <p className="text-muted leading-relaxed">
                      Coinbase B20 tokenized stocks enforce on-chain <span className="font-mono text-ink">isAuthorized()</span> transfer policies and US-person / jurisdictional restrictions. Blocked addresses revert with <span className="font-mono text-ink">AddressBlocked</span>, while blocked fee recipients safely buffer yields in <span className="font-mono text-ink">BulldotFeeVault</span>. On this testnet web UI, detected US IP addresses are locked to read-only mode (all transacting buttons disabled) and other users complete a one-time non-US attestation before transacting. IP geolocation is a best-effort control, not a guarantee.{' '}
                      <Link href="/terms" className="text-[#00E599] hover:underline font-medium">
                        Read Terms &amp; Disclosures →
                      </Link>
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1.5">
                    <div className="text-white font-semibold">Max-Wallet Curve Speed Bump</div>
                    <p className="text-muted leading-relaxed">
                      During active bonding curves, optional 1–2% max-wallet limits add friction against single-address sniping. It is not Sybil-resistant—buyers can bypass per-address checks by splitting wallets.
                    </p>
                  </div>

                  <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.07] space-y-1.5">
                    <div className="text-white font-semibold">Testnet Mocks vs. Mainnet Pending</div>
                    <p className="text-muted leading-relaxed">
                      Base Sepolia currently runs live V5 launchpad contracts against mock B20 stocks, mock Chainlink equity feeds, and seeded ETH pools; Base Mainnet remains paused (0.00% fee) pending a B20 interface adapter, production feeds, &amp; external audit.
                    </p>
                  </div>
                </div>

                <div className="p-4 rounded-xl bg-[#141C27]/70 border border-white/[0.07] text-xs space-y-2">
                  <div className="text-white font-semibold">V5 Base Sepolia Fee Schedule</div>
                  <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 font-mono text-[11px] text-muted">
                    <div>Creator Fee: <span className="text-ink">0%–2.50%</span> (0–100% treasury split)</div>
                    <div>Protocol Fee: <span className="text-ink">0.10%</span> Sepolia (&lt;=10 bps cap; 0% Mainnet)</div>
                    <div>Uniswap v4 Pools: <span className="text-ink">0.05%</span> ETH/Stock • <span className="text-ink">0.30%</span> Token/Stock</div>
                  </div>
                </div>
              </SpotlightCard>
            </Reveal>
          )}

          {activeSection === 'contracts' && (
            <Reveal>
              <SpotlightCard className="p-6 sm:p-8 space-y-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div>
                    <span className="font-mono text-[10px] uppercase tracking-micro text-[#00E599]">
                      05 / Live Contracts &amp; Deployments
                    </span>
                    <h2 className="font-display text-2xl font-semibold text-white tracking-tight mt-0.5">
                      Verified Base Sepolia Deployment
                    </h2>
                  </div>
                  <span className="px-2.5 py-1 rounded-lg bg-[#0052FF]/15 border border-[#0052FF]/35 text-[11px] font-mono text-[#7CA8FF]">
                    Chain ID 84532 • Block #{sepolia.deploymentBlock.toString()}
                  </span>
                </div>

                <div className="p-4 rounded-xl bg-[#0052FF]/10 border border-[#0052FF]/30 text-xs text-muted flex flex-col sm:flex-row sm:items-center justify-between gap-2">
                  <div>
                    <span className="text-ink font-semibold block">Production Testnet Domain</span>
                    <span>
                      Live Base Sepolia V5 frontend at{' '}
                      <a
                        href="https://bulldot.xyz"
                        target="_blank"
                        rel="noopener noreferrer"
                        className="text-[#00E599] underline font-mono"
                      >
                        bulldot.xyz
                      </a>{' '}
                      (Vercel deployment:{' '}
                      <a
                        href="https://web-oak14.vercel.app"
                        target="_blank"
                        rel="noopener noreferrer"
                        className="text-[#7CA8FF] underline font-mono"
                      >
                        web-oak14.vercel.app
                      </a>
                      ). Base Mainnet remains paused pending audit &amp; production B20 adapter.
                    </span>
                  </div>
                  <Link href="/terms" className="text-[#00E599] hover:underline font-medium shrink-0">
                    Terms &amp; Disclosures →
                  </Link>
                </div>

                <div className="space-y-2">
                  {deployedRows.map((row) => (
                    <div
                      key={row.label}
                      className="p-3.5 rounded-xl bg-[#080B10] border border-white/[0.07] flex flex-col sm:flex-row sm:items-center justify-between gap-2"
                    >
                      <div>
                        <div className="text-xs font-semibold text-white">{row.label}</div>
                        <div className="text-[11px] text-muted">{row.role}</div>
                      </div>
                      <div className="flex items-center space-x-2">
                        <span className="font-mono text-xs text-ink break-all">{row.address}</span>
                        <button
                          onClick={() => copyAddress(row.address)}
                          className="p-1.5 rounded-lg bg-[#141C27] hover:bg-[#192331] text-muted hover:text-white transition-colors shrink-0"
                          title="Copy address"
                        >
                          {copiedAddr === row.address ? (
                            <Check className="w-3.5 h-3.5 text-[#00E599]" strokeWidth={2} />
                          ) : (
                            <Copy className="w-3.5 h-3.5" strokeWidth={1.6} />
                          )}
                        </button>
                        <a
                          href={`${explorer}/address/${row.address}`}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="p-1.5 rounded-lg bg-[#141C27] hover:bg-[#192331] text-[#7CA8FF] hover:text-white transition-colors shrink-0"
                          title="Inspect on BaseScan"
                        >
                          <ExternalLink className="w-3.5 h-3.5" strokeWidth={1.6} />
                        </a>
                      </div>
                    </div>
                  ))}
                </div>
              </SpotlightCard>
            </Reveal>
          )}
        </div>
      </div>
    </div>
  );
}
