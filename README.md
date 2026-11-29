# bulldotxyz

**Stock-backed decentralized exchange and token launchpad on Base, paired exclusively with Coinbase Tokenized Stocks (B20 standard).**

---

## Status

> **Testnet Contracts (Live):** **V3** core protocol contracts are live on **Base Sepolia (`84532`)** starting at block `65112879`, wired to Base Sepolia's canonical Uniswap v4 `PoolManager` (`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`).
> **Verification Status:** `55 / 55` Foundry unit, fork, fuzz, and invariant tests plus automated `DemoFlow.s.sol` checks pass in repo.
> **Web App (Temporary):** [https://web-oak14.vercel.app](https://web-oak14.vercel.app) (`bulldot.xyz` domain rollout is in progress).
> **Base Mainnet (`8453`):** Paused (`protocolFeeBps = 0`) pending official Coinbase B20 contracts and security review.

### Live vs. Mocked vs. Pending Mainnet

| Component | Base Sepolia Testnet (`84532`) | Base Mainnet (`8453`) Readiness |
| :--- | :--- | :--- |
| **Core Launchpad & Router** | **Live V3** (`Factory`, `Router`, `FeeVault`, `CurveDeployer` deployed at blocks `65112879–65112884`) | Ready to deploy once B20 dependencies & audit sign-off complete |
| **Uniswap v4 `PoolManager`** | **Real** canonical Base Sepolia singleton (`0x05E73354...`) | Canonical Base Mainnet singleton (`0x498581fF...`) configured in `8453.json` |
| **B20 Equity Assets (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`)** | **Mocked** (`MockB20Stock`: faucet, `isAuthorized` blocking, `simulateStockSplit`, `applyDividendAdjustment`) | **Pending** official Coinbase B20 tokenized stock deployments |
| **B20 Registry & Price Feeds** | **Mocked** (`MockB20Registry` + `MockEquityPriceFeed` Chainlink `AggregatorV3` & total-return mock) | **Pending** official Coinbase B20 registry & production Chainlink equity/market-hours feeds |
| **ETH <-> B20 Pool Depth** | **Shallow Testnet Seed** (All 4 ETH/Stock pools seeded & live on `PoolManager`: `bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`) | **Pending** deep initial market-maker / treasury seeding |

---

## Why bulldotxyz

Most on-chain launchpads pair new tokens exclusively against volatile native ETH or idle stablecoins. Base needed a launchpad primitive backed directly by productive equity representations:

- **Equity-Backed Reserves:** Every market deployed on `BulldotFactory` must pair with an allowlisted B20 tokenized stock (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`), anchoring pool reserves in tokenized public equities rather than circular token collateral.
- **One-Transaction ETH Onboarding:** Traders do not need to acquire B20 stocks beforehand. `BulldotRouter` routes atomic two-hop swaps (`ETH <-> B20 Stock <-> Token`) via Uniswap v4 `PoolManager`.
- **Corporate-Action & Compliance Resilience:** Tokenized equities enforce compliance allowlists (`isAuthorized`) and adjust multipliers for stock splits and dividends. `BulldotBondingCurve` tracks deposits and graduation targets in canonical shares (`tokensToShares()`), preventing stock splits or dividend multiplier adjustments from exhausting curve reserves or breaking sell solvency (sell payouts remain bounded by raw B20 balance, and post-split or dividend price adjustments settle through external arbitrage).
- **Locked Liquidity & Disclosed Fees:** Full-range Uniswap v4 liquidity is held permanently inside immutable lock contracts (`BulldotFactory` / `BulldotBondingCurve`), with optional Community Stock Treasury splits settled transparently via `BulldotFeeVault`.

---

## Core Features

- **Dual Launch Modes:**
  - **Fair Launch Bonding Curve:** Zero upfront capital required. Allocates `800M` curve tokens (`200M` reserved for LP out of a fixed `1B` supply) and automatically performs **price-continuous graduation** to Uniswap v4 once the per-stock canonical-share threshold accumulates, burning any unmatched surplus supply to `0x...dEaD` so initial pool spot matches the curve's final spot price.
  - **Instant Uniswap v4 Pool:** Deploys a fixed-supply `1B` ERC-20 token paired with an initial B20 equity deposit into a `0.30%` pool in Uniswap v4 `PoolManager` with permanent liquidity lock.
- **Per-Stock Scaled Thresholds:** `BulldotFactory` configures `initialVirtualShares` and `targetShares` per equity ticker scaled to reference share price (e.g., `~40 sh` for `bCOIN` vs `~71 sh` for `bNVDA` toward a comparable ~$10k USD target), enforced against mathematical supply conservation (`TOTAL_CURVE_TOKENS * (init + target) >= VIRTUAL_TOKENS * target`).
- **Pre-Trade Unified Fee Quotes & Community Stock Treasury:** `BulldotRouter.getDetailedQuote` returns an itemized pre-trade fee breakdown (`creatorFee`, `poolFee`, `ethHopFee`, `protocolFee`, `totalFee`). Creators can allocate a disclosed percentage (`0%–100%`) of creator fees to a **Community Stock Treasury** with public receipt, settlement, and contribution tracking in `BulldotFeeVault`.
- **Canonical-Share AMM With Ceiling Rounding:** Curve swaps convert net B20 deposits via `tokensToShares()`, cap graduation oversubscription cleanly across arbitrary multipliers (`_sharesToTokensCeil`), and enforce ceiling constant-product rounding so zero free B20 can be extracted via rounding loops.
- **Temporary Curve-Phase Speed Bump:** Optional `maxWalletBps` per-address balance limit during bonding-curve trading (automatically inactive after graduation). Described honestly: **it adds friction against single-wallet sniping, but can be bypassed by splitting purchases across multiple wallets**.

---

## Architecture Overview

```text
                        ┌────────────────────────────────────┐
                        │       bulldotxyz Web Client        │
                        │  Next.js 14 • Wagmi • Viem • RK    │
                        └──────────────────┬─────────────────┘
                                           │
                                           ▼
                        ┌────────────────────────────────────┐
                        │          BulldotRouter.sol         │
                        │ - Atomic ETH <-> Stock <-> Meme    │
                        │ - Itemized getDetailedQuote        │
                        │ - Non-custodial excess refunds     │
                        └─────────┬─────────────────┬────────┘
                                  │                 │
           ┌──────────────────────┘                 └──────────────────────┐
           ▼                                                               ▼
┌──────────────────────────────────┐                            ┌──────────────────────────────────┐
│     BulldotBondingCurve.sol      │                            │       BulldotFactory.sol         │
│ - Canonical-share AMM            │◄─── deploys via ───────────│ - Verified B20 allowlist check   │
│ - Stock-scaled targetShares      │     CurveDeployer          │ - Per-stock threshold config     │
│ - Curve-phase wallet speed bump  │                            │ - Fair Curve & Instant v4 modes  │
└─────────────────┬────────────────┘                            └────────────────┬─────────────────┘
                  │ (At Target Shares)                                           │ (Instant Launch)
                  ▼                                                              ▼
       ┌───────────────────────────────────────────────────────────────────────────────────┐
       │                        Uniswap v4 PoolManager (Singleton)                         │
       │ - Full-range LP owned permanently by Curve/Factory lock contract (no withdraw/    │
       │   collect functions exist — 0.30% LP swap fees remain locked inside PoolManager)  │
       │ - Minimal rounding dust (<0.1%) sent safely via try to 0x...dEaD                  │
       └─────────────────────────────────────────┬─────────────────────────────────────────┘
                                                 │
                                                 ▼
                               ┌──────────────────────────────────┐
                               │       BulldotFeeVault.sol        │
                               │ - Creator payouts & buffering    │
                               │ - Community Stock Treasury split │
                               │ - Permissionless settlement/burn │
                               └──────────────────────────────────┘
```

---

## Security Invariants & Fee Ownership

| Invariant | Guarantee | Contract |
| :--- | :--- | :--- |
| **Non-Custodial Router** | Router retains zero ETH or token balances across swaps; unused ETH settle change and graduation excess refund to `msg.sender` in the same call. | `BulldotRouter.sol` |
| **Locked LP & Fee Ownership** | Full-range Uniswap v4 LP positions are owned by immutable `BulldotFactory` (instant) and `BulldotBondingCurve` (graduated) contracts that contain zero decrease-liquidity or fee-collect functions. **Neither creators, admins, nor the protocol earn post-graduation 0.30% v4 LP swap fees** — those fees stay locked in `PoolManager` permanently deepening pool depth. | `BulldotFactory.sol`, `BulldotBondingCurve.sol` |
| **Policy-Resilient Dust & Fee Buffering** | If B20 compliance blocks a `feeRecipient`, `protocolFeeRecipient`, or `0x...dEaD`, curve trades/graduations do not brick: fees buffer safely in `BulldotFeeVault`, and sub-0.1% rounding dust stays stranded in the immutable lock contract if `0x...dEaD` reverts. | `BulldotFeeVault.sol`, `BulldotBondingCurve.sol` |
| **Curve Solvency & Rounding** | Canonical constant-product AMM uses ceiling rounding on reserves and bounds sell payouts by `b20Stock.balanceOf(curve)`. Fuzz & stateful invariant tests verify zero rounding extraction profit across splits and zero `InsufficientReserve` overflows. | `BulldotBondingCurve.sol`, `BulldotInvariant.t.sol` |
| **Hard-Capped Fees** | Creator fee `<= 2.50%` (`250 bps`); protocol fee `<= 0.10%` (`10 bps` on Base Sepolia, `0 bps` on Base Mainnet). | `BulldotFactory.sol`, `BulldotBondingCurve.sol` |

---

## Risks, Policy Restrictions & Disclosures

- **US-Person & Regulatory Restrictions:** Real Coinbase B20 tokenized stocks represent regulated tokenized equity instruments subject to issuer compliance, onboarding, and regional transfer restrictions (including US-person eligibility rules). Even though the DEX router and bonding curves are non-custodial smart contracts, underlying B20 token transfers check `isAuthorized(address)` on-chain.
- **Compliance Address Blocking (`isAuthorized`):** If Coinbase or an issuer policy flags a user wallet, router, lock contract, fee recipient, or `0x...dEaD` burn address as unauthorized, transfers touching that address revert with `AddressBlocked`. Blocked traders cannot move B20 tokens; blocked fee recipients accrue pending fees safely in `BulldotFeeVault` until redirected or unblocked.
- **Market-Hours Divergence Risk:** US equity cash markets operate Mon–Fri 09:30–16:00 ET, whereas on-chain AMMs trade 24/7. During weekends, holidays, and after-hours sessions, equity oracle reference prices remain stationary at the prior close while pool ratios can trade away from the next cash opening print.
- **Speed-Bump Limitations:** The curve-phase `maxWalletBps` setting is a per-address cap, not Sybil-resistant identity verification; determined buyers can bypass it using multiple addresses.
- **Testnet Mocks & Unaudited Code:** On Base Sepolia, B20 stocks, registries, and Chainlink equity feeds are mock contracts with public faucets. Smart contracts have not yet undergone a third-party production security audit prior to Base Mainnet activation.

---

## Network Configuration

| Parameter | Base Sepolia (Testnet) | Base Mainnet |
| :--- | :--- | :--- |
| **Chain ID** | `84532` | `8453` |
| **Primary RPC** | `https://base-sepolia-rpc.publicnode.com` (`https://sepolia.base.org`) | `https://base-rpc.publicnode.com` (`https://mainnet.base.org`) |
| **Explorer** | [sepolia.basescan.org](https://sepolia.basescan.org) | [basescan.org](https://basescan.org) |
| **Status** | **Live V3 Deployed (Block `65112879`)** | **Paused** (`0 bps` protocol fee) |
| **Protocol Treasury Fee** | `0.10%` (`10 bps` max) -> `0xc96147c68ca8e153e70B3bC4745b8d974bDd212A` | `0.00%` (`0 bps`) |
| **Uniswap v4 `PoolManager`** | `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408` | `0x498581fF718922c3f8e6Ac1447f5c0994264F0F9` |
| **Uniswap v4 `PositionManager`** | `0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80` | `0x7C40c31F41609b77Ecdc5222E42b8e3a2B79A63f` |
| **Permit2** | `0x000000000022D473030F116dDEE9F6B43aC78BA3` | `0x000000000022D473030F116dDEE9F6B43aC78BA3` |
| **BulldotFactory (Live V3)** | `0xb76bCd134fCE9Eb35972f44F9AD23e90Dce0259E` | Pending Mainnet Rollout |
| **BulldotRouter (Live V3)** | `0x93ec33F6d0518230a422e0E86818De5b3f26664B` | Pending Mainnet Rollout |
| **BulldotFeeVault (Live V3)** | `0x65f7c8446843bda466b13481Ca34BBD1c0d24D1F` | Pending Mainnet Rollout |
| **BulldotCurveDeployer (Live V3)** | `0x00899472a8062B59aa285c230f23f4B92022b1E7` | Pending Mainnet Rollout |
| **Mock B20 Registry (V3)** | `0x72174675b860E412Be29440F60b05281Ca1a9B88` | Pending Mainnet Rollout |

### Base Sepolia V3 Mock B20 Tokens & Equity Feeds
- `bCOIN`: `0x420cd9F34938c5De324829da7Ae40B9EE9DdfbB2` (`Feed`: `0x89eD3E999dd6727D6182ab2664B4779e8595a2c1`)
- `bNVDA`: `0x5a9c27171B9Db2c96b3368E0Ee30B815322F9746` (`Feed`: `0xf8dE91C4f2c9E30CA1a73eE2AfDFFEf6BF6893a8`)
- `bAAPL`: `0x552ddD976dd1017baF43cCf68389a6749a95f338` (`Feed`: `0xb8e95e1b3c6379659A299EDF88a9fB11e81c76A5`)
- `bTSLA`: `0xCD5F17a2B0E3709F0C46F21D57Ef814be48C43E0` (`Feed`: `0xDCFeEa92B47D75b474650F16DfbC8403F971752C`)

---

## Getting Started

### Prerequisites
- [Foundry](https://getfoundry.sh/) (`forge`, `cast`)
- Node.js `v20+` and `npm`

### 1. Smart Contracts & Automated Base Sepolia Demo (`contracts/`)
```powershell
cd contracts
$env:BASE_SEPOLIA_RPC_URL="https://base-sepolia-rpc.publicnode.com"
forge build --sizes
forge test -vv
```
End-to-end automated Base Sepolia demo (launch with Community Stock Treasury, ETH swap, mid-curve dividend + split multiplier change, `AddressBlocked` revert proof, Uniswap v4 graduation, and itemized fee report):
```powershell
cd contracts
.\script\run-demo-base-sepolia.ps1
# Add -Broadcast with $env:DEPLOYER_PRIVATE_KEY set to broadcast live transactions
```
Suite coverage (`55 / 55` tests across 7 suites): `BulldotBondingCurve.t.sol`, `BulldotFactory.t.sol`, `BulldotRouter.t.sol`, `BulldotFeeSystem.t.sol`, `BulldotUpgrades.t.sol`, `BulldotInvariant.t.sol` (including 128,000 stateful invariant calls), and `BaseSepoliaFork.t.sol`.

### 2. Web Application (`web/`)
```powershell
cd web
npm install
npm run dev
```
Production verification:
```powershell
cd web
npm run build
```

---

## License

MIT License. Open source and free for the Ethereum and Base community.
