# Changelog

All notable protocol and frontend milestones across V1 through V4 are documented below.

## [v0.4.0-testnet] - 2026-11-29 (V4 Upgrade)

### Fixed
- **Price-Continuous Graduation (`BulldotBondingCurve._executeGraduation`):** Replaced naive full-balance LP seeding (which opened Uniswap v4 pools ~23.6% below the curve's final spot price) with spot-matched reserve computation (`tokensForLP = mulDiv(b20Balance, virtualTokenReserve, rawVirtualB20)` clamped cleanly against `tokenBalance` with scaled `b20ForLP`). Unmatched excess tokens/B20 and `<0.1%` settling dust burn to `0x...dEaD` inside policy-resilient `try/catch` and emit `GraduationExcessBurned`. Added `BulldotGraduationContinuity.t.sol` verifying `<0.1%` continuity across all 4 stock configs, dividend adjustments, splits, and 256 fuzz runs, plus `<=0.5%` anti-sniper protection.
- **Fee Recipient Single Source of Truth (`BulldotFeeVault` & UI):** Removed `setFeeRecipient` and mutable `feeRecipient` storage from `BulldotBondingCurve` (and `IBulldotBondingCurve`) where curve/vault updates previously diverged silently and unauthorized calls reverted with `Reentrancy`. `BulldotFeeVault` is now the single authoritative fee recipient ledger managed solely via `feeVault.redirectFeeRecipient(token, newRecipient)` (`Unauthorized` gated). Updated `web/` (`ProtocolContext`, `abis.ts`, `/dashboard`) to read and redirect exclusively via `BulldotFeeVault`.
- **Fee Vault Lockdown (`BulldotFeeVault`):**
  - Restricted `registerToken` strictly to the bound `factory` address (`Unauthorized` otherwise), preventing attackers from claiming management of arbitrary already-deployed tokens.
  - Removed auto-assignment fallback in `depositFeeFor`, reverting instead with explicit `TokenNotRegistered()`.
  - Enforced deployer-gated one-time `setFactory` with an explicit `factoryLocked` flag and `FactoryAlreadyLocked` error.

### Added / Changed
- Deployed **V4** contracts to **Base Sepolia (`84532`)** at blocks `65257290–65257293` (`BulldotFactory`, `BulldotRouter`, `BulldotFeeVault` with `factoryLocked = true`, `BulldotCurveDeployer`, `MockB20Registry`, 4 mock B20 stocks & price feeds, and seeded 0.05% ETH/Stock Uniswap v4 pools) and rewired [`84532.json`](./contracts/config/84532.json), [`contracts.ts`](./web/src/config/contracts.ts), and [`stocks.ts`](./web/src/config/stocks.ts).
- Added `contracts/script/DeployV4.s.sol`, root `.env.example`, `/docs/{ARCHITECTURE.md,SECURITY.md,DEMO.md,assets/}`, root governance files (`LICENSE`, `SECURITY.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`), `.github/workflows/ci.yml`, issue/PR templates, gas snapshot (`.gas-snapshot`), and full NatSpec + `forge fmt`.
- Regenerated `web/src/config/abis.ts` directly from `contracts/out/` and added `web/.eslintrc.json` + `eslint` CI validation.
- Updated total automated Foundry test suite from `55` -> `67` tests (`0` failures).

## [v0.3.0-testnet] - 2026-11-24 (V3 Base Sepolia Live)

### Added
- **Equity Realism:** Upgraded `MockB20Stock` with `isAuthorized` compliance allowlisting, `simulateStockSplit`, and `applyDividendAdjustment`, plus Chainlink-compatible `MockEquityPriceFeed` (spot + dividend-reinvested total return + market open/closed flags).
- **Per-Stock Scaled Graduation Targets:** Configured initial virtual shares & graduation target shares scaled to each stock's USD price (`bCOIN 24/40`, `bNVDA 42/71`, `bAAPL 26/43`, `bTSLA 17/29`).
- **Community Stock Treasury & Unified Quote:** Added `createBondingCurveWithTreasury`, public treasury contribution/settlement metrics on `BulldotFeeVault`, `BulldotRouter.getDetailedQuote`, `DemoFlow.s.sol`, `BulldotUpgrades.t.sol`, and `BulldotInvariant.t.sol`.
- Deployed live V3 contracts to Base Sepolia at block `65112879`.

## [v0.2.0-testnet] - 2026-11-23 (V2 Upgrade)

### Added
- Fixed Uniswap v4 `PoolManager` LP lock reserve math (`BulldotV4Math`) and live `extsload` virtual reserve decoding in `BulldotRouter`.
- Added 0.05% ETH <-> B20 stock pools and atomic 2-hop ETH <-> Stock <-> Meme routing.

## [v0.1.0-testnet] - 2026-11-22 (V1 Initial Launch)

### Added
- Initial `BulldotFactory`, `BulldotCurveDeployer`, `BulldotBondingCurve`, `BulldotFeeVault`, `BulldotRouter`, `BulldotToken`, and Next.js 14 frontend.
