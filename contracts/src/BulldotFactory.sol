// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IBulldotFactory} from "./interfaces/IBulldotFactory.sol";
import {IB20Stock} from "./interfaces/IB20Stock.sol";
import {IB20Registry} from "./interfaces/IB20Registry.sol";
import {BulldotToken} from "./BulldotToken.sol";
import {BulldotCurveDeployer} from "./BulldotCurveDeployer.sol";
import {BulldotFeeVault} from "./BulldotFeeVault.sol";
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
 * - BulldotFactory is the core deployment gateway for bulldotxyz on Base.
 * - OFFICIAL B20 REGISTRY PATTERN:
 *   Supports both official Coinbase B20 Registry contract and local allowlisting.
 *   Verified stock status is checked dynamically via `IB20Registry.isVerifiedStock(stock)`.
 * - TOKEN VERIFICATION BADGE SUPPORT:
 *   Cryptographically tracks all launched tokens via `isOfficialLaunch(token)` for transparent verification.
 * - OPTIONAL ANTI-SNIPER FAIR LAUNCH:
 *   Supports optional max wallet limits during bonding curve phase (`maxWalletBps`).
 * - PERMANENT LIQUIDITY LOCK: 100% of Uniswap v4 liquidity is irreversibly minted & locked in PoolManager with zero withdrawal path.
 * - MINIMAL LOCKED-DOWN ADMIN: Renounceable ownership; zero custody or pauses over user funds.
 */
