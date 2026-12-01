# Architecture Overview

`bulldotxyz` is a stock-backed decentralized exchange and dual-mode token launchpad built for Base and settled directly into **Uniswap v4 `PoolManager`**. Every market pairs a fixed-supply (`1,000,000,000` tokens) ERC-20 token with an allowlisted Coinbase B20 tokenized public equity (`bCOIN`, `bNVDA`, `bAAPL`, `bTSLA`).

## System Components

| Contract | Purpose | Mutability / Custody |
| :--- | :--- | :--- |
| **`BulldotFactory`** | Gateway deploying bonding curves (via `BulldotCurveDeployer`) and instant Uniswap v4 pools against verified B20 stocks (`IB20Registry` or allowlist). Holds zero withdrawals for instant v4 LP positions. | Owner renounceable; `MAX_PROTOCOL_FEE_BPS = 10` (`0.10%`); paused at `0 bps` on Base Mainnet (`8453`). |
| **`BulldotCurveDeployer`** | Stateless factory helper isolating `BulldotBondingCurve` creation bytecode so `BulldotFactory` remains under EIP-170 (`24,576` bytes). | Stateless, non-custodial. |
| **`BulldotBondingCurve`** | Canonical-share constant-product AMM (`k = virtualSharesReserve * virtualTokenReserve`) with per-stock graduation targets and **price-continuous graduation** into Uniswap v4 `PoolManager`. | Immutable instance; no LP withdrawal or fee collection methods. |
| **`BulldotRouter`** | Unified non-custodial router executing atomic 2-hop swaps (`ETH <-> B20 Stock <-> Community Token`), itemized pre-trade quotes (`getDetailedQuote`), and `extsload` reserve reads. | Owner-configurable ETH pool fee tiers (`hooks` locked to `address(0)`); zero balance retention. |
| **`BulldotFeeVault`** | Single source of truth for creator fee recipients (`feeRecipients`), token managers (`tokenManagers`), multiplier-aware metrics, and disclosed Community Stock Treasury splits. | Non-admin (`deployer`-gated one-time `setFactory` sets `factoryLocked = true`; `registerToken` callable only by `factory`). |
| **`BulldotToken`** | Fixed-supply `1B` ERC-20 token minted once to the factory upon launch with EIP-2612 `permit` and malleability guards. | Fixed supply; zero mint/burn admin hooks. |
| **`BulldotV4Math`** | Pure fixed-point math library computing `sqrtPriceX96`, full-range liquidity with a `0.1%` settle safety margin, virtual reserves, and 512-bit `mulDiv`. | Pure internal library. |

## Architecture Diagram

```mermaid
flowchart TB
    Web["bulldotxyz Web Client<br/>Next.js 14 • Wagmi • Viem"] --> Router["BulldotRouter.sol<br/>Atomic 2-Hop Swaps & getDetailedQuote"]
    Router -->|"Pre-Graduation"| Curve["BulldotBondingCurve.sol<br/>Canonical-Share AMM + Price-Continuous Graduation"]
    Router -->|"Post-Graduation / Instant / ETH↔Stock"| PM["Uniswap v4 PoolManager<br/>Singleton (hooks = address(0))"]
    Factory["BulldotFactory.sol<br/>B20 Registry + Per-Stock Config"] -->|"deployCurve()"| Deployer["BulldotCurveDeployer.sol"]
    Deployer -->|"deploys"| Curve
    Factory -->|"registerToken() (factory-gated)"| Vault["BulldotFeeVault.sol<br/>Single Source of Truth + Stock Treasury Split"]
    Factory -->|"Instant Pool"| PM
    Curve -->|"Target Shares Reached"| PM
    Curve -->|"Creator Fees"| Vault
    Curve -->|"Unmatched Surplus + Dust"| Dead["0x...dEaD (try/catch)"]
```

## Canonical-Share AMM & Multiplier Invariance

Real Coinbase tokenized equities implement corporate actions via a dynamic `multiplier` (scaled to `1e18 = 1.0x`), affecting stock splits and dividend adjustments:

- **`tokensToShares(rawAmount)`** converts raw ERC-20 B20 units into canonical equity share exposure.
- **`sharesToTokens(shareAmount)`** converts canonical shares back into raw B20 token units at the live multiplier.

