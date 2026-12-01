# Security Policy

Please see [docs/SECURITY_MODEL.md](./docs/SECURITY_MODEL.md) for the complete threat model, invariant matrix, known testnet/mainnet limitations, and verification references.

## Known Limitation: Uniswap v4 Pre-Initialization with Foreign Liquidity

Uniswap v4 `PoolManager.initialize` and `modifyLiquidity` are permissionless, and factory `CREATE` token addresses are deterministic. If an attacker pre-initializes a `(token, b20Stock, 3000, 60, hooks=0)` pool with **zero liquidity**, `BulldotBondingCurve` and `BulldotFactory` automatically align the price via a zero-liquidity swap (or skip `initialize` when already within `0.1%` / `10 bps`) and lock full-range LP without reverting. However, if an attacker pre-initializes a pool **and adds active (or blocking concentrated) foreign liquidity** at a price differing by more than `0.1%` from target, graduation or instant launch cannot reset the price for free and instead enters a safe, non-reverting pending state (`pendingGraduation` / `pendingInstantPool`), emits `PoolPreInitialized(token, currentSqrtPriceX96)`, keeps curve buys/sells operational, and allows anyone to retry via `graduate()` or `retryInstantPool(token)` once foreign liquidity is removed or the external pool price moves within `0.1%` of target. See [docs/SECURITY_MODEL.md](./docs/SECURITY_MODEL.md#known-limitations--honest-risks) for full details.

## Reporting a Vulnerability

If you discover a security vulnerability in the bulldotxyz smart contracts or web interface:

1. **Do NOT open a public GitHub issue or pull request.**
2. Open a confidential GitHub Security Advisory via **Security -> Advisories -> New draft security advisory** on [`oak2005/bulldotxyz`](https://github.com/oak2005/bulldotxyz/security/advisories).
3. Include affected contract(s) or route(s), reproduction steps (ideally a minimal Foundry test case), impact assessment, and any suggested remediation.

We acknowledge vulnerability reports within **48 hours** and coordinate disclosure only after a fix and verification tests are in place.