contract BulldotFactory is IBulldotFactory, IUnlockCallback {
    using PoolIdLibrary for PoolKey;

    // --- Custom Errors ---
    error Unauthorized();
    error ZeroAddress();
    error StockNotVerified();
    error InvalidDepositAmount();
    error CreatorFeeExceedsLimit();
    error InvalidMaxWallet();
    error InvalidCurveConfig();
    error TransferFailed();
    error Reentrancy();
    error InstantPoolNotPending();
    error ForeignLiquidityBlockingReset();

    // --- Uniswap v4 Constants ---
    uint160 internal constant MIN_SQRT_RATIO = 4295128739;
    uint160 internal constant MAX_SQRT_RATIO = 1461446703485210103287273052203988822378723970342;
    int24 internal constant TICK_LOWER = -887220;
    int24 internal constant TICK_UPPER = 887220;
    uint16 public constant MAX_CREATOR_FEE_BPS = 250; // Max 2.5%
    uint24 public constant DEFAULT_POOL_FEE = 3000; // 0.30% Uniswap v4 standard tier
    int24 public constant DEFAULT_TICK_SPACING = 60;
    address public constant PERMANENT_DEAD = address(0x000000000000000000000000000000000000dEaD);
    address public constant TESTNET_TREASURY_RECIPIENT = 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A;
    uint16 public constant MAX_PROTOCOL_FEE_BPS = 10; // Max 0.10% (treasury fee can NEVER exceed 0.1%)

    // --- Protocol Configuration ---
    address public override owner;
    address public immutable override poolManager;
    address public immutable override positionManager;
    address public immutable curveDeployer;
    address public override protocolFeeRecipient;
    uint16 public override protocolFeeBps;
    address public override feeVault;
    address public override b20Registry;

    // --- B20 Stock Allowlist ---
    mapping(address => bool) public isVerifiedB20StockMapping;

    // --- Deployed Registries & Official Verification ---
    mapping(address => bool) public override isDeployedCurve;
    mapping(address => bool) public override isOfficialLaunch;
    mapping(address => address) public override tokenToCurve;
    mapping(address => address) public override tokenToStock;
    mapping(address => bool) public override pendingInstantPool;
    mapping(address => StockCurveConfig) public stockCurveConfigs;
    address[] public allLaunchedTokens;

    uint256 internal constant DEFAULT_INITIAL_VIRTUAL_SHARES = 30 * 1e18;
    uint256 internal constant DEFAULT_TARGET_SHARES = 50 * 1e18;
    uint256 internal constant TOTAL_CURVE_TOKENS = 800_000_000 * 1e18;
    uint256 internal constant VIRTUAL_TOKENS = 1_073_000_000 * 1e18;

    struct PendingInstantPool {
        PoolKey key;
        address b20Stock;
        address creator;
        address feeRecipient;
        uint256 b20Amount;
        uint256 tokenAmountForPool;
        uint256 maxAmount0;
        uint256 maxAmount1;
        uint16 creatorFeeBps;
    }

    mapping(address => PendingInstantPool) internal _pendingInstantPools;

    struct InstantPoolLockData {
        PoolKey key;
        uint128 liquidityDelta;
        bytes32 salt;
        uint256 maxAmount0;
        uint256 maxAmount1;
        bool resetPrice;
        uint160 targetSqrtPriceX96;
    }

    uint256 private _unlockContext;

    /**
     * @notice Returns total number of tokens launched via this factory.
     */
    function allTokensCount() external view override returns (uint256) {
        return allLaunchedTokens.length;
    }

    // --- Reentrancy Guard ---
    uint256 private _status = 1;
    modifier nonReentrant() {
        if (_status != 1) revert Reentrancy();
        _status = 2;
        _;
        _status = 1;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    constructor(
        address _poolManager,
        address _positionManager,
        address _protocolFeeRecipient,
        address _feeVault,
        address _b20Registry,
        address _curveDeployer,
        address[] memory _initialVerifiedStocks
    ) {
        if (_poolManager == address(0) || _curveDeployer == address(0)) revert ZeroAddress();

        owner = msg.sender;
        poolManager = _poolManager;
        positionManager = _positionManager;
        curveDeployer = _curveDeployer;

        // Testnet Treasury Fee Configuration: 0.1% hard-capped fee goes to 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A for testnet only
        if (block.chainid == 84532 || _protocolFeeRecipient == TESTNET_TREASURY_RECIPIENT) {
            protocolFeeRecipient = TESTNET_TREASURY_RECIPIENT;
            protocolFeeBps = MAX_PROTOCOL_FEE_BPS; // 10 bps (0.10%)
        } else {
            protocolFeeRecipient = _protocolFeeRecipient;
            protocolFeeBps = 0;
        }

        // Deploy default fee vault if none provided and permanently bind this factory
        if (_feeVault == address(0)) {
            BulldotFeeVault deployedVault = new BulldotFeeVault();
            deployedVault.setFactory(address(this));
            feeVault = address(deployedVault);
        } else {
            feeVault = _feeVault;
        }
        b20Registry = _b20Registry;

        for (uint256 i = 0; i < _initialVerifiedStocks.length; i++) {
            address stock = _initialVerifiedStocks[i];
            if (stock != address(0)) {
                isVerifiedB20StockMapping[stock] = true;
                emit B20StockVerificationUpdated(stock, true);
            }
        }
    }

    /**
     * @notice Checks whether a token is verified B20 stock via local allowlist or official B20 registry.
     */
    function isVerifiedB20Stock(address stock) public view override returns (bool) {
        if (isVerifiedB20StockMapping[stock]) return true;
        if (b20Registry != address(0)) {
            try IB20Registry(b20Registry).isVerifiedStock(stock) returns (bool verified) {
                return verified;
            } catch {}
        }
        return false;
    }

    /**
     * @notice Launch Mode 1: Instant Uniswap v4 pool with permanent liquidity lock to 0xDead.
     */
    function createInstantPool(InstantPoolParams calldata params)
        external
        override
        nonReentrant
        returns (address tokenAddr, PoolId poolId)
    {
        // 1. Validation
        if (!isVerifiedB20Stock(params.b20Stock)) revert StockNotVerified();
        if (params.b20Amount == 0) revert InvalidDepositAmount();
        if (params.creatorFeeBps > MAX_CREATOR_FEE_BPS) revert CreatorFeeExceedsLimit();
        if (params.feeRecipient == address(0)) revert ZeroAddress();

        // 2. Pull B20 token deposit from creator
        bool pullSuccess = IB20Stock(params.b20Stock).transferFrom(msg.sender, address(this), params.b20Amount);
        if (!pullSuccess) revert TransferFailed();

        // 3. Deploy fixed-supply BulldotToken (1 Billion supply minted 100% to this factory)
        BulldotToken token = _deployToken(params.name, params.symbol);
        tokenAddr = address(token);
        allLaunchedTokens.push(tokenAddr);
        isOfficialLaunch[tokenAddr] = true;
        tokenToStock[tokenAddr] = params.b20Stock;

        // 4. Handle Creator Fee & FeeVault registration
        uint256 creatorFee = (params.b20Amount * params.creatorFeeBps) / 10_000;
        uint256 netB20ForPool = params.b20Amount - creatorFee;

        if (feeVault != address(0)) {
            BulldotFeeVault(feeVault).registerToken(tokenAddr, params.feeRecipient, msg.sender);
        }

        if (creatorFee > 0) {
            if (feeVault != address(0)) {
                IB20Stock(params.b20Stock).approve(feeVault, creatorFee);
                try BulldotFeeVault(feeVault).depositFee(tokenAddr, params.b20Stock, creatorFee, true) {}
                catch {
                    bool feeSuccess = IB20Stock(params.b20Stock).transfer(params.feeRecipient, creatorFee);
                    if (!feeSuccess) revert TransferFailed();
                }
            } else {
                bool feeSuccess = IB20Stock(params.b20Stock).transfer(params.feeRecipient, creatorFee);
                if (!feeSuccess) revert TransferFailed();
            }
            emit CreatorFeeCollected(tokenAddr, params.b20Stock, params.feeRecipient, creatorFee);
        }

        uint256 tokenAmountForPool = token.totalSupply();

        // 5. Construct Sorted Uniswap v4 PoolKey and amounts
        address currency0;
        address currency1;
        uint256 amount0;
        uint256 amount1;

        if (tokenAddr < params.b20Stock) {
            currency0 = tokenAddr;
            currency1 = params.b20Stock;
            amount0 = tokenAmountForPool;
            amount1 = netB20ForPool;
        } else {
            currency0 = params.b20Stock;
            currency1 = tokenAddr;
            amount0 = netB20ForPool;
            amount1 = tokenAmountForPool;
        }

        PoolKey memory key = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: DEFAULT_POOL_FEE,
            tickSpacing: DEFAULT_TICK_SPACING,
            hooks: address(0)
        });

        poolId = key.toId();

        // 6-8. Initialize Uniswap v4 pool, permanently lock full-range LP, and sweep rounding dust
        PendingInstantPool memory info = PendingInstantPool({
            key: key,
            b20Stock: params.b20Stock,
            creator: msg.sender,
            feeRecipient: params.feeRecipient,
            b20Amount: params.b20Amount,
            tokenAmountForPool: tokenAmountForPool,
            maxAmount0: amount0,
            maxAmount1: amount1,
            creatorFeeBps: params.creatorFeeBps
        });
        (bool completed, uint160 sqrtPriceX96) = _trySeedAndSweepInstantPool(tokenAddr, info);

        if (completed) {
            // 9. Emit indexing event
            emit InstantPoolLaunched(
                tokenAddr,
                params.b20Stock,
                poolId,
                msg.sender,
                params.feeRecipient,
                params.b20Amount,
                tokenAmountForPool,
                params.creatorFeeBps,
                sqrtPriceX96
            );
        } else {
            pendingInstantPool[tokenAddr] = true;
            _pendingInstantPools[tokenAddr] = info;
        }
    }

    /**
     * @notice Retries seeding and locking a pending instant pool once pre-initialized pool conditions allow.
     */
    function retryInstantPool(address tokenAddr) external override nonReentrant {
        if (!pendingInstantPool[tokenAddr]) revert InstantPoolNotPending();
        PendingInstantPool memory info = _pendingInstantPools[tokenAddr];
        (bool completed, uint160 sqrtPriceX96) = _trySeedAndSweepInstantPool(tokenAddr, info);
        if (completed) {
            pendingInstantPool[tokenAddr] = false;
            delete _pendingInstantPools[tokenAddr];
            emit InstantPoolLaunched(
                tokenAddr,
                info.b20Stock,
                info.key.toId(),
                info.creator,
                info.feeRecipient,
                info.b20Amount,
                info.tokenAmountForPool,
                info.creatorFeeBps,
                sqrtPriceX96
            );
        }
    }

    /**
     * @notice Launch Mode 2: Launch a new token with an autonomous bonding curve paired with a verified B20 stock.
     */
    function createBondingCurve(BondingCurveParams calldata params)
        external
        override
        nonReentrant
        returns (address tokenAddr, address curveAddr)
    {
        return _createBondingCurve(params, address(0), 0);
    }

    /**
     * @notice Launch Mode 2 + Community Stock Treasury split configuration in one atomic transaction.
     */
    function createBondingCurveWithTreasury(
        BondingCurveParams calldata params,
        address treasuryAddress,
        uint16 treasuryShareBps
    ) external override nonReentrant returns (address tokenAddr, address curveAddr) {
        return _createBondingCurve(params, treasuryAddress, treasuryShareBps);
    }

    function _createBondingCurve(BondingCurveParams calldata params, address treasuryAddress, uint16 treasuryShareBps)
        internal
        returns (address tokenAddr, address curveAddr)
    {
        // 1. Validation
        if (!isVerifiedB20Stock(params.b20Stock)) revert StockNotVerified();
        if (params.creatorFeeBps > MAX_CREATOR_FEE_BPS) revert CreatorFeeExceedsLimit();
        if (params.feeRecipient == address(0)) revert ZeroAddress();
        if (params.maxWalletBps > 10_000) revert InvalidMaxWallet();

        // 2. Deploy BulldotToken with supply minted to factory for immediate handoff
        BulldotToken token = _deployToken(params.name, params.symbol);
        tokenAddr = address(token);
        allLaunchedTokens.push(tokenAddr);
        isOfficialLaunch[tokenAddr] = true;
        tokenToStock[tokenAddr] = params.b20Stock;

        // 3. Register token with FeeVault (+ optional disclosed Community Stock Treasury split)
        if (feeVault != address(0)) {
            address vaultRegManager = treasuryShareBps > 0 ? address(this) : msg.sender;
            BulldotFeeVault(feeVault).registerToken(tokenAddr, params.feeRecipient, vaultRegManager);
            if (treasuryShareBps > 0) {
                address resolvedTreasury = treasuryAddress == address(0) ? PERMANENT_DEAD : treasuryAddress;
                BulldotFeeVault(feeVault).configureCommunityTreasury(tokenAddr, resolvedTreasury, treasuryShareBps);
                BulldotFeeVault(feeVault).transferTokenManager(tokenAddr, msg.sender);
            }
        }

        // 4. Resolve per-stock virtual reserve & graduation threshold scaled to share price
        StockCurveConfig memory stockCfg = stockCurveConfigs[params.b20Stock];
        uint256 initVirtualShares = stockCfg.configured ? stockCfg.initialVirtualShares : DEFAULT_INITIAL_VIRTUAL_SHARES;
        uint256 targetShares = stockCfg.configured ? stockCfg.targetShares : DEFAULT_TARGET_SHARES;

        // 5. Deploy BulldotBondingCurve via stateless deployer helper
        curveAddr = BulldotCurveDeployer(curveDeployer)
            .deployCurve(
                BulldotCurveDeployer.CurveParams({
                    token: tokenAddr,
                    b20Stock: params.b20Stock,
                    creator: msg.sender,
                    feeRecipient: params.feeRecipient,
                    protocolFeeRecipient: protocolFeeRecipient,
                    feeVault: feeVault,
                    creatorFeeBps: params.creatorFeeBps,
                    protocolFeeBps: protocolFeeBps,
                    initialVirtualShares: initVirtualShares,
                    targetShares: targetShares,
                    maxWalletBps: params.maxWalletBps,
                    poolManager: poolManager,
                    positionManager: positionManager
                })
            );
        isDeployedCurve[curveAddr] = true;
        tokenToCurve[tokenAddr] = curveAddr;

        // 6. Transfer 100% of token supply to the curve
        bool transferSuccess = token.transfer(curveAddr, token.totalSupply());
        if (!transferSuccess) revert TransferFailed();

        // 7. Emit clean event for indexing
        emit BondingCurveLaunched(
            tokenAddr,
            curveAddr,
            params.b20Stock,
            msg.sender,
            params.feeRecipient,
            params.creatorFeeBps,
            targetShares,
            params.maxWalletBps
        );
    }

    /**
     * @notice Sets per-stock initial virtual shares and graduation target shares (owner only).
     */
    function setStockCurveConfig(address b20Stock, uint256 initialVirtualShares, uint256 targetShares)
        external
        override
        onlyOwner
    {
        if (b20Stock == address(0)) revert ZeroAddress();
        if (initialVirtualShares == 0 || targetShares == 0) revert InvalidCurveConfig();
        if (TOTAL_CURVE_TOKENS * (initialVirtualShares + targetShares) < VIRTUAL_TOKENS * targetShares) {
            revert InvalidCurveConfig();
        }
        stockCurveConfigs[b20Stock] = StockCurveConfig({
            initialVirtualShares: initialVirtualShares, targetShares: targetShares, configured: true
        });
    }

    /**
     * @notice Returns active initial virtual shares, target shares, and custom flag for `b20Stock`.
     */
    function getStockCurveConfig(address b20Stock)
        external
        view
        override
        returns (uint256 initialVirtualShares, uint256 targetShares, bool configured)
    {
        StockCurveConfig memory cfg = stockCurveConfigs[b20Stock];
        if (cfg.configured) {
            return (cfg.initialVirtualShares, cfg.targetShares, true);
        }
        return (DEFAULT_INITIAL_VIRTUAL_SHARES, DEFAULT_TARGET_SHARES, false);
    }

    function _deployToken(string memory name, string memory symbol) internal returns (BulldotToken) {
        return new BulldotToken(name, symbol, address(this));
    }

    function _trySeedAndSweepInstantPool(address tokenAddr, PendingInstantPool memory info)
        internal
        returns (bool completed, uint160 sqrtPriceX96)
    {
        sqrtPriceX96 = BulldotV4Math.calculateSqrtPriceX96(info.maxAmount0, info.maxAmount1);
        (bool initialized, uint160 curSqrt, uint128 curLiq) =
            PoolStateLibrary.getPoolState(IPoolManager(poolManager), info.key);

        if (initialized && curLiq > 0 && !BulldotV4Math.isPriceWithin10Bps(curSqrt, sqrtPriceX96)) {
            emit PoolPreInitialized(tokenAddr, curSqrt);
            return (false, 0);
        }

        if (!initialized) {
            IPoolManager(poolManager).initialize(info.key, sqrtPriceX96);
        } else if (curLiq > 0) {
            sqrtPriceX96 = curSqrt;
        }

        bool resetPrice = initialized && curLiq == 0;
        uint128 liquidityDelta = BulldotV4Math.computeFullRangeLiquidity(sqrtPriceX96, info.maxAmount0, info.maxAmount1);
        bytes memory unlockPayload = abi.encode(
            InstantPoolLockData({
                key: info.key,
                liquidityDelta: liquidityDelta,
                salt: bytes32(uint256(uint160(tokenAddr))),
                maxAmount0: info.maxAmount0,
                maxAmount1: info.maxAmount1,
                resetPrice: resetPrice,
                targetSqrtPriceX96: sqrtPriceX96
            })
        );

        bytes memory cbResult;
        _unlockContext = 1;
        if (resetPrice) {
            try IPoolManager(poolManager).unlock(unlockPayload) returns (bytes memory result) {
                cbResult = result;
                _unlockContext = 0;
                (, uint160 finalSqrt,) = PoolStateLibrary.getPoolState(IPoolManager(poolManager), info.key);
                sqrtPriceX96 = finalSqrt;
            } catch {
                _unlockContext = 0;
                emit PoolPreInitialized(tokenAddr, curSqrt);
                return (false, 0);
            }
        } else {
            cbResult = IPoolManager(poolManager).unlock(unlockPayload);
            _unlockContext = 0;
        }

        // Safely forward only THIS pool's rounding dust (< 0.1%) to 0x...dEaD without touching escrowed pending pools.
        (uint256 used0, uint256 used1) = abi.decode(cbResult, (uint256, uint256));
        uint256 leftoverToken = tokenAddr == info.key.currency0 ? info.maxAmount0 - used0 : info.maxAmount1 - used1;
        uint256 leftoverB20 = info.b20Stock == info.key.currency0 ? info.maxAmount0 - used0 : info.maxAmount1 - used1;

        if (leftoverToken > 0) {
            try BulldotToken(tokenAddr).transfer(PERMANENT_DEAD, leftoverToken) {} catch {}
        }
        if (leftoverB20 > 0) {
            try IB20Stock(info.b20Stock).transfer(PERMANENT_DEAD, leftoverB20) {} catch {}
        }
        return (true, sqrtPriceX96);
    }

    /**
     * @notice Uniswap v4 unlock callback settling full-range initial liquidity during instant pool creation.
     */
    function unlockCallback(bytes calldata rawData) external override returns (bytes memory) {
        if (msg.sender != poolManager || _unlockContext != 1) revert Unauthorized();

        InstantPoolLockData memory data = abi.decode(rawData, (InstantPoolLockData));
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
                    salt: data.salt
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
     * @notice Computes initial Uniswap v4 `sqrtPriceX96` ratio from sorted reserve amounts.
     */
    function calculateSqrtPriceX96(uint256 amount0, uint256 amount1) public pure returns (uint160) {
        return BulldotV4Math.calculateSqrtPriceX96(amount0, amount1);
    }

    // --- Minimal Admin Functions ---

    /**
     * @notice Updates external B20 stock registry contract (owner only).
     */
    function setB20Registry(address newRegistry) external override onlyOwner {
        emit B20RegistryUpdated(b20Registry, newRegistry);
        b20Registry = newRegistry;
    }

    /**
     * @notice Adds or removes a stock address on the local allowlist (owner only).
     */
    function setB20StockVerification(address stock, bool isVerified) external override onlyOwner {
        if (stock == address(0)) revert ZeroAddress();
        isVerifiedB20StockMapping[stock] = isVerified;
        emit B20StockVerificationUpdated(stock, isVerified);
    }

    /**
     * @notice Updates protocol treasury fee recipient (owner only).
     */
    function setProtocolFeeRecipient(address newRecipient) external override onlyOwner {
        if (newRecipient == address(0)) revert ZeroAddress();
        emit ProtocolFeeRecipientUpdated(protocolFeeRecipient, newRecipient);
        protocolFeeRecipient = newRecipient;
    }

    /**
     * @notice Updates protocol treasury fee rate up to `MAX_PROTOCOL_FEE_BPS` (owner only).
     */
    function setProtocolFeeBps(uint16 newFeeBps) external override onlyOwner {
        if (newFeeBps > MAX_PROTOCOL_FEE_BPS) revert ProtocolFeeExceedsLimit();
        emit ProtocolFeeBpsUpdated(protocolFeeBps, newFeeBps);
        protocolFeeBps = newFeeBps;
    }

    /**
     * @notice Transfers factory admin ownership to a non-zero address (owner only).
     */
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    /**
     * @notice Permanently renounces factory admin ownership.
     */
    function renounceOwnership() external override onlyOwner {
        emit OwnershipTransferred(owner, address(0));
        owner = address(0);
    }

    /**
     * @notice Alias returning total number of tokens launched via this factory.
     */
    function totalLaunchedTokens() external view returns (uint256) {
        return allLaunchedTokens.length;
    }
}
