<p align="center">
  <img src="./docs/assets/logo.svg" alt="bulldotxyz emblem" width="84" />
</p>

<h1 align="center">bulldotxyz</h1>

<p align="center">
  <strong>A Base token launchpad and router where every community token is quoted against a tokenized equity and settled on Uniswap v4.</strong>
</p>

<p align="center">
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Solidity-0.8.26-363636?logo=solidity" alt="Solidity 0.8.26" />
  <img src="https://img.shields.io/badge/Foundry-forge%20%7C%20cast-orange" alt="Foundry" />
  <img src="https://img.shields.io/badge/Base%20Sepolia-84532-0052FF" alt="Base Sepolia 84532" />
  <a href="https://github.com/oak2005/bulldotxyz/actions/workflows/ci.yml"><img src="https://github.com/oak2005/bulldotxyz/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
</p>

`bulldotxyz` lets creators launch fixed-supply ERC-20 tokens quoted against Coinbase B20 tokenized stocks (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`), tradeable directly via native ETH or stock shares. It is built for Base communities, token creators, and protocol integrators who want stock-quoted markets and auditable stock-denominated treasuries instead of pure ETH pairs. The V5 protocol is live on Base Sepolia against mock B20 stocks and price feeds; the contracts are unaudited.

<!-- SCREENSHOTS: add after final build -->

---

## The Problem

Tokenized stocks on Base follow the B20 standard: balances scale dynamically through an onchain `multiplier` for stock splits and dividends, and issuer transfer policies (`isAuthorized`) restrict non-compliant wallets. Existing token launchpads quote markets in ETH or standard native tokens and assume plain ERC-20 transfers never scale or fail selectively.

As a result, B20 stocks sitting in user wallets have no dedicated community trading venue. At the same time, generic bonding curves and routers risk reserve exhaustion on corporate splits or broken fee claims and graduations whenever a transfer recipient is restricted by policy.

---

## The Solution

`bulldotxyz` replaces native gas quote pairs with allowlisted B20 tokenized stocks across both launch creation and secondary liquidity. Creators pick either an autonomous bonding curve with zero upfront stock deposit that graduates at target canonical shares, or an instant Uniswap v4 pool funded at creation.

Traders enter or exit using native ETH or raw stock tokens through atomic 2-hop pools (`ETH <-> B20 Stock <-> Community Token`). Creator fees and optional public community treasuries accrue directly in the paired B20 stock through a locked singleton vault (`BulldotFeeVault`).

---

## Why Base Needs This

- **Active wallet stock circulation:** A tokenized stock held passively generates no onchain market activity. Quoting community launches directly against B20 stocks gives existing stock holders a trading venue where equity tokens stay circulating across liquidity pools and treasury ledgers.
- **B20-aware market infrastructure:** Stock split multipliers, dividend adjustments, and issuer allowlist policies break standard ERC-20 launchpad assumptions. `bulldotxyz` provides an open, tested reference implementation designed specifically around B20 stock behavior.
- **Native Base settlement:** Every post-graduation and instant market settles directly into Base's canonical Uniswap v4 `PoolManager`. No custom cross-chain bridges, offchain matching engines, or custodial wrappers sit between users and pools.
- **Auditable stock-denominated treasuries:** Creator fees and community treasury allocations remain denominated in the paired stock share ledger rather than native gas tokens alone. Holdings and settlements stay transparent onchain with no investment claims or return promises.

---

## How It Compares

Base already has strong launchpads. `bulldotxyz` is built for a different asset class.

| Capability | Existing Base launchpads | bulldotxyz |
| :--- | :--- | :--- |
| Quote asset | ETH or native / token-specific | B20 tokenized stock |
| Multiplier awareness (splits, dividends) | none documented | Canonical-share curve accounting (tested) |
| Transfer-policy safety | none documented | Blocked transfers degrade safely |
| Graduation price | varies by design | Matches curve spot within 0.1% (tested) |
| Launch griefing defense | none documented | Pool pre-init check & retry (tested) |
| Fee visibility | varies | Itemized pre-trade quote, paid in stock |
| Community treasury | varies | Public stock treasury with fee reporting |
| Stock exposure display | not applicable | Reference feed, pool exposure, market hours |

**Where existing launchpads are the better choice:** For pure ETH- or creator-quoted memecoins, social-native launches triggered directly inside Farcaster feeds, creator media coins, or deeper existing ETH liquidity today, established Base launchpads are a better fit. Per Base's launch-tokens guide, **Zora** turns posts into tradable coins on Uniswap pools; **Clanker** deploys ERC-20 tokens through social tags on Farcaster with Uniswap liquidity; and **Flaunch** uses Uniswap v4 hooks, a fixed-price fair-launch window, and revenue shares to creators.

> *Sources and date (as of December 2026):* [Base Launch Tokens Guide](https://docs.base.org/cookbook/launch-tokens), [Zora Docs](https://docs.zora.co), [Clanker Docs](https://clanker.gitbook.io/clanker-documentation), and [Flaunch](https://flaunch.gg). Competitor cells marked `none documented` indicate no B20-specific documentation was cited from those sources.

**What is new:**

- Stock-quoted bonding curves and instant pools paired exclusively with B20 equities.
- Multiplier-aware canonical-share math preserving curve solvency across splits and dividends.
- Policy-safe buffered creator fee claims and non-reverting `try/catch` burn transfers.
- Price-continuous graduation paired with Uniswap v4 pool pre-initialization griefing protection.
- Disclosed `0%–100%` community stock treasury splits paired with itemized pre-trade fee quotes.

---

## Who It Is For

- **Community creators** launching markets anchored to public company ecosystems rather than volatile native tokens alone.
- **Onchain communities** seeking an auditable, creator-configured share of trading fees accumulated directly in tokenized stock.
- **Base integrators** needing a tested Solidity reference implementation for B20 share multipliers, transfer-policy resilience, and Uniswap v4 migration.

---

## How It Works

```mermaid
sequenceDiagram
    actor Creator
    actor Trader
    participant Router as BulldotRouter
    participant Factory as BulldotFactory
    participant Vault as BulldotFeeVault
    participant Curve as BulldotBondingCurve
    participant PM as Uniswap v4 PoolManager

    Creator->>Factory: createBondingCurveWithTreasury(...)
    Factory->>Vault: registerToken(token, recipient, manager)
    Factory->>Curve: deployCurve(...) + 1B token supply
    Trader->>Router: swapEthForTokens(curve, b20Stock, ...)
    Router->>PM: Hop 1: ETH -> B20 Stock (0.05% tier)
    Router->>Curve: Hop 2: buy(b20) -> tokensToShares()
    Curve->>Vault: depositFeeFor(creatorFee)
    Curve-->>Trader: Transfer tokens + refund excess
    Note over Curve,PM: When accumulated shares hit targetShares:
    Curve->>PM: Inspect pool state, align & seed spot LP (0.30% lock)
    Trader->>Router: Post-graduation swapEthForTokens / swapTokensForEth
    Router->>PM: Route via locked 0.30% Token/Stock pool
```

```mermaid
flowchart LR
    Web["Next.js Web App"] --> Router["BulldotRouter (ETH <-> Stock <-> Token)"]
    Factory["BulldotFactory"] -->|"deploys via"| Deployer["BulldotCurveDeployer"]
    Deployer --> Curve["BulldotBondingCurve"]
    Factory -->|"registers"| Vault["BulldotFeeVault"]
    Router --> Curve
    Router --> PM["Uniswap v4 PoolManager"]
    Curve -->|"spot-matched LP lock"| PM
    Factory -->|"instant LP lock"| PM
    Curve -->|"stock fees"| Vault
```

---

## Core Engineering

### Multiplier-Aware Accounting

Stock splits and dividends can break standard AMMs because raw token balances change suddenly while canonical share value stays constant. [`BulldotBondingCurve.sol`](./contracts/src/BulldotBondingCurve.sol) normalizes incoming raw B20 deposits into canonical shares via `IB20Stock.tokensToShares` before stepping `virtualSharesReserve * virtualTokenReserve`, uses ceiling division so `k` never decreases, and clamps `sell()` payouts strictly to live held B20 (`BulldotBondingCurve.t.sol`, `BulldotUpgrades.t.sol`, `BulldotInvariant.t.sol`).

### Price-Continuous Graduation & Surplus Burn

Graduation no longer drops the price: the Uniswap v4 pool opens at the curve's final price across all four stock configs. `_executeGraduation()` solves `tokensForLP = mulDiv(b20Balance, virtualTokenReserve, rawVirtualB20)` clamped to held token balance, seeds full-range LP within `<0.1%` of curve spot, and forwards unused surplus plus `<0.1%` dust to `0x...dEaD` inside `try/catch`, emitting `GraduationExcessBurned` (`BulldotGraduationContinuity.t.sol`).

### Policy-Safe Design & Fallbacks

Issuer compliance policies never freeze swaps, fee accrual, or graduation. When `isAuthorized` blocks `0x...dEaD` or the protocol fee receiver, [`BulldotBondingCurve.sol`](./contracts/src/BulldotBondingCurve.sol) wraps those transfers in `try/catch` so core trades succeed and blocked funds remain stranded safely inside immutable contracts, while [`BulldotFeeVault.sol`](./contracts/src/BulldotFeeVault.sol) buffers blocked creator or treasury claims for later withdrawal (`BulldotUpgrades.t.sol`, `BulldotFeeSystem.t.sol`).

### Pool Pre-Initialization Defense & Pending Retry

Pre-initializing the Uniswap v4 pool key in advance cannot brick curve buys or instant launches. Before initializing, `PoolStateLibrary` reads pool state via `extsload`: zero-liquidity pre-inits align for free via a callback `swap`, active pre-inits within `0.1%` (`BulldotV4Math.isPriceWithin10Bps`) reuse the pool without re-initializing, and off-price foreign liquidity enters non-reverting `pendingGraduation` or `pendingInstantPool` (emitting `PoolPreInitialized`, preserving curve trading, and isolating escrowed reserves) until anyone finalizes via `graduate()` or `retryInstantPool()` (`BulldotPreInitGriefing.t.sol`).

### Fee Vault & Community Stock Treasury

Creator fee routing cannot be hijacked or silently desynced between contracts. [`BulldotFeeVault.sol`](./contracts/src/BulldotFeeVault.sol) permanently locks its factory binding via one-time `setFactory` (`factoryLocked = true`), restricts registration to `BulldotFactory`, gates recipient changes via manager-only `redirectFeeRecipient`, and accounts for optional `0%–100%` Community Stock Treasury splits onchain (`BulldotFeeSystem.t.sol`, `BulldotUpgrades.t.sol`).

### Non-Custodial Router & Permanent LP Lock

Traders can enter with native ETH while launched pool liquidity stays permanently locked against rug pulls. [`BulldotRouter.sol`](./contracts/src/BulldotRouter.sol) holds zero persistent balances, routes atomic ETH↔Stock↔Token trades, decodes v4 reserves via `extsload`, and exposes itemized pre-trade fees through `getDetailedQuote`, while `BulldotBondingCurve` and [`BulldotFactory.sol`](./contracts/src/BulldotFactory.sol) omit any LP withdrawal or fee-collect functions (`BulldotRouter.t.sol`, `BulldotFactory.t.sol`).

---

## Contracts

| Contract | Role |
| :--- | :--- |
| [`BulldotFactory.sol`](./contracts/src/BulldotFactory.sol) | Allowlisted B20 launchpad gateway & instant pool escrow |
| [`BulldotCurveDeployer.sol`](./contracts/src/BulldotCurveDeployer.sol) | Stateless bytecode splitter deploying `BulldotBondingCurve` clones |
| [`BulldotBondingCurve.sol`](./contracts/src/BulldotBondingCurve.sol) | Canonical-share bonding curve & spot-continuous v4 migrator |
| [`BulldotFeeVault.sol`](./contracts/src/BulldotFeeVault.sol) | Fee recipient ledger, claim buffer & treasury accounting |
| [`BulldotRouter.sol`](./contracts/src/BulldotRouter.sol) | Atomic ETH <-> Stock <-> Token router & quoter |
| [`BulldotToken.sol`](./contracts/src/BulldotToken.sol) | Fixed 1B supply ERC-20 with EIP-2612 permit |
| [`BulldotV4Math.sol`](./contracts/src/libraries/BulldotV4Math.sol) | Fixed-point `sqrtPriceX96`, liquidity & 10 bps math |
| [`IUniswapV4Minimal.sol`](./contracts/src/interfaces/IUniswapV4Minimal.sol) | Uniswap v4 interfaces & `PoolStateLibrary` (`extsload`) reader |
| [`MockB20Stock.sol`](./contracts/src/mocks/MockB20Stock.sol) | Compliance-enabled testnet B20 stock mock with splits & dividends |

**Live Base Sepolia V5 Addresses** *(full registry details in [docs/DEPLOYMENTS.md](./docs/DEPLOYMENTS.md))*

- **BulldotFactory:** [`0x27769Cf321Fc1D3f152FfB4b553159FCDa667968`](https://sepolia.basescan.org/address/0x27769Cf321Fc1D3f152FfB4b553159FCDa667968)
- **BulldotRouter:** [`0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035`](https://sepolia.basescan.org/address/0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035)
- **BulldotFeeVault:** [`0xddCFe3659FDA518C0861632333341dcdf092098e`](https://sepolia.basescan.org/address/0xddCFe3659FDA518C0861632333341dcdf092098e)
- **BulldotCurveDeployer:** [`0xfd98189229Dd31C9169165F0f2156F0606CF04EF`](https://sepolia.basescan.org/address/0xfd98189229Dd31C9169165F0f2156F0606CF04EF)
- **MockB20Registry:** [`0x99813224EF359d79C03d7616151d18BFb35560ac`](https://sepolia.basescan.org/address/0x99813224EF359d79C03d7616151d18BFb35560ac)
- **Uniswap v4 PoolManager:** [`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`](https://sepolia.basescan.org/address/0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408)
- **bCOIN / Feed:** [`0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad`](https://sepolia.basescan.org/address/0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad) / [`0xF005E7FED6436CF4Fb688AaFdAa840b58824e657`](https://sepolia.basescan.org/address/0xF005E7FED6436CF4Fb688AaFdAa840b58824e657)
- **bNVDA / Feed:** [`0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB`](https://sepolia.basescan.org/address/0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB) / [`0x55F87d464E74a175b11F4Aa49d14d21d45167007`](https://sepolia.basescan.org/address/0x55F87d464E74a175b11F4Aa49d14d21d45167007)
- **bAAPL / Feed:** [`0xD9F9Fe1490ab530049C94a96aDf554F9712A6711`](https://sepolia.basescan.org/address/0xD9F9Fe1490ab530049C94a96aDf554F9712A6711) / [`0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684`](https://sepolia.basescan.org/address/0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684)
- **bTSLA / Feed:** [`0x22E92da49D089219a0c5422d8D32235c0bd800F4`](https://sepolia.basescan.org/address/0x22E92da49D089219a0c5422d8D32235c0bd800F4) / [`0x3f28CCF46691836218253Be7F988D1d02e0cf355`](https://sepolia.basescan.org/address/0x3f28CCF46691836218253Be7F988D1d02e0cf355)

**Fee Schedule:**

- **Creator fee:** `0%–2.50%` on curve trades and instant initialization, split `0%–100%` to the optional stock treasury.
- **Protocol fee:** `0.10%` on Base Sepolia (`0%` on Mainnet), hard-capped at `<= 10 bps`.
- **Uniswap v4 pools:** `0.05%` on ETH/Stock hops and `0.30%` on permanently locked Token/Stock pools.

---

## Security and Testing

All 9 Foundry test suites pass (`78` test and invariant checks listed by `forge test --list --offline`: `72` local offline tests plus `6` `BaseSepoliaForkTest` fork tests; `0` failed, `0` skipped — note `forge test` prints `76` footer rows because it groups `BulldotInvariantTest`'s 3 invariants into one invariant campaign pass):

- `BulldotFactoryTest` (`11` tests): launch validation, allowlist checks, treasury config, per-stock caps.
- `BulldotBondingCurveTest` (`8` tests): curve swaps, multiplier solvency, protocol fee caps, max-wallet speed bump.
- `BulldotRouterTest` (`8` tests): ETH/Stock/Token 2-hop routing, itemized `getDetailedQuote`, deadlines.
- `BulldotFeeSystemTest` (`12` tests): Vault factory lock, single-source redirects, manager governance, buffered claims.
- `BulldotPreInitGriefingTest` (`9` tests): exact pre-init, zero-liquidity swap reset, foreign-LP pending fallback and retry.
- `BulldotUpgradesTest` (`12` tests): compliance block resilience, stock splits, reverse-split auto-graduation, equity feeds.
- `BulldotGraduationContinuityTest` (`6` tests): `<0.1%` spot continuity across all 4 stock configs and `256` fuzz runs.
- `BulldotInvariantTest` (`6` checks: `3` invariants over `128,000` randomized buy/sell/multiplier calls with `0` reverts + `3` fuzz properties at `256` runs each): proves monotonic `k`, `200M` migration reserve preservation, and supply conservation.
- `BaseSepoliaForkTest` (`6` tests): live fork integration executing launches, splits, and swaps against Base Sepolia's deployed Uniswap v4 `PoolManager` (`0x05E73354...`).

**Known limitations** *(full matrix in [docs/SECURITY_MODEL.md](./docs/SECURITY_MODEL.md))*

- **Unaudited codebase:** Smart contracts have not undergone an external third-party security audit.
- **Mock testnet registry & feeds:** Base Sepolia uses `MockB20Registry`, `MockB20Stock` faucets, and `MockEquityPriceFeed`.
- **US-person restrictions & geo-gating:** Real Coinbase B20 assets enforce KYC and jurisdictional transfer allowlists (`isAuthorized`). On the testnet web UI, `x-vercel-ip-country` sets a `geo_us` cookie so detected US visitors see a persistent read-only banner with all transacting controls disabled, while non-US visitors complete a one-time self-attestation before transacting (see [`/terms`](web/src/app/terms/page.tsx)). IP geolocation is a best-effort control, not a guarantee.
- **Market-hours divergence:** US equities trade Mon–Fri 09:30–16:00 ET while AMM pools clear 24/7, allowing off-hours price drift.
- **Locked LP fees:** Swap fees accrued inside permanently locked Uniswap v4 LP positions compound inside `PoolManager` forever and cannot be withdrawn.
- **Foreign-liquidity pre-init blocking:** Active off-price foreign liquidity in a pre-initialized v4 pool pauses migration in `pendingGraduation` / `pendingInstantPool` until removed or arbitraged within `0.1%`.

---

## Status

- **Live on Base Sepolia (`84532`):**
  - V5 `BulldotFactory`, `BulldotRouter`, `BulldotFeeVault` (`factoryLocked = true`), `BulldotCurveDeployer`, and `0.05%` seeded ETH/Stock v4 pools.
  - Next.js 14 frontend at [`https://bulldot.xyz`](https://bulldot.xyz) pointing to Base Sepolia V5 contracts, with read-only US IP geo-gating (`geo_us` cookie from `x-vercel-ip-country`), one-time non-US attestation before first transaction, and a [`/terms`](web/src/app/terms/page.tsx) disclosure page (IP geolocation is a best-effort control, not a guarantee).
- **Mocked on Testnet:**
  - `MockB20Registry`, compliance-mocked B20 stocks (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`), and `MockEquityPriceFeed`.
- **Pending for Base Mainnet (`8453`):**
  - Not mainnet ready — paused (`protocolFeeBps = 0`) pending a production Coinbase B20 policy interface adapter, production equity/market-hours feeds, and an external security audit.

---

## Repository Layout

```text
bulldotxyz/
├── .github/                  # Issue/PR templates & CI workflow
├── contracts/
│   ├── config/               # Network configs (84532.json live V5, 8453.json paused)
│   ├── script/               # DeployV5.s.sol, DemoFlow.s.sol, & legacy/ archive
│   ├── src/                  # Core Solidity 0.8.26 contracts, math, interfaces, mocks
│   └── test/                 # 9 Foundry test suites & invariant harness
├── docs/
│   ├── assets/               # Emblem SVG & asset notes
│   ├── ARCHITECTURE.md       # System design & canonical-share proofs
│   ├── DEMO.md               # Internal automated & UI walkthrough script
│   ├── DEPLOYMENTS.md        # Live Base Sepolia V5 addresses & fee schedule
│   ├── DEVELOPMENT.md        # Local setup, Foundry & web commands
│   ├── SECURITY_MODEL.md     # Threat model table & detailed limitations
│   └── TRACK_MAPPING.md      # Feature-to-code traceability table
├── web/                      # Next.js 14 • Wagmi v2 • Viem • RainbowKit client
├── CHANGELOG.md              # V1–V5 milestone history
├── CONTRIBUTING.md           # Contribution workflow & conventions
├── CODE_OF_CONDUCT.md        # Community code of conduct
├── LICENSE                   # MIT License
└── SECURITY.md               # Single security policy & disclosure process
```

## License and Contact

Released under the [MIT License](./LICENSE). Report security issues confidentially via GitHub Security Advisories as documented in [`SECURITY.md`](./SECURITY.md). Local setup and developer workflows live in [docs/DEVELOPMENT.md](./docs/DEVELOPMENT.md) and [`CONTRIBUTING.md`](./CONTRIBUTING.md).
