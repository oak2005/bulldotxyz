<p align="center">
  <img src="./docs/assets/logo.svg" alt="bulldotxyz emblem" width="88" />
</p>

<h1 align="center">bulldotxyz</h1>

<p align="center">
  <strong>Stock-backed decentralized exchange and token launchpad on Base, paired exclusively with Coinbase Tokenized Stocks (B20 standard) and settled into Uniswap v4.</strong>
</p>

<p align="center">
  <a href="https://github.com/oak2005/bulldotxyz/actions/workflows/ci.yml"><img src="https://github.com/oak2005/bulldotxyz/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Solidity-0.8.26-363636?logo=solidity" alt="Solidity 0.8.26" />
  <img src="https://img.shields.io/badge/Foundry-forge%20%7C%20cast-orange" alt="Foundry" />
  <img src="https://img.shields.io/badge/Next.js-14.2-black?logo=next.js" alt="Next.js 14" />
  <img src="https://img.shields.io/badge/Base%20Sepolia-84532-0052FF" alt="Base Sepolia 84532" />
  <img src="https://img.shields.io/badge/Foundry%20Tests-76%2F76%20passing-00E599" alt="76/76 Tests Passing" />
</p>

---

> ### Judge's Quick Path
>
> 1. **Live Web App (Base Sepolia):** [`https://web-oak14.vercel.app`](https://web-oak14.vercel.app) *(temporary host while `bulldot.xyz` domain rollout completes; repository rewired to live V5 Sepolia contracts at blocks `65686580–65686585`)*
> 2. **Demo Video:** <a id="demo-video-placeholder"></a>`[Placeholder — Walkthrough Video Pending Upload]` *(see step-by-step script in [`docs/DEMO.md`](./docs/DEMO.md))*
> 3. **One-Command Automated End-to-End Demo (against Base Sepolia Uniswap v4 `PoolManager`):**
>    ```powershell
>    cd contracts && forge script script/DemoFlow.s.sol:DemoFlowScript --rpc-url https://base-sepolia-rpc.publicnode.com --sender 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A -vvv
>    ```

---

## Table of Contents

- [Visual Walkthrough (Placeholders)](#-visual-walkthrough-placeholders)
- [What is bulldotxyz?](#-what-is-bulldotxyz)
- [Why Tokenized Stocks?](#-why-tokenized-stocks)
- [How It Works](#-how-it-works)
- [Stocks Maxxing Track 1 Mapping](#-stocks-maxxing-track-1-mapping)
- [Live vs. Mocked vs. Pending Mainnet](#-live-vs-mocked-vs-pending-mainnet)
- [Deployed Contracts (Base Sepolia `84532`)](#-deployed-contracts-base-sepolia-84532)
- [Protocol Fee Schedule](#-protocol-fee-schedule)
- [Security Invariants](#-security-invariants)
- [Risks & Disclosures](#-risks--disclosures)
- [Test Commands & Coverage](#-test-commands--coverage)
- [Repository Structure](#-repository-structure)
- [Documentation & Governance](#-documentation--governance)

---

## 📸 Visual Walkthrough (Placeholders)

> **Note:** Screenshot files below are **clearly marked placeholders** in [`docs/assets/`](./docs/assets/README.md). Live visual captures can be refreshed against the V5 deployment from [`DeployV5.s.sol`](./contracts/script/DeployV5.s.sol).

| View | Route | Placeholder Reference | What It Shows |
| :--- | :--- | :--- | :--- |
| **Launch Page** | `/launch` | `![Launch Page Placeholder](./docs/assets/launch-page.png)` | Equity selector (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`), Curve vs Instant v4 toggle, `0%–100%` Community Stock Treasury split |
| **Prices & Exposure Panel** | `/token/[address]` | `![Prices and Exposure Placeholder](./docs/assets/prices-exposure-panel.png)` | Spot vs Total-Return feed (`AGGREGATOR_V3_ABI`), `US Market Open/Closed` pill, `+/-10%` equity beta simulation (`PricesAndExposurePanel.tsx`) |
| **Graduation Progress** | `/token/[address]` | `![Graduation Progress Placeholder](./docs/assets/graduation-progress.png)` | Canonical shares accumulated vs per-stock scaled target and price-continuous Uniswap v4 status (`CurveProgressCard.tsx`) |
| **Itemized Fee Quote** | `/token/[address]` | `![Fee Quote Placeholder](./docs/assets/fee-quote.png)` | Pre-trade creator, protocol, pool, and ETH-hop breakdown (`BulldotRouter.getDetailedQuote`) |

---

## 🧠 What is bulldotxyz?

`bulldotxyz` is a dual-mode token launchpad and decentralized router on Base where **every market is denominated in an equity** rather than volatile native gas tokens alone:

- **Fair Bonding Curve Mode:** Launches a fixed-supply `1,000,000,000` `BulldotToken` (`800M` curve allocation, `200M` reserved for LP migration) with **zero upfront capital** and automatic **price-continuous graduation** into a permanent Uniswap v4 full-range pool once a stock's canonical share target accumulates.
- **Instant Uniswap v4 Pool Mode:** Pairs the full `1B` supply directly with an initial B20 stock deposit inside Uniswap v4 `PoolManager` with immutable LP lock.
- **Community Stock Treasuries & Fee Vault:** `BulldotFeeVault` serves as the single on-chain source of truth for fee recipients, manager controls, and disclosed `0%–100%` Community Stock Treasury splits with public contribution and settlement tracking.
- **Native ETH Onboarding:** `BulldotRouter` abstracts away acquiring stock tokens first via single-transaction 2-hop swaps (`ETH <-> B20 Stock <-> Community Token`) over `0.05%` ETH/Stock pools and `0.30%` Token/Stock pools in Uniswap v4.

---

## 📈 Why Tokenized Stocks?

Most on-chain launchpads bootstrap reflexive pools against native ETH or idle stablecoins. Tokenized public equities (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`) introduce productive equity-backed reserves, alongside real-world mechanics that standard AMMs break on:

1. **Dynamic Multipliers (Splits & Dividends):** Tokenized equities adjust token balances/denominations via `multiplier`, `tokensToShares()`, and `sharesToTokens()`. Counting curve progress and AMM invariants in **canonical shares** preserves solvency across splits and dividends.
2. **Per-Stock Dollar Normalization:** `$10k` of capital equals ~`40` `COIN` shares (`$250/sh`), ~`71` `NVDA` shares (`$140/sh`), ~`43` `AAPL` shares (`$230/sh`), or ~`29` `TSLA` shares (`$340/sh`). `BulldotFactory` configures `initialVirtualShares` and `targetShares` per equity ticker (`24/40`, `42/71`, `26/43`, `17/29`).
3. **Compliance Policy Resilience:** Regulated B20 stocks enforce `isAuthorized(account)`. When a recipient or `0x...dEaD` is blocked by compliance policy, `BulldotFeeVault` buffers creator/treasury balances safely and graduation surplus transfers execute inside `try/catch` without bricking swaps or migrations.

---

## ⚙️ How It Works

### Price-Continuous Graduation & Lifecycle Sequence

```mermaid
sequenceDiagram
    actor Creator
    actor Trader
    participant Router as BulldotRouter
    participant Factory as BulldotFactory
    participant Vault as BulldotFeeVault
    participant Curve as BulldotBondingCurve
    participant PM as Uniswap v4 PoolManager
    participant Dead as 0x...dEaD

    Creator->>Factory: createBondingCurveWithTreasury(params, treasury, bps)
    Factory->>Vault: registerToken(token, recipient, manager)
    Factory->>Curve: deployCurve(...) + fund 1B token supply

    Trader->>Router: swapEthForTokens(curve, b20Stock, ...)
    Router->>PM: Hop 1: Swap ETH -> B20 Stock (0.05% tier)
    Router->>Curve: Hop 2: buy(b20Amount) -> tokensToShares()
    Curve->>Vault: depositFeeFor(creatorFee) [reads feeRecipients(token)]
    Curve-->>Trader: Transfer community tokens + refund oversubscription

    Note over Curve,PM: Upon totalSharesAccumulated() >= targetShares:
    Curve->>Curve: Match (b20ForLP, tokensForLP) to spot = rawVirtualB20 / virtualTokenReserve
    Curve->>PM: initialize(key, spotSqrtPriceX96) + modifyLiquidity(fullRange)
    Curve->>Dead: try transfer(unusedTokens + dust) / try transfer(unusedB20 + dust)
    Curve-->>Factory: Emit Graduated(...) & GraduationExcessBurned(...)

    Trader->>Router: Post-graduation swapB20ForTokens / swapTokensForEth
    Router->>PM: Route directly via permanent Uniswap v4 pool (0.30% LP locked)
```

### Protocol Architecture

```mermaid
flowchart LR
    UI["Next.js 14 Web App<br/>(/launch, /explore, /token, /dashboard)"] --> Router["BulldotRouter<br/>Atomic 2-Hop ETH↔Stock↔Token"]
    Factory["BulldotFactory<br/>Allowlist + Per-Stock Config"] -->|"stateless deploy"| Deployer["BulldotCurveDeployer"]
    Deployer --> Curve["BulldotBondingCurve<br/>Canonical-Share AMM + Spot Grad"]
    Factory -->|"factory-only"| Vault["BulldotFeeVault<br/>Single Source of Truth + Treasury"]
    Router --> Curve
    Router --> PM["Uniswap v4 PoolManager<br/>(Singleton, hooks = 0x0)"]
    Curve -->|"price-continuous LP lock"| PM
    Factory -->|"instant LP lock"| PM
    Curve -->|"creator fees"| Vault
```

- **Price-Continuous Graduation (`BulldotBondingCurve._executeGraduation`):** Rather than dumping all remaining curve + migration tokens against accumulated B20 (which previously created a ~23.6% downward price cliff), the curve solves `tokensForLP = mulDiv(b20Balance, virtualTokenReserve, _sharesToTokens(virtualSharesReserve))`, caps cleanly against `tokenBalance` (preserving spot by scaling `b20ForLP` if bound), seeds Uniswap v4 at the exact curve spot price, and burns unmatched surplus tokens/B20 + `<0.1%` settling dust to `0x...dEaD` inside policy-safe `try/catch`.

---

## 🏆 Stocks Maxxing Track 1 Mapping

| Track 1 Concept | "Show us" Requirement | Contract & Function | Automated Test (`contracts/test/`) | Web UI Route |
| :--- | :--- | :--- | :--- | :--- |
| **1.1 Stock-Quoted Communities** | Launch a community token quoted directly against a tokenized stock (curve or instant pool) | `BulldotFactory.createBondingCurve` / `createInstantPool` | `BulldotFactoryTest::test_BondingCurveLaunchAndAutomatedMigration` | [`/launch`](./web/src/app/launch/page.tsx) |
| **1.1 Stock-Quoted Communities** | Scale curve graduation target to reference share price across equities | `BulldotFactory.setStockCurveConfig` (`24/40`, `42/71`, `26/43`, `17/29`) | `BulldotUpgradesTest::test_PerStockThresholds_ScaledToSharePrice` | [`/launch`](./web/src/app/launch/page.tsx), [`/explore`](./web/src/app/explore/page.tsx) |
| **1.1 Stock-Quoted Communities** | Graduate cleanly at final curve spot with zero cliff & zero sniper arbitrage | `BulldotBondingCurve._executeGraduation` | `BulldotGraduationContinuityTest::test_Continuity_AllFourPerStockConfigs`, `test_SnipingProtection_PostGraduationBuyerGetsNoCliffProfit` | [`/token/[address]`](./web/src/app/token/[address]/page.tsx) (`CurveProgressCard`) |
| **1.1 Stock-Quoted Communities** | Display spot vs total-return feed, market hours, and stock-beta exposure | `MockEquityPriceFeed.latestRoundData` / `totalReturnAnswer` / `isMarketOpen` | `BulldotUpgradesTest::test_EquityPriceFeed_TotalReturnAndMarketClosed` | [`/token/[address]`](./web/src/app/token/[address]/page.tsx) (`PricesAndExposurePanel`) |
| **1.1 Stock-Quoted Communities** | Route ETH seamlessly through equity pools with itemized pre-trade fee breakdown | `BulldotRouter.swapEthForTokens` / `getDetailedQuote` | `BulldotRouterTest::test_RouterEthToStockToMemeBuyAndSell`, `BulldotUpgradesTest::test_FeeTransparency_DetailedQuoteBreakdown` | [`/token/[address]`](./web/src/app/token/[address]/page.tsx) |
| **1.1 Stock-Quoted Communities** | Preserve solvency & continuity across splits, dividends, and compliance policy blocks | `BulldotBondingCurve.buy` (`tokensToShares`) & `try/catch` burn | `BulldotGraduationContinuityTest::testFuzz_GraduationPriceContinuityAcrossMultipliersAndBuySizes`, `BulldotInvariantTest` (128k calls) | [`/token/[address]`](./web/src/app/token/[address]/page.tsx) |
| **1.2 Community Stock Treasury** | Configure a disclosed `%` of creator fees to accumulate tokenized stock in a public treasury | `BulldotFactory.createBondingCurveWithTreasury` -> `BulldotFeeVault.configureCommunityTreasury` | `BulldotUpgradesTest::test_CommunityStockTreasury_SplitSettleAndContribute` | [`/launch`](./web/src/app/launch/page.tsx), [`/dashboard`](./web/src/app/dashboard/page.tsx) |
| **1.2 Community Stock Treasury** | Redirect existing creator fees exclusively via vault & freeze immutably | `BulldotFeeVault.redirectFeeRecipient` / `renounceTokenManager` | `BulldotFeeSystemTest::test_CurveRedirectViaVaultUpdatesNextBuyAccrualAndCannotDisagree`, `test_TransferAndRenounceTokenManager` | [`/dashboard`](./web/src/app/dashboard/page.tsx) |
| **1.2 Community Stock Treasury** | Settle & contribute publicly to verified on-chain stock holdings ledger | `BulldotFeeVault.settleTreasuryAllocation` / `contributeToStockTreasury` / `getCommunityTreasuryMetrics` | `BulldotFeeSystemTest::test_FactoryRegistersAtomicallyAcrossAllLaunchModes` | [`/dashboard`](./web/src/app/dashboard/page.tsx) |

---

## 🔄 Live vs. Mocked vs. Pending Mainnet

| Component | Base Sepolia Testnet (`84532`) | Base Mainnet (`8453`) Status |
| :--- | :--- | :--- |
| **Core Contracts (`Factory`, `Router`, `FeeVault`, `CurveDeployer`)** | **Live V5** deployed at blocks `65686580–65686585` (price-continuous graduation, pre-init griefing defense, locked `FeeVault`). | Configured in [`8453.json`](./contracts/config/8453.json) (`protocolFeeBps = 0`); deployment paused pending mainnet blockers below. |
| **Uniswap v4 `PoolManager` & `PositionManager`** | **Real** canonical Base Sepolia singletons (`0x05E73354...`). | Canonical Base Mainnet singletons (`0x498581fF...`). |
| **Coinbase B20 Tokenized Stocks (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`)** | **Mocked** (`MockB20Stock` with faucet, `isAuthorized` toggle, `simulateStockSplit`, `applyDividendAdjustment`). | **Official Coinbase B20 tokenized stocks are already live on Base mainnet**; our mainnet blockers are: **(1)** an adapter for the real B20 interface (policy-ID based `isAuthorized`, native precompiles), **(2)** production equity price feeds, and **(3)** an external security review. |
| **B20 Registry & Equity Price Feeds** | **Mocked** (`MockB20Registry`, `MockEquityPriceFeed` implementing `AggregatorV3` + total-return & market-hours flags). | Blocked on **(1)** B20 interface/registry adapter & **(2)** production equity/market-hours oracle feeds. |
| **ETH <-> B20 Pool Liquidity** | **Seeded Testnet Pools** (`0.05%` fee tier funded live in `DeployV5` at block `65686585`). | Pending deep market-maker / initial treasury liquidity at launch. |

---

## 📜 Deployed Contracts (Base Sepolia `84532`)

> **Deployment Record:** **Live V5** deployed on Base Sepolia across blocks `65686580–65686585` (earliest mock tx `65686580`, core protocol & ETH/Stock pools settled at block `65686585`, recorded in [`contracts/config/84532.json`](./contracts/config/84532.json)).

| Contract | Purpose | Live Base Sepolia Address (V5) |
| :--- | :--- | :--- |
| **`BulldotFactory`** | Launchpad gateway, verified B20 allowlist, per-stock configs, pre-init safe instant LP lock & retry | [`0x27769Cf321Fc1D3f152FfB4b553159FCDa667968`](https://sepolia.basescan.org/address/0x27769Cf321Fc1D3f152FfB4b553159FCDa667968) |
| **`BulldotRouter`** | Atomic 2-hop ETH↔Stock↔Token swaps, `extsload` quotes, `getDetailedQuote` | [`0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035`](https://sepolia.basescan.org/address/0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035) |
| **`BulldotFeeVault`** | Fee recipient authority (`factoryLocked = true`), treasury split accounting, claim ledger | [`0xddCFe3659FDA518C0861632333341dcdf092098e`](https://sepolia.basescan.org/address/0xddCFe3659FDA518C0861632333341dcdf092098e) |
| **`BulldotCurveDeployer`** | Stateless bytecode splitter deploying `BulldotBondingCurve` clones | [`0xfd98189229Dd31C9169165F0f2156F0606CF04EF`](https://sepolia.basescan.org/address/0xfd98189229Dd31C9169165F0f2156F0606CF04EF) |
| **`MockB20Registry`** | Mock CUSIP/ticker/feed equity registry | [`0x99813224EF359d79C03d7616151d18BFb35560ac`](https://sepolia.basescan.org/address/0x99813224EF359d79C03d7616151d18BFb35560ac) |
| **Uniswap v4 `PoolManager`** | Canonical Base Sepolia singleton AMM engine | [`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`](https://sepolia.basescan.org/address/0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408) |
| **Protocol Treasury** | Hard-capped `0.10%` Sepolia treasury (`0.00%` on Mainnet) | [`0xc96147c68ca8e153e70B3bC4745b8d974bDd212A`](https://sepolia.basescan.org/address/0xc96147c68ca8e153e70B3bC4745b8d974bDd212A) |
| **Mock `bCOIN` / Feed** | Coinbase Stock Mock & COIN/USD Feed | [`0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad`](https://sepolia.basescan.org/address/0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad) / [`0xF005E7FED6436CF4Fb688AaFdAa840b58824e657`](https://sepolia.basescan.org/address/0xF005E7FED6436CF4Fb688AaFdAa840b58824e657) |
| **Mock `bNVDA` / Feed** | NVIDIA Stock Mock & NVDA/USD Feed | [`0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB`](https://sepolia.basescan.org/address/0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB) / [`0x55F87d464E74a175b11F4Aa49d14d21d45167007`](https://sepolia.basescan.org/address/0x55F87d464E74a175b11F4Aa49d14d21d45167007) |
| **Mock `bAAPL` / Feed** | Apple Stock Mock & AAPL/USD Feed | [`0xD9F9Fe1490ab530049C94a96aDf554F9712A6711`](https://sepolia.basescan.org/address/0xD9F9Fe1490ab530049C94a96aDf554F9712A6711) / [`0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684`](https://sepolia.basescan.org/address/0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684) |
| **Mock `bTSLA` / Feed** | Tesla Stock Mock & TSLA/USD Feed | [`0x22E92da49D089219a0c5422d8D32235c0bd800F4`](https://sepolia.basescan.org/address/0x22E92da49D089219a0c5422d8D32235c0bd800F4) / [`0x3f28CCF46691836218253Be7F988D1d02e0cf355`](https://sepolia.basescan.org/address/0x3f28CCF46691836218253Be7F988D1d02e0cf355) |

---

## 💸 Protocol Fee Schedule

| Flow / Fee Type | Rate | Destination & Custody |
| :--- | :--- | :--- |
| **Creator Fee (Curve & Instant Init)** | `0% – 2.50%` (`<= 250 bps`, set at launch) | Routed through `BulldotFeeVault`, split between Creator & optional Community Stock Treasury (`0%–100%`) |
| **Protocol Treasury Fee (Curve only)** | `0.10%` (`10 bps` on Base Sepolia; `0 bps` on Mainnet, hard-capped `<= 10 bps`) | `protocolFeeRecipient` (skipped gracefully via `try/catch` if blocked by B20 policy) |
| **ETH <-> B20 Stock Hop (v4)** | `0.05%` (`500` pool fee, `tickSpacing = 10`) | Locked inside Uniswap v4 `PoolManager` LP positions |
| **Post-Graduation / Instant Swap (v4)** | `0.30%` (`3000` pool fee, `tickSpacing = 60`) | Permanently locked inside immutable curve / factory Uniswap v4 LP positions (**0% protocol/creator cut**) |

---

## 🔒 Security Invariants

1. **Price-Continuous Graduation:** Pool initialization matches `rawVirtualB20 / virtualTokenReserve` within `<0.1%`, preventing immediate cliff arbitrage (`BulldotGraduationContinuity.t.sol`).
2. **Single-Source Fee Authority:** `BulldotFeeVault` is the sole authority for recipients (`feeRecipients`) and registration (`registerToken` gated to `factory`; `setFactory` gated one-time with `factoryLocked = true`; `depositFeeFor` reverts `TokenNotRegistered`).
3. **Permanent LP Lock:** `BulldotFactory` and `BulldotBondingCurve` expose zero liquidity-decrease, burn-LP, or fee-collection methods; `100%` of post-graduation swap depth stays in Uniswap v4 forever.
4. **Non-Custodial Router & Solvency:** `BulldotRouter` holds zero persistent balances, refunds oversubscribed graduation deposits atomically, and curve sell payouts clamp strictly to `b20Stock.balanceOf(curve)` while `k` grows monotonically (`invariant_ConstantProductMonotonicityBeforeGraduation`, `invariant_TokenSupplyConservation`).
5. **Pre-Initialization Griefing Defense:** `PoolStateLibrary` inspects `PoolManager` via `extsload` before seeding pools; zero-liquidity pre-inits reset `sqrtPriceX96` for free via `swap`, active pools within `0.1%` (`<= 10 bps`) skip `initialize`, and off-price foreign liquidity enters non-reverting `pendingGraduation` / `pendingInstantPool` with permissionless retry (`BulldotPreInitGriefing.t.sol`).

---

## ⚠️ Risks & Disclosures

- **Unaudited Contracts:** Code has not received a third-party external audit; do not deploy with real funds on mainnet prior to audit completion.
- **US-Person & Regulatory Restrictions:** Official B20 stocks enforce jurisdictional compliance and KYC/onboarding policies (`isAuthorized`). Flagged wallets revert (`AddressBlocked`); blocked fee/burn recipients safely preserve funds without halting swaps.
- **US Equity Market-Hours Divergence:** Equity cash sessions run Mon–Fri 09:30–16:00 ET while AMMs trade 24/7; pool prices can diverge from prior close oracle answers overnight and on weekends.
- **Anti-Sniper Speed Bump Limits:** Curve-phase `maxWalletBps` caps balance per wallet address only during curve trading (inactive after graduation) and does not block Sybil multi-wallet splitting.

---

## 🧪 Test Commands & Coverage

```powershell
# Smart contracts
cd contracts
forge fmt --check
forge build --sizes
forge test --offline
forge snapshot --offline --no-match-contract BaseSepoliaForkTest

# Web frontend
cd ..\web
npm ci
npm run lint
npm run build
```

### Contract Coverage Summary (`forge coverage --ir-minimum --report summary --offline --no-match-contract BaseSepoliaForkTest`)

| File | Lines | Statements | Functions |
| :--- | :--- | :--- | :--- |
| `src/BulldotCurveDeployer.sol` | `100.00%` (`2/2`) | `100.00%` (`1/1`) | `100.00%` (`1/1`) |
| `src/interfaces/IUniswapV4Minimal.sol` | `100.00%` (`9/9`) | `100.00%` (`9/9`) | `100.00%` (`2/2`) |
| `src/BulldotFeeVault.sol` | `96.73%` (`148/153`) | `83.60%` (`158/189`) | `100.00%` (`15/15`) |
| `src/BulldotRouter.sol` | `91.32%` (`263/288`) | `83.26%` (`358/430`) | `85.19%` (`23/27`) |
| `src/BulldotBondingCurve.sol` | `90.44%` (`265/293`) | `84.92%` (`338/398`) | `94.74%` (`18/19`) |
| `src/BulldotFactory.sol` | `82.88%` (`184/222`) | `79.41%` (`216/272`) | `78.26%` (`18/23`) |
| `src/BulldotToken.sol` | `70.45%` (`31/44`) | `50.00%` (`26/52`) | `75.00%` (`6/8`) |
| `src/libraries/BulldotV4Math.sol` | `65.15%` (`43/66`) | `67.82%` (`59/87`) | `100.00%` (`7/7`) |
| **Repo Total (incl. deploy scripts)** | **`67.48%`** (`1187/1759`) | **`62.32%`** (`1411/2264`) | **`81.65%`** (`129/158`) |

*Full test run: `76 / 76` tests passing across `9` suites (`BulldotBondingCurveTest`, `BulldotFactoryTest`, `BulldotFeeSystemTest`, `BulldotRouterTest`, `BulldotUpgradesTest`, `BulldotGraduationContinuityTest`, `BulldotPreInitGriefingTest`, `BulldotInvariantTest` with `128,000` calls & `0` reverts, and `BaseSepoliaForkTest`).*

---

## 📁 Repository Structure

```text
bulldotxyz/
├── .github/
│   ├── ISSUE_TEMPLATE/        # Bug report & feature request templates
│   ├── PULL_REQUEST_TEMPLATE.md
│   └── workflows/ci.yml       # Foundry format/build/test + Next.js lint/build CI
├── contracts/
│   ├── config/                # 84532.json (Sepolia V5 live) & 8453.json (Mainnet paused)
│   ├── script/                # Deploy.s.sol, DeployV3.s.sol, DeployV4.s.sol, DeployV5.s.sol, DemoFlow.s.sol
│   ├── src/                   # Core Solidity 0.8.26 contracts, interfaces, math, & testnet mocks
│   ├── test/                  # 9 test suites (unit, continuity, pre-init, upgrade, fork, 128k invariant)
│   ├── .gas-snapshot          # Gas benchmark snapshot (forge snapshot)
│   └── foundry.toml
├── docs/
│   ├── ARCHITECTURE.md        # Contract mechanics, canonical shares & graduation proof
│   ├── SECURITY.md            # Threat model, invariants, & responsible disclosure
│   ├── DEMO.md                # Automated & UI demo guide
│   └── assets/                # Brand SVG logo + screenshot placeholder guide
├── web/                       # Next.js 14 • Wagmi v2 • Viem • RainbowKit frontend
├── .env.example               # Placeholder environment variables
├── CHANGELOG.md               # V1–V5 changelog
├── CODE_OF_CONDUCT.md
├── CONTRIBUTING.md
├── LICENSE                    # MIT License
└── SECURITY.md
```

---

## 📚 Documentation & Governance

- [Architecture Specification](./docs/ARCHITECTURE.md)
- [Security Threat Model & Disclosures](./docs/SECURITY.md) & [Security Policy](./SECURITY.md)
- [Step-by-Step Demo Script](./docs/DEMO.md)
- [Changelog (`v0.1.0` -> `v0.5.0-testnet`)](./CHANGELOG.md)
- [Contributing Guidelines](./CONTRIBUTING.md) • [Code of Conduct](./CODE_OF_CONDUCT.md) • [MIT License](./LICENSE)
