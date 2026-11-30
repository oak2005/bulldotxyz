// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IB20Stock} from "./interfaces/IB20Stock.sol";
import {BulldotToken} from "./BulldotToken.sol";
import {BulldotFeeVault} from "./BulldotFeeVault.sol";
import {IBulldotBondingCurve} from "./interfaces/IBulldotBondingCurve.sol";
import {BulldotV4Math} from "./libraries/BulldotV4Math.sol";
import {
    PoolKey,
    PoolId,
    PoolIdLibrary,
    PoolStateLibrary,
    IPoolManager,
    IUnlockCallback
} from "./interfaces/IUniswapV4Minimal.sol";

/**
 * @notice SECURITY NOTES:
 * - BulldotBondingCurve is an autonomous, multiplier-aware AMM paired with Coinbase B20 tokenized stocks.
 * - CANONICAL SHARE AMM:
 *   Virtual reserve transitions and graduation caps evaluate deposits in normalized canonical shares
 *   via `tokensToShares()`, preventing stock splits or frequent dividend multiplier adjustments from
 *   exhausting curve token reserves. Sell payouts convert AMM shares at live multiplier and remain
 *   bounded strictly by actual contract B20 balance (`availableB20`).
 * - OPTIONAL CURVE SPEED BUMP:
 *   `maxWalletTokens` caps per-recipient balance during the curve phase (automatically inactive after
 *   Uniswap v4 graduation). Like any per-address balance cap, it adds friction but can be bypassed by
 *   splitting buys across multiple wallets.
 * - PERMANENT UNISWAP V4 LIQUIDITY LOCK:
 *   Upon graduation, 100% of full-range liquidity is locked inside Uniswap v4 `PoolManager` with zero
 *   withdrawal/collect methods. Any accrued 0.30% LP swap fees remain permanently in `PoolManager`.
 *   Rounding dust (<0.1%) transfers safely to `0x...dEaD` (or stays stranded in the immutable curve
 *   if `0x...dEaD` is blocked by B20 transfer policy).
 */