During curve trading:
1. Net B20 inputs convert via `tokensToShares(netB20)` before stepping the constant-product state `(virtualSharesReserve, virtualTokenReserve)` with ceiling rounding (`(k + newRes - 1) / newRes`) so `k` never decreases from integer division.
2. Curve graduation progress tracks `totalSharesAccumulated() = tokensToShares(totalB20Deposited)` against the stock's scaled `targetShares`.
3. Every pair enforces at deployment:
   $$\text{TOTAL\_CURVE\_TOKENS} \cdot (\text{init} + \text{target}) \ge \text{VIRTUAL\_TOKENS} \cdot \text{target}$$
   guaranteeing the `200,000,000` (`MIGRATION_TOKENS`) reserve is preserved under normal progression, while `sell` payouts remain bounded by actual `b20Stock.balanceOf(address(curve))`.

## Price-Continuous Graduation

Prior to V4, `_executeGraduation()` paired all remaining curve + migration tokens against collected B20, opening the Uniswap v4 pool ~23.6% below the curve's final spot price.

In the current protocol (`V5`, introduced in `V4`), `BulldotBondingCurve._executeGraduation()` eliminates the graduation cliff:
1. Computes final curve spot in raw B20 per token: `rawVirtualB20 = _sharesToTokens(virtualSharesReserve)`.
2. Matches LP token depth cleanly to spot:
   $$\text{tokensForLP} = \left\lfloor \frac{\text{b20Balance} \cdot \text{virtualTokenReserve}}{\text{rawVirtualB20}} \right\rfloor$$
   If `tokensForLP > tokenBalance` (e.g., after a downward reverse-split multiplier shift auto-graduates early), `tokensForLP` is clamped to `tokenBalance` and `b20ForLP` is reduced to `mulDiv(tokenBalance, rawVirtualB20, virtualTokenReserve)`.
3. Derives `sqrtPriceX96` from the sorted matched `(amount0, amount1)` pair, initializes the pool, and mints full-range LP locked permanently inside the immutable curve contract.
4. Forwards all unmatched surplus tokens/B20 plus `<0.1%` liquidity-rounding dust to `PERMANENT_DEAD` (`0x...dEaD`) inside policy-resilient `try/catch` blocks and emits `GraduationExcessBurned(token, b20Stock, tokensBurned, b20Burned)`.

## Fee Routing & `BulldotFeeVault`

- `BulldotFeeVault` enforces a one-time `deployer`-gated `setFactory(factory)` setter (`factoryLocked = true`, reverting with `FactoryAlreadyLocked` thereafter).
- `registerToken` is restricted strictly to `factory`, and `depositFeeFor` reverts with `TokenNotRegistered` for unregistered tokens.
- Only `tokenManagers[token]` can call `redirectFeeRecipient` or `configureCommunityTreasury`; after `renounceTokenManager`, fee routing is permanently immutable.
- Both the bonding curve and frontend read active recipients directly from `BulldotFeeVault.feeRecipients(token)`.

## Pre-Initialization Griefing Defense (V5)

- `PoolStateLibrary.getPoolState(poolManager, key)` reads `(initialized, sqrtPriceX96, liquidity)` directly via `extsload` at `POOLS_SLOT` (`bytes32(uint256(6))`).
- Both `BulldotBondingCurve._executeGraduation()` and `BulldotFactory._trySeedAndSweepInstantPool()` branch safely on live pool state:
  - **Uninitialized:** calls `PoolManager.initialize` and mints full-range LP at target `sqrtPriceX96`.
  - **Pre-initialized with `liquidity == 0`:** skips `initialize`, executes a zero-liquidity `swap` (`amountSpecified = -1`) inside `unlockCallback` toward target `sqrtPriceX96` (skipped if exact match), verifies `swapDelta == 0` and `BulldotV4Math.isPriceWithin10Bps`, and seeds full-range LP.
  - **Pre-initialized with active liquidity within `0.1%` (`<= 10 bps`):** skips `initialize` and seeds full-range LP sized to live `curSqrt`.
  - **Foreign liquidity `> 0.1%` off target (or blocking concentrated tick):** enters non-reverting `pendingGraduation` (on curve, cleared if `sell()` drops below `targetShares`) or `pendingInstantPool[token]` (on factory, isolating escrowed reserves per pool), emits `PoolPreInitialized(token, currentSqrtPriceX96)`, and permits anyone to finalize via `graduate()` or `retryInstantPool(token)` once conditions clear.
