import type { Metadata } from 'next';
import Link from 'next/link';
import {
  AlertTriangle,
  ArrowLeft,
  Ban,
  Building2,
  FlaskConical,
  Globe,
  Scale,
  ShieldAlert,
} from 'lucide-react';

export const metadata: Metadata = {
  title: 'Terms & Disclosures | bulldot.xyz',
  description:
    'Important testnet disclosures, jurisdictional restrictions, non-affiliation notice, and unaudited software terms for bulldot.xyz on Base Sepolia.',
};

const SECTIONS = [
  {
    icon: FlaskConical,
    accent: 'text-cobalt',
    title: '1. Testnet-Only Demonstration',
    body: 'bulldot.xyz operates exclusively on the Base Sepolia test network (Chain ID 84532). Base Mainnet support is disabled. All smart contracts, bonding curves, liquidity pools, faucets, and swap interfaces exist strictly for technical testing, demonstration, and educational evaluation.',
  },
  {
    icon: Ban,
    accent: 'text-emeraldBrand',
    title: '2. Mock Assets With Zero Value',
    body: 'Every token accessible through this interface—including test B20 equities (bCOIN, bNVDA, bAAPL, bTSLA), testnet ETH balances, and user-launched community tokens—is a synthetic mock asset deployed on a test network. These tokens have no monetary, financial, intrinsic, or redemption value, are not backed by real securities or cash custody, and cannot be redeemed or exchanged for real-world assets.',
  },
  {
    icon: Globe,
    accent: 'text-amber-400',
    title: '3. US Persons & Sanctioned Jurisdictions Restriction',
    body: 'This testnet demonstration and its transaction features are not offered, marketed, or made available to US persons (as defined under Regulation S of the US Securities Act of 1933) or persons located in the United States, nor to individuals or entities located in, organized in, or ordinarily resident in sanctioned jurisdictions. When a US IP address is detected via edge geolocation headers, the application switches to read-only mode and disables all transaction controls. All other users must affirmatively attest prior to transacting that they are not a US person, understand this is a testnet demo with mock assets, and acknowledge nothing on this site is an offer of securities. IP-based geolocation is a best-effort control and not a guarantee against circumvention or misrouting.',
  },
  {
    icon: Building2,
    accent: 'text-rose-400',
    title: '4. No Affiliation With or Endorsement by Coinbase or Base',
    body: 'bulldot.xyz is an independent experimental software project. It is not affiliated with, sponsored by, operated by, or endorsed by Coinbase Global, Inc., Base, Backed Finance, NVIDIA Corporation, Apple Inc., Tesla, Inc., Uniswap Labs, or any stock exchange or issuer referenced by mock ticker symbols.',
  },
  {
    icon: Scale,
    accent: 'text-emeraldBrand',
    title: '5. No Company Rights & No Offer of Securities',
    body: 'No token deployed or displayed on this application represents shares of stock, equity, voting power, dividend rights, revenue share, debt, derivative claims, or legal entitlements of any kind in any real-world company or protocol. Nothing on this website constitutes an offer to sell, a solicitation of an offer to buy, investment advice, or a recommendation of any security or financial instrument.',
  },
  {
    icon: ShieldAlert,
    accent: 'text-amber-400',
    title: '6. Unaudited Experimental Software',
    body: 'All smart contracts and web frontend code in bulldot.xyz are experimental, unaudited, and provided "AS IS" and "AS AVAILABLE" without warranties of any kind, whether express or implied. Bugs, pricing discrepancies, broken testnet pools, or state resets may occur at any time without notice.',
  },
];

export default function TermsPage() {
  return (
    <div className="max-w-4xl mx-auto px-4 sm:px-6 lg:px-8 py-10 sm:py-14 space-y-8">
      <div className="space-y-4">
        <Link
          href="/"
          className="inline-flex items-center gap-2 text-xs font-medium text-muted hover:text-ink transition-colors"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          Back to Trade
        </Link>

        <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-amber-500/10 border border-amber-500/25 text-amber-300 text-xs font-medium">
          <AlertTriangle className="w-3.5 h-3.5" />
          Base Sepolia Testnet Disclosures
        </div>

        <h1 className="text-3xl sm:text-4xl font-display font-bold text-white tracking-tight">
          Terms of Use &amp; Risk Disclosures
        </h1>
        <p className="text-sm sm:text-base text-muted leading-relaxed">
          Please read these terms carefully before viewing or interacting with the bulldot.xyz
          Base Sepolia testnet demonstration. By accessing any page or attempting any on-chain
          action, you acknowledge the conditions below.
        </p>
      </div>

      <div className="grid grid-cols-1 gap-5">
        {SECTIONS.map((section) => {
          const Icon = section.icon;
          return (
            <section
              key={section.title}
              className="bg-surface/90 border border-white/[0.08] rounded-2xl p-6 shadow-obsidian space-y-2.5"
            >
              <div className="flex items-center gap-2.5">
                <div className="w-8 h-8 rounded-lg bg-white/[0.05] border border-white/[0.08] flex items-center justify-center shrink-0">
                  <Icon className={`w-4 h-4 ${section.accent}`} />
                </div>
                <h2 className="text-base sm:text-lg font-display font-bold text-white">
                  {section.title}
                </h2>
              </div>
              <p className="text-sm text-muted leading-relaxed">{section.body}</p>
            </section>
          );
        })}
      </div>

      <div className="bg-white/[0.03] border border-white/[0.08] rounded-2xl p-5 flex flex-col sm:flex-row sm:items-center justify-between gap-4 text-xs text-muted">
        <span>
          Looking for technical architecture or verified Base Sepolia contract addresses?
        </span>
        <div className="flex items-center gap-4 shrink-0">
          <Link href="/explore" className="text-ink hover:text-white font-medium transition-colors">
            Explore Pools
          </Link>
          <Link href="/docs" className="text-emeraldBrand hover:underline font-medium">
            Read Protocol Docs →
          </Link>
        </div>
      </div>
    </div>
  );
}