contract BulldotBondingCurve is IBulldotBondingCurve, IUnlockCallback {
    using PoolIdLibrary for PoolKey;

    error CurveAlreadyGraduated();
    error CurveNotGraduated();
    error ZeroInput();
    error ZeroAddress();
    error SlippageExceeded();
    error InsufficientReserve();
    error TargetNotReached();
    error TransferFailed();
    error Reentrancy();
    error CreatorFeeExceedsLimit();
    error ProtocolFeeExceedsLimit();
    error ForeignLiquidityBlockingReset();

    uint256 public constant MAX_PROTOCOL_FEE_BPS = 10; // Max 0.10%

    address public immutable override token;
    address public immutable override b20Stock;
    address public immutable override creator;
    address public immutable protocolFeeRecipient;
    BulldotFeeVault public immutable feeVault;
    address private immutable _initialFeeRecipient;

    uint256 public immutable override creatorFeeBps;
    uint256 public immutable override protocolFeeBps;
    uint256 public immutable override initialVirtualShares;
    uint256 public immutable override targetShares;
    uint256 public immutable override maxWalletTokens;

    int24 internal constant TICK_LOWER = -887220;
    int24 internal constant TICK_UPPER = 887220;
    uint24 public constant DEFAULT_POOL_FEE = 3000;
    int24 public constant DEFAULT_TICK_SPACING = 60;
    address public constant PERMANENT_DEAD = address(0x000000000000000000000000000000000000dEaD);

    uint256 public constant DEFAULT_VIRTUAL_SHARES = 30 * 1e18;
    uint256 public constant TOTAL_CURVE_TOKENS = 800_000_000 * 1e18;
    uint256 public constant MIGRATION_TOKENS = 200_000_000 * 1e18;
    uint256 public constant VIRTUAL_TOKENS = 1_073_000_000 * 1e18;

    uint256 public override virtualSharesReserve;
    uint256 public override virtualTokenReserve;
    uint256 public totalB20Deposited;
    bool public override isGraduated;
    bool public override pendingGraduation;

    uint256 public totalCreatorFeesCollectedRaw;
    uint256 public totalCreatorFeesCollectedShares;

    address public immutable poolManager;
    address public immutable positionManager;

    uint256 private _status = 1;
    uint256 private _unlockContext;

    struct GraduationLockData {
        PoolKey key;
        uint128 liquidityDelta;
        uint256 maxAmount0;
        uint256 maxAmount1;
        bool resetPrice;
        uint160 targetSqrtPriceX96;
    }

    modifier nonReentrant() {
        if (_status != 1) revert Reentrancy();
        _status = 2;
        _;
        _status = 1;
    }

    constructor(
        address _token,
        address _b20Stock,
        address _creator,
        address _feeRecipient,
        address _protocolFeeRecipient,
        address _feeVault,
        uint256 _creatorFeeBps,
        uint256 _protocolFeeBps,
        uint256 _initialVirtualShares,
        uint256 _targetShares,
        uint256 _maxWalletBps,
        address _poolManager,
        address _positionManager
    ) {
        if (_creatorFeeBps > 250) revert CreatorFeeExceedsLimit();
        if (_protocolFeeBps > MAX_PROTOCOL_FEE_BPS) revert ProtocolFeeExceedsLimit();
        if (_b20Stock == address(0) || _creator == address(0)) revert ZeroAddress();

        uint256 resolvedInit = _initialVirtualShares > 0 ? _initialVirtualShares : DEFAULT_VIRTUAL_SHARES;
        if (_targetShares == 0) revert InvalidCurveConfig();
        // Guarantee total tokens sold before graduation never exceeds TOTAL_CURVE_TOKENS (800M)
        if (TOTAL_CURVE_TOKENS * (resolvedInit + _targetShares) < VIRTUAL_TOKENS * _targetShares) {
            revert InvalidCurveConfig();
        }

        token = _token;
        b20Stock = _b20Stock;
        creator = _creator;
        _initialFeeRecipient = _feeRecipient == address(0) ? _creator : _feeRecipient;
        protocolFeeRecipient = _protocolFeeRecipient;
        feeVault = BulldotFeeVault(_feeVault);
        creatorFeeBps = _creatorFeeBps;
        protocolFeeBps = _protocolFeeBps;
        initialVirtualShares = resolvedInit;
        targetShares = _targetShares;
        maxWalletTokens = _maxWalletBps > 0 ? (TOTAL_CURVE_TOKENS * _maxWalletBps) / 10_000 : 0;

        poolManager = _poolManager;
        positionManager = _positionManager;

        virtualSharesReserve = resolvedInit;
        virtualTokenReserve = VIRTUAL_TOKENS;
    }

    function _tokensToShares(uint256 rawAmount) internal view returns (uint256) {
        if (rawAmount == 0) return 0;
        try IB20Stock(b20Stock).tokensToShares(rawAmount) returns (uint256 s) {
            return s;
        } catch {
            return rawAmount;
        }
    }

    function _sharesToTokens(uint256 shareAmount) internal view returns (uint256) {
        if (shareAmount == 0) return 0;
        try IB20Stock(b20Stock).sharesToTokens(shareAmount) returns (uint256 t) {
            return t;
        } catch {
            return shareAmount;
        }
    }

    function _sharesToTokensCeil(uint256 shareAmount) internal view returns (uint256) {
        if (shareAmount == 0) return 0;
        try IB20Stock(b20Stock).multiplier() returns (uint256 mult) {
            if (mult > 0) {
                return (shareAmount * mult + 1e18 - 1) / 1e18;
            }
        } catch {}
        return _sharesToTokens(shareAmount);
    }

    function _maxGrossForRemaining(uint256 remainingShares) internal view returns (uint256) {
        uint256 maxNetB20Allowed = _sharesToTokensCeil(remainingShares);
        uint256 totalFeeBps = creatorFeeBps + protocolFeeBps;
        return totalFeeBps < 10_000
            ? (maxNetB20Allowed * 10_000 + (10_000 - totalFeeBps - 1)) / (10_000 - totalFeeBps)
            : maxNetB20Allowed;
    }

    /**
     * @notice Canonical shares accumulated toward graduation at live multiplier.
     */
    function totalSharesAccumulated() public view override returns (uint256) {
        return _tokensToShares(totalB20Deposited);
    }

    function _calcBuyTokensOut(uint256 netShares)
        internal
        view
        returns (uint256 newVirtualShares, uint256 newVirtualTokens, uint256 tokensOut)
    {
        uint256 k = virtualSharesReserve * virtualTokenReserve;
        newVirtualShares = virtualSharesReserve + netShares;
        // Ceiling division keeps constant-product k monotonic and prevents rounding extraction
        newVirtualTokens = (k + newVirtualShares - 1) / newVirtualShares;
        tokensOut = virtualTokenReserve > newVirtualTokens ? virtualTokenReserve - newVirtualTokens : 0;
    }

    function _calcSellSharesOut(uint256 tokenAmountIn)
        internal
        view
        returns (uint256 newVirtualTokens, uint256 newVirtualShares, uint256 grossShares)
    {
        uint256 k = virtualSharesReserve * virtualTokenReserve;
        newVirtualTokens = virtualTokenReserve + tokenAmountIn;
        // Ceiling division keeps constant-product k monotonic and prevents rounding extraction
        newVirtualShares = (k + newVirtualTokens - 1) / newVirtualTokens;
        grossShares = virtualSharesReserve > newVirtualShares ? virtualSharesReserve - newVirtualShares : 0;
    }

    /**
     * @notice Simulates buying curve tokens with `b20AmountIn` raw B20 stock (accounting for graduation cap & fees).
     */
    function getAmountOutForBuy(uint256 b20AmountIn)
        external
        view
        override
        returns (uint256 tokensOut, uint256 effectiveB20In, uint256 refundB20, uint256 fee)
    {
        if (isGraduated || b20AmountIn == 0) return (0, 0, 0, 0);

        uint256 currentShares = totalSharesAccumulated();
        if (currentShares >= targetShares) {
            return (0, 0, b20AmountIn, 0);
        }

        uint256 remainingShares = targetShares - currentShares;
        effectiveB20In = b20AmountIn;

        uint256 maxGrossB20 = _maxGrossForRemaining(remainingShares);

        if (b20AmountIn > maxGrossB20) {
            effectiveB20In = maxGrossB20;
            refundB20 = b20AmountIn - maxGrossB20;
        }

        uint256 creatorFee = (effectiveB20In * creatorFeeBps) / 10_000;
        uint256 protocolFee = (effectiveB20In * protocolFeeBps) / 10_000;
        fee = creatorFee + protocolFee;
        uint256 netB20 = effectiveB20In - fee;
        if (netB20 == 0) return (0, effectiveB20In, refundB20, fee);

        uint256 netShares = _tokensToShares(netB20);
        if (netShares == 0) return (0, effectiveB20In, refundB20, fee);

        (,, tokensOut) = _calcBuyTokensOut(netShares);
    }

    /**
     * @notice Simulates selling `tokenAmountIn` back into the curve before graduation.
     */
    function getAmountOutForSell(uint256 tokenAmountIn) external view override returns (uint256 b20Out, uint256 fee) {
        if (isGraduated || tokenAmountIn == 0) return (0, 0);

        (,, uint256 grossShares) = _calcSellSharesOut(tokenAmountIn);
        uint256 grossB20 = _sharesToTokens(grossShares);

        uint256 availableB20 = IB20Stock(b20Stock).balanceOf(address(this));
        if (grossB20 > availableB20) {
            grossB20 = availableB20;
        }

        uint256 creatorFee = (grossB20 * creatorFeeBps) / 10_000;
        uint256 protocolFee = (grossB20 * protocolFeeBps) / 10_000;
        fee = creatorFee + protocolFee;
        b20Out = grossB20 > fee ? grossB20 - fee : 0;
    }

    /**
     * @notice Returns live curve balances, virtual reserves, accumulated canonical shares, target, and graduation state.
     */
    function getPoolLiquidity()
        external
        view
        override
        returns (
            uint256 rawB20Balance,
            uint256 tokenBalance,
            uint256 virtualB20,
            uint256 virtualTokens,
            uint256 sharesAccumulated,
            uint256 targetCanonicalShares,
            bool graduated
        )
    {
        rawB20Balance = IB20Stock(b20Stock).balanceOf(address(this));
        tokenBalance = BulldotToken(token).balanceOf(address(this));
        virtualB20 = _sharesToTokens(virtualSharesReserve);
        virtualTokens = virtualTokenReserve;
        sharesAccumulated = totalSharesAccumulated();
        targetCanonicalShares = targetShares;
        graduated = isGraduated;
    }

    /**
     * @notice Purchases curve tokens using raw B20 stock, refunding excess and auto-graduating upon hitting `targetShares`.
     */
    function buy(uint256 b20AmountIn, uint256 minTokensOut, address recipient)
        external
        override
        nonReentrant
        returns (uint256 tokensOut)
    {
        if (isGraduated) revert CurveAlreadyGraduated();
        if (b20AmountIn == 0) revert ZeroInput();
        if (recipient == address(0)) revert ZeroAddress();

        bool pullSuccess = IB20Stock(b20Stock).transferFrom(msg.sender, address(this), b20AmountIn);
        if (!pullSuccess) revert TransferFailed();

        uint256 currentShares = totalSharesAccumulated();
        if (currentShares >= targetShares) {
            // Multiplier drop pushed accumulated shares over target: refund buyer and graduate cleanly
            bool fullRefund = IB20Stock(b20Stock).transfer(msg.sender, b20AmountIn);
            if (!fullRefund) revert TransferFailed();
            _executeGraduation();
            if (minTokensOut > 0) revert SlippageExceeded();
            return 0;
        }

        uint256 remainingShares = targetShares - currentShares;
        uint256 effectiveB20In = b20AmountIn;

        uint256 maxGrossB20 = _maxGrossForRemaining(remainingShares);

        if (b20AmountIn > maxGrossB20) {
            effectiveB20In = maxGrossB20;
            uint256 refundB20 = b20AmountIn - maxGrossB20;
            bool refundSuccess = IB20Stock(b20Stock).transfer(msg.sender, refundB20);
            if (!refundSuccess) revert TransferFailed();
        }

        uint256 creatorFee = (effectiveB20In * creatorFeeBps) / 10_000;
        uint256 protocolFee = (effectiveB20In * protocolFeeBps) / 10_000;
        uint256 netB20 = effectiveB20In - creatorFee - protocolFee;
        if (netB20 == 0) revert ZeroInput();

        uint256 netShares = _tokensToShares(netB20);
        if (netShares == 0) revert ZeroInput();

        _processCreatorFee(creatorFee);

        if (protocolFee > 0 && protocolFeeRecipient != address(0)) {
            try IB20Stock(b20Stock).transfer(protocolFeeRecipient, protocolFee) {} catch {}
        }

        uint256 newVirtualShares;
        uint256 newVirtualTokens;
        (newVirtualShares, newVirtualTokens, tokensOut) = _calcBuyTokensOut(netShares);

        if (tokensOut < minTokensOut) revert SlippageExceeded();

        // Curve-phase per-wallet balance speed bump (inactive after Uniswap v4 graduation)
        if (maxWalletTokens > 0) {
            if (BulldotToken(token).balanceOf(recipient) + tokensOut > maxWalletTokens) {
                revert MaxWalletExceeded();
            }
        }

        if (BulldotToken(token).balanceOf(address(this)) < tokensOut + MIGRATION_TOKENS) {
            revert InsufficientReserve();
        }

        virtualSharesReserve = newVirtualShares;
        virtualTokenReserve = newVirtualTokens;
        totalB20Deposited += netB20;

        bool tokenSuccess = BulldotToken(token).transfer(recipient, tokensOut);
        if (!tokenSuccess) revert TransferFailed();

        emit TokensPurchased(msg.sender, recipient, effectiveB20In, tokensOut, creatorFee + protocolFee);

        if (totalSharesAccumulated() >= targetShares) {
            _executeGraduation();
        }
    }

    /**
     * @notice Sells curve tokens back to the bonding curve for B20 stock prior to graduation.
     */
    function sell(uint256 tokenAmountIn, uint256 minB20Out, address recipient)
        external
        override
        nonReentrant
        returns (uint256 b20Out)
    {
        if (isGraduated) revert CurveAlreadyGraduated();
        if (tokenAmountIn == 0) revert ZeroInput();
        if (recipient == address(0)) revert ZeroAddress();

        bool pullSuccess = BulldotToken(token).transferFrom(msg.sender, address(this), tokenAmountIn);
        if (!pullSuccess) revert TransferFailed();

        (uint256 newVirtualTokens, uint256 newVirtualShares, uint256 grossShares) = _calcSellSharesOut(tokenAmountIn);
        uint256 grossB20 = _sharesToTokens(grossShares);

        if (grossB20 == 0) revert ZeroInput();

        uint256 availableB20 = IB20Stock(b20Stock).balanceOf(address(this));
        if (grossB20 > availableB20) {
            grossB20 = availableB20;
        }

        uint256 creatorFee = (grossB20 * creatorFeeBps) / 10_000;
        uint256 protocolFee = (grossB20 * protocolFeeBps) / 10_000;
        b20Out = grossB20 - creatorFee - protocolFee;

        if (b20Out < minB20Out) revert SlippageExceeded();

        virtualSharesReserve = newVirtualShares;
        virtualTokenReserve = newVirtualTokens;
        if (totalB20Deposited > grossB20) {
            totalB20Deposited -= grossB20;
        } else {
            totalB20Deposited = 0;
        }
        if (pendingGraduation && totalSharesAccumulated() < targetShares) {
            pendingGraduation = false;
        }

        _processCreatorFee(creatorFee);

        if (protocolFee > 0 && protocolFeeRecipient != address(0)) {
            try IB20Stock(b20Stock).transfer(protocolFeeRecipient, protocolFee) {} catch {}
        }

        bool payoutSuccess = IB20Stock(b20Stock).transfer(recipient, b20Out);
        if (!payoutSuccess) revert TransferFailed();

        emit TokensSold(msg.sender, recipient, tokenAmountIn, b20Out, creatorFee + protocolFee);
    }

    function _processCreatorFee(uint256 creatorFee) internal {
        if (creatorFee == 0) return;

        uint256 shareFee = _tokensToShares(creatorFee);
        totalCreatorFeesCollectedRaw += creatorFee;
        totalCreatorFeesCollectedShares += shareFee;

        address recipient = _initialFeeRecipient;
        if (address(feeVault) != address(0)) {
            try feeVault.feeRecipients(token) returns (address vaultRecipient) {
                if (vaultRecipient != address(0)) {
                    recipient = vaultRecipient;
                }
            } catch {}

            IB20Stock(b20Stock).approve(address(feeVault), creatorFee);
            try feeVault.depositFeeFor(token, b20Stock, recipient, creatorFee, false) {
                return;
            } catch {}
            IB20Stock(b20Stock).approve(address(feeVault), 0);
        }

        try IB20Stock(b20Stock).transfer(recipient, creatorFee) returns (bool ok) {
            if (ok) {
                emit CreatorFeeCollected(token, recipient, creatorFee);
            }
        } catch {}
    }

    /**
     * @notice Graduates the curve into a permanent full-range Uniswap v4 pool once `targetShares` is reached.
     */
    function graduate() external override nonReentrant {
        if (isGraduated) revert CurveAlreadyGraduated();
        if (totalSharesAccumulated() < targetShares) revert TargetNotReached();
        _executeGraduation();
    }

    function _executeGraduation() internal {
        uint256 b20Balance = IB20Stock(b20Stock).balanceOf(address(this));
        uint256 tokenBalance = BulldotToken(token).balanceOf(address(this));

        uint256 rawVirtualB20 = _sharesToTokens(virtualSharesReserve);
        if (rawVirtualB20 == 0) {
            rawVirtualB20 = 1;
        }

        // Match Uniswap v4 pool reserve ratio to the curve's final spot price (rawVirtualB20 / virtualTokenReserve)
        uint256 b20ForLP = b20Balance;
        uint256 tokensForLP = BulldotV4Math.mulDiv(b20Balance, virtualTokenReserve, rawVirtualB20);
        if (tokensForLP > tokenBalance) {
            tokensForLP = tokenBalance;
            b20ForLP = BulldotV4Math.mulDiv(tokenBalance, rawVirtualB20, virtualTokenReserve);
        }

        address currency0;
        address currency1;
        uint256 amount0;
        uint256 amount1;

        if (token < b20Stock) {
            currency0 = token;
            currency1 = b20Stock;
            amount0 = tokensForLP;
            amount1 = b20ForLP;
        } else {
            currency0 = b20Stock;
            currency1 = token;
            amount0 = b20ForLP;
            amount1 = tokensForLP;
        }

        PoolKey memory key = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: DEFAULT_POOL_FEE,
            tickSpacing: DEFAULT_TICK_SPACING,
            hooks: address(0)
        });

        bytes32 poolId = PoolId.unwrap(key.toId());
        uint160 sqrtPriceX96 = (amount0 > 0 && amount1 > 0) ? calculateSqrtPriceX96(amount0, amount1) : 0;

        if (poolManager != address(0) && amount0 > 0 && amount1 > 0) {
            (bool initialized, uint160 curSqrt, uint128 curLiq) =
                PoolStateLibrary.getPoolState(IPoolManager(poolManager), key);

            if (initialized && curLiq > 0 && !BulldotV4Math.isPriceWithin10Bps(curSqrt, sqrtPriceX96)) {
                pendingGraduation = true;
                emit PoolPreInitialized(token, curSqrt);
                return;
            }

            if (!initialized) {
                IPoolManager(poolManager).initialize(key, sqrtPriceX96);
            } else if (curLiq > 0) {
                sqrtPriceX96 = curSqrt;
            }

            bool resetPrice = initialized && curLiq == 0;
            uint128 liquidityDelta = BulldotV4Math.computeFullRangeLiquidity(sqrtPriceX96, amount0, amount1);
            _unlockContext = 1;
            bytes memory unlockPayload = abi.encode(
                GraduationLockData({
                    key: key,
                    liquidityDelta: liquidityDelta,
                    maxAmount0: amount0,
                    maxAmount1: amount1,
                    resetPrice: resetPrice,
                    targetSqrtPriceX96: sqrtPriceX96
                })
            );

            if (resetPrice) {
                try IPoolManager(poolManager).unlock(unlockPayload) {
                    _unlockContext = 0;
                    (, uint160 finalSqrt,) = PoolStateLibrary.getPoolState(IPoolManager(poolManager), key);
                    sqrtPriceX96 = finalSqrt;
                } catch {
                    _unlockContext = 0;
                    pendingGraduation = true;
                    emit PoolPreInitialized(token, curSqrt);
                    return;
                }
            } else {
                IPoolManager(poolManager).unlock(unlockPayload);
                _unlockContext = 0;
            }
        }

        pendingGraduation = false;
        isGraduated = true;

        // Safely burn unmatched surplus tokens/B20 + settling rounding dust (<0.1%) to PERMANENT_DEAD;
        // if B20 policy blocks 0x...dEaD, unused funds stay safely stranded inside this non-withdrawable curve contract.
        uint256 remainingTokens = BulldotToken(token).balanceOf(address(this));
        uint256 tokensBurned = 0;
        if (remainingTokens > 0) {
            try BulldotToken(token).transfer(PERMANENT_DEAD, remainingTokens) returns (bool ok) {
                if (ok) tokensBurned = remainingTokens;
            } catch {}
        }
        uint256 remainingB20 = IB20Stock(b20Stock).balanceOf(address(this));
        uint256 b20Burned = 0;
        if (remainingB20 > 0) {
            try IB20Stock(b20Stock).transfer(PERMANENT_DEAD, remainingB20) returns (bool ok) {
                if (ok) b20Burned = remainingB20;
            } catch {}
        }

        emit Graduated(token, b20Stock, poolId, b20ForLP, tokensForLP, sqrtPriceX96);
        if (tokensBurned > 0 || b20Burned > 0) {
            emit GraduationExcessBurned(token, b20Stock, tokensBurned, b20Burned);
        }
    }

    /**
     * @notice Uniswap v4 unlock callback settling matched initial LP tokens and B20 reserves on graduation.
     */
    function unlockCallback(bytes calldata rawData) external override returns (bytes memory) {
        if (msg.sender != poolManager || _unlockContext != 1) revert Reentrancy();

        GraduationLockData memory data = abi.decode(rawData, (GraduationLockData));
        if (data.resetPrice) {
            (, uint160 curSqrt,) = PoolStateLibrary.getPoolState(IPoolManager(poolManager), data.key);
            if (curSqrt != data.targetSqrtPriceX96) {
                int256 swapDelta = IPoolManager(poolManager)
                    .swap(
                        data.key,
                        IPoolManager.SwapParams({
                            zeroForOne: curSqrt > data.targetSqrtPriceX96,
                            amountSpecified: -1,
                            sqrtPriceLimitX96: data.targetSqrtPriceX96
                        }),
                        ""
                    );
                if (swapDelta != 0) revert ForeignLiquidityBlockingReset();
                (, uint160 afterSqrt,) = PoolStateLibrary.getPoolState(IPoolManager(poolManager), data.key);
                if (!BulldotV4Math.isPriceWithin10Bps(afterSqrt, data.targetSqrtPriceX96)) {
                    revert ForeignLiquidityBlockingReset();
                }
            }
        }

        (int256 callerDelta,) = IPoolManager(poolManager)
            .modifyLiquidity(
                data.key,
                IPoolManager.ModifyLiquidityParams({
                    tickLower: TICK_LOWER,
                    tickUpper: TICK_UPPER,
                    liquidityDelta: int256(uint256(data.liquidityDelta)),
                    salt: bytes32(0)
                }),
                ""
            );

        int128 d0 = int128(callerDelta >> 128);
        int128 d1 = int128(callerDelta);

        uint256 used0 = d0 < 0 ? uint256(uint128(-d0)) : 0;
        uint256 used1 = d1 < 0 ? uint256(uint128(-d1)) : 0;
        if (used0 > data.maxAmount0 || used1 > data.maxAmount1) revert TransferFailed();

        if (used0 > 0) {
            IPoolManager(poolManager).sync(data.key.currency0);
            if (!IB20Stock(data.key.currency0).transfer(poolManager, used0)) revert TransferFailed();
            IPoolManager(poolManager).settle();
        }
        if (used1 > 0) {
            IPoolManager(poolManager).sync(data.key.currency1);
            if (!IB20Stock(data.key.currency1).transfer(poolManager, used1)) revert TransferFailed();
            IPoolManager(poolManager).settle();
        }

        return abi.encode(used0, used1);
    }

    /**
     * @notice Computes initial Uniswap v4 `sqrtPriceX96` from sorted reserve amounts.
     */
    function calculateSqrtPriceX96(uint256 amount0, uint256 amount1) public pure returns (uint160) {
        return BulldotV4Math.calculateSqrtPriceX96(amount0, amount1);
    }
}
