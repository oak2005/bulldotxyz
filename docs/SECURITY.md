# Security Model, Invariants & Disclosures

## Threat Model & Protections

| Threat / Attack Vector | Protocol Defense | Verification |
| :--- | :--- | :--- |
| **Graduation Price Cliff / Sniper Arbitrage** | `_executeGraduation()` matches `(b20ForLP, tokensForLP)` to the curve's final raw spot price `rawVirtualB20 / virtualTokenReserve` and burns unmatched surplus inside policy-resilient `try/catch`. | `BulldotGraduationContinuity.t.sol` (`<0.1%` continuity across 4 configs, splits, dividends & 256 fuzz runs; `<0.5%` sniper cap) |
| **Fee Recipient Hijack / Desync** | Mutable `feeRecipient` and `setFeeRecipient` removed from `BulldotBondingCurve`. `BulldotFeeVault` is the single source of truth; only `tokenManagers[token]` can call `redirectFeeRecipient`. | `BulldotFeeSystem.t.sol` (`test_CurveRedirectViaVault...`, `test_NonManagerCannotRedirectAndRenounceLocksRedirect`) |
| **Unauthorized Vault Registration / Auto-Assign** | `registerToken` strictly gated to `factory`; `depositFeeFor` reverts with `TokenNotRegistered` on unregistered tokens; `setFactory` locked one-time (`factoryLocked = true`, `FactoryAlreadyLocked`). | `BulldotFeeSystem.t.sol` (`test_AttackerCannotRegisterExistingToken`, `test_AttackerCannotDepositForUnregisteredToken`, `test_SetFactoryIsOneTimeAndDeployerGated`) |
| **B20 Compliance Policy Blocking (`isAuthorized`)** | Blocked fee/treasury/burn recipients never brick swaps or graduation: `BulldotFeeVault` buffers claimable balances safely, and graduation dust/surplus sends wrap `0x...dEaD` transfers in `try/catch`. | `BulldotUpgrades.t.sol` (`test_B20Policy_*`) |
| **Stock Split / Dividend Reserve Exhaustion** | Curve reserves & targets use canonical shares (`tokensToShares`); sell payouts clamp strictly to available raw B20; `MIGRATION_TOKENS` (`200M`) reserve guard prevents overselling curve supply. | `BulldotInvariant.t.sol` (128,000 stateful invariant calls + 256 fuzz runs each) |
| **AMM Rounding Extraction** | Constant-product transitions round updated virtual reserves upward (`ceil`) so invariant `k` is monotonically non-decreasing. | `BulldotInvariant.t.sol` (`invariant_ConstantProductMonotonicityBeforeGraduation`) |
| **LP Rug Pull / Admin Extraction** | Full-range v4 positions are owned permanently by immutable `BulldotFactory` / `BulldotBondingCurve` contracts with zero liquidity-removal or fee-collect functions. Protocol fees hard-capped at `10 bps` (`0.10%`). | `BulldotFactory.t.sol`, `BaseSepoliaFork.t.sol` |

## Known Limitations & Honest Risks

1. **Unaudited Codebase:** Contracts have **not** undergone an external third-party security audit. Do not deploy on Base Mainnet until audited.
2. **Base Mainnet Blockers:** Official Coinbase B20 tokenized stocks are already live on Base Mainnet (`8453`), so mainnet launch requires (1) an adapter implementing the production Coinbase B20 policy interface (policy-ID `isAuthorized` and native precompiles), (2) production equity/market-hours oracle feeds, and (3) a completed external audit.
3. **US-Person & Compliance Restrictions:** Real tokenized stocks enforce jurisdictional and onboarding allowlists (`isAuthorized()`). Wallets flagged by issuer compliance cannot hold or transfer B20 assets (`AddressBlocked`).
4. **US Equity Market-Hours Divergence:** Equity cash markets trade Mon–Fri 09:30–16:00 ET, whereas AMMs trade 24/7; pool spot ratios can diverge from prior closing oracle prices during weekends and after-hours sessions.
5. **Anti-Sniper Speed Bump Limits:** Optional `maxWalletBps` only constrains single-address accumulation during the bonding-curve phase and can be bypassed by splitting purchases across multiple wallets; it automatically becomes inactive after Uniswap v4 graduation.
6. **Extreme Mid-Curve Forward Splits:** While typical splits (`2x`–`5x`) and dividends flow cleanly, an abrupt extreme forward multiplier spike (e.g., `>10x` right near `targetShares`) reduces canonical shares credited to earlier B20 deposits and may trigger the `InsufficientReserve()` guard protecting the `200M` migration reserve.

## Reporting Vulnerabilities

Please **do not open public issues** for security findings. Submit a private report via GitHub Security Advisories at `https://github.com/oak2005/bulldotxyz/security/advisories`. Response target: **48 hours**.
