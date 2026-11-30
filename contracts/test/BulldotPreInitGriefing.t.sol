// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {BulldotFactory} from "../src/BulldotFactory.sol";
import {BulldotCurveDeployer} from "../src/BulldotCurveDeployer.sol";
import {BulldotBondingCurve} from "../src/BulldotBondingCurve.sol";
import {BulldotToken} from "../src/BulldotToken.sol";
import {BulldotFeeVault} from "../src/BulldotFeeVault.sol";
import {BulldotRouter} from "../src/BulldotRouter.sol";
import {BulldotV4Math} from "../src/libraries/BulldotV4Math.sol";
import {IBulldotFactory} from "../src/interfaces/IBulldotFactory.sol";
import {IBulldotBondingCurve} from "../src/interfaces/IBulldotBondingCurve.sol";
import {IB20Stock} from "../src/interfaces/IB20Stock.sol";
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockUniswapV4PoolManager} from "../src/mocks/MockUniswapV4PoolManager.sol";
import {
    PoolKey,
    PoolId,
    PoolIdLibrary,
    PoolStateLibrary,
    IPoolManager,
    IUnlockCallback
} from "../src/interfaces/IUniswapV4Minimal.sol";

/**
 * @notice Helper harness simulating permissionless external actors calling `PoolManager.initialize`,
 *         `modifyLiquidity`, and `swap` against predictable or live Uniswap v4 pool keys.
 */
contract PoolAttacker is IUnlockCallback {
    struct Action {
        uint8 kind; // 1 = modifyLiquidity, 2 = swap
        PoolKey key;
        int256 liqDelta;
        bool zeroForOne;
        uint256 amountIn;
    }

    IPoolManager public immutable pm;

    constructor(IPoolManager _pm) {
        pm = _pm;
    }

    function preInit(PoolKey memory key, uint160 sqrtPriceX96) external {
        pm.initialize(key, sqrtPriceX96);
    }

    function modifyLiquidity(PoolKey memory key, int256 liqDelta) external {
        pm.unlock(abi.encode(Action({kind: 1, key: key, liqDelta: liqDelta, zeroForOne: false, amountIn: 0})));
    }

    function swapExactIn(PoolKey memory key, bool zeroForOne, uint256 amountIn) external {
        pm.unlock(abi.encode(Action({kind: 2, key: key, liqDelta: 0, zeroForOne: zeroForOne, amountIn: amountIn})));
    }

    function unlockCallback(bytes calldata rawData) external override returns (bytes memory) {
        require(msg.sender == address(pm), "ONLY_PM");
        Action memory a = abi.decode(rawData, (Action));

        int256 delta;
        if (a.kind == 1) {
            (delta,) = pm.modifyLiquidity(
                a.key,
                IPoolManager.ModifyLiquidityParams({
                    tickLower: -887220, tickUpper: 887220, liquidityDelta: a.liqDelta, salt: bytes32(0)
                }),
                ""
            );
        } else {
            delta = pm.swap(
                a.key,
                IPoolManager.SwapParams({
                    zeroForOne: a.zeroForOne,
                    amountSpecified: -int256(a.amountIn),
                    sqrtPriceLimitX96: a.zeroForOne
                        ? BulldotV4Math.MIN_SQRT_PRICE + 1
                        : BulldotV4Math.MAX_SQRT_PRICE - 1
                }),
                ""
            );
        }

        int128 d0 = int128(delta >> 128);
        int128 d1 = int128(delta);

        if (d0 < 0) {
            uint256 owe0 = uint256(uint128(-d0));
            pm.sync(a.key.currency0);
            require(IB20Stock(a.key.currency0).transfer(address(pm), owe0), "T0");
            pm.settle();
        } else if (d0 > 0) {
            pm.take(a.key.currency0, address(this), uint256(uint128(d0)));
        }

        if (d1 < 0) {
            uint256 owe1 = uint256(uint128(-d1));
            pm.sync(a.key.currency1);
            require(IB20Stock(a.key.currency1).transfer(address(pm), owe1), "T1");
            pm.settle();
        } else if (d1 > 0) {
            pm.take(a.key.currency1, address(this), uint256(uint128(d1)));
        }

        return "";
    }
}

contract BulldotPreInitGriefingTest is Test {
    using PoolIdLibrary for PoolKey;

    BulldotFactory public factory;
    BulldotRouter public router;
    BulldotFeeVault public feeVault;
    MockUniswapV4PoolManager public poolManager;
    PoolAttacker public attacker;

    MockB20Stock public bCOIN;
    MockB20Stock public bNVDA;

    address public owner = address(0xAAAA);
    address public creator = address(0xBBBB);
    address public buyer = address(0xCCCC);
    address public secondBuyer = address(0xDDDD);
    address public keeper = address(0xEEEE);

    function setUp() public {
        vm.startPrank(owner);
        poolManager = new MockUniswapV4PoolManager();
        attacker = new PoolAttacker(IPoolManager(address(poolManager)));
        bCOIN = new MockB20Stock("Coinbase Tokenized Stock", "bCOIN");
        bNVDA = new MockB20Stock("NVIDIA Tokenized Stock", "bNVDA");

        feeVault = new BulldotFeeVault();
        BulldotCurveDeployer curveDeployer = new BulldotCurveDeployer();

        address[] memory stocks = new address[](2);
        stocks[0] = address(bCOIN);
        stocks[1] = address(bNVDA);

        factory = new BulldotFactory(
            address(poolManager), address(0), owner, address(feeVault), address(0), address(curveDeployer), stocks
        );
        feeVault.setFactory(address(factory));
        router = new BulldotRouter(address(factory), address(poolManager));

        factory.setStockCurveConfig(address(bCOIN), 24 * 1e18, 40 * 1e18);
        factory.setStockCurveConfig(address(bNVDA), 42 * 1e18, 71 * 1e18);
        vm.stopPrank();
    }

    function _buildPoolKey(address token, address stock) internal pure returns (PoolKey memory) {
        return PoolKey({
            currency0: token < stock ? token : stock,
            currency1: token < stock ? stock : token,
            fee: 3000,
            tickSpacing: 60,
            hooks: address(0)
        });
    }

    function _curveSpotB20PerTokenX36(BulldotBondingCurve curve, MockB20Stock stock) internal view returns (uint256) {
        uint256 rawVirtualB20 = stock.sharesToTokens(curve.virtualSharesReserve());
        return BulldotV4Math.mulDiv(rawVirtualB20, 1e36, curve.virtualTokenReserve());
    }

    function _poolSpotB20PerTokenX36(address token, address stock) internal view returns (uint256) {
        PoolKey memory key = _buildPoolKey(token, stock);
        (bool initialized, uint160 sqrtPriceX96, uint128 liq) =
            PoolStateLibrary.getPoolState(IPoolManager(address(poolManager)), key);
        assertTrue(initialized && sqrtPriceX96 > 0 && liq > 0, "Pool must be active with liquidity");

        if (token < stock) {
            uint256 sX24 = BulldotV4Math.mulDiv(uint256(sqrtPriceX96), 1e24, 1 << 96);
            return BulldotV4Math.mulDiv(sX24, sX24, 1e12);
        } else {
            uint256 invSX24 = BulldotV4Math.mulDiv(1 << 96, 1e24, uint256(sqrtPriceX96));
            return BulldotV4Math.mulDiv(invSX24, invSX24, 1e12);
        }
    }

    function _assertRelativeDiffWithin10Bps(uint256 a, uint256 b, string memory label) internal pure {
        uint256 diff = a > b ? a - b : b - a;
        uint256 relE18 = BulldotV4Math.mulDiv(diff, 1e18, b);
        assertLe(relE18, 1e15, label); // <= 0.10% (10 bps)
    }

    function _buyCurve(address who, BulldotBondingCurve curve, MockB20Stock stock, uint256 amountB20)
        internal
        returns (uint256)
    {
        stock.mint(who, amountB20);
        vm.startPrank(who);
        stock.approve(address(curve), amountB20);
        uint256 out = curve.buy(amountB20, 0, who);
        vm.stopPrank();
        return out;
    }

    function _predictPostBuySqrtPrice(BulldotBondingCurve curve, MockB20Stock stock, uint256 b20In)
        internal
        view
        returns (uint160)
    {
        (uint256 tokensOut, uint256 effectiveB20In,, uint256 fee) = curve.getAmountOutForBuy(b20In);
        uint256 netB20 = effectiveB20In - fee;
        uint256 b20Balance = stock.balanceOf(address(curve)) + netB20;
        uint256 tokenBalance = BulldotToken(curve.token()).balanceOf(address(curve)) - tokensOut;
        uint256 rawVirtualB20 = stock.sharesToTokens(curve.virtualSharesReserve() + stock.tokensToShares(netB20));
        uint256 finalVirtualTokens = curve.virtualTokenReserve() - tokensOut;

        uint256 b20ForLP = b20Balance;
        uint256 tokensForLP = BulldotV4Math.mulDiv(b20Balance, finalVirtualTokens, rawVirtualB20);
        if (tokensForLP > tokenBalance) {
            tokensForLP = tokenBalance;
            b20ForLP = BulldotV4Math.mulDiv(tokenBalance, rawVirtualB20, finalVirtualTokens);
        }

        if (curve.token() < address(stock)) {
            return BulldotV4Math.calculateSqrtPriceX96(tokensForLP, b20ForLP);
        }
        return BulldotV4Math.calculateSqrtPriceX96(b20ForLP, tokensForLP);
    }

    function _computeTargetSqrt(address tokenAddr, address stockAddr, uint256 tokenAmount, uint256 b20Amount)
        internal
        pure
        returns (uint160)
    {
        if (tokenAddr < stockAddr) {
            return BulldotV4Math.calculateSqrtPriceX96(tokenAmount, b20Amount);
        }
        return BulldotV4Math.calculateSqrtPriceX96(b20Amount, tokenAmount);
    }

    // --- Helper / Library Verification ---

    function test_PoolStateLibrary_ReadsUninitializedZeroLiqAndActiveLiq() public {
        vm.prank(creator);
        (address tokenAddr,) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "StateRead",
                symbol: "STAT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        PoolKey memory key = _buildPoolKey(tokenAddr, address(bCOIN));

        (bool init0, uint160 sqrt0, uint128 liq0) =
            PoolStateLibrary.getPoolState(IPoolManager(address(poolManager)), key);
        assertFalse(init0);
        assertEq(sqrt0, 0);
        assertEq(liq0, 0);

        uint160 initPrice = uint160(1 << 96);
        attacker.preInit(key, initPrice);
        (bool init1, uint160 sqrt1, uint128 liq1) =
            PoolStateLibrary.getPoolState(IPoolManager(address(poolManager)), key);
        assertTrue(init1);
        assertEq(sqrt1, initPrice);
        assertEq(liq1, 0);
    }

    function test_IsPriceWithin10Bps_Boundaries() public pure {
        uint160 p = uint160(1 << 96);
        assertTrue(BulldotV4Math.isPriceWithin10Bps(p, p), "Exact price match must pass");
        assertFalse(BulldotV4Math.isPriceWithin10Bps(0, p), "Zero sqrt price must fail");

        // sqrt(1.0009) ~= 1.0004499 => within 0.1%
        uint160 pWithin = uint160((uint256(p) * 10_004) / 10_000);
        assertTrue(BulldotV4Math.isPriceWithin10Bps(p, pWithin), "+0.08% price diff should pass");
        assertTrue(BulldotV4Math.isPriceWithin10Bps(pWithin, p), "-0.08% price diff should pass");

        // sqrt(1.0020) ~= 1.0010 => > 0.1%
        uint160 pOutside = uint160((uint256(p) * 10_010) / 10_000);
        assertFalse(BulldotV4Math.isPriceWithin10Bps(p, pOutside), "+0.20% price diff must fail");
        assertFalse(BulldotV4Math.isPriceWithin10Bps(pOutside, p), "-0.20% price diff must fail");
    }

    // --- Bonding Curve Pre-Initialization Cases ---

    function test_Graduation_PreInitAtCorrectPrice() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "PreInitExact",
                symbol: "PIEX",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        _buyCurve(buyer, curve, bCOIN, 15 * 1e18);
        assertFalse(curve.isGraduated());

        uint160 expectedSqrt = _predictPostBuySqrtPrice(curve, bCOIN, 100 * 1e18);
        PoolKey memory key = _buildPoolKey(tokenAddr, address(bCOIN));
        attacker.preInit(key, expectedSqrt);

        // Crossing targetShares must succeed cleanly without reverting
        _buyCurve(secondBuyer, curve, bCOIN, 100 * 1e18);

        assertTrue(curve.isGraduated(), "Curve should graduate cleanly");
        assertFalse(curve.pendingGraduation(), "pendingGraduation should be false");

        (bool init, uint160 finalSqrt, uint128 finalLiq) = poolManager.getPoolState(key);
        assertTrue(init && finalLiq > 0, "Pool must hold locked LP");
        assertEq(finalSqrt, expectedSqrt, "Pool price must equal expected price");

        uint256 curveSpotX36 = _curveSpotB20PerTokenX36(curve, bCOIN);
        uint256 poolSpotX36 = _poolSpotB20PerTokenX36(tokenAddr, address(bCOIN));
        _assertRelativeDiffWithin10Bps(poolSpotX36, curveSpotX36, "Pool spot diverges >0.1% from curve");
    }

    function test_Graduation_PreInitAtJunkPriceZeroLiquidity() public {
        // Test BOTH high junk price (price reset down) and low junk price (price reset up)
        MockB20Stock[2] memory stocks = [bCOIN, bNVDA];
        uint256[2] memory junkMultDiv = [uint256(25), uint256(25)];

        for (uint256 i = 0; i < 2; i++) {
            MockB20Stock stock = stocks[i];
            vm.prank(creator);
            (address tokenAddr, address curveAddr) = factory.createBondingCurve(
                IBulldotFactory.BondingCurveParams({
                    name: i == 0 ? "JunkHigh" : "JunkLow",
                    symbol: i == 0 ? "JHGH" : "JLOW",
                    b20Stock: address(stock),
                    feeRecipient: creator,
                    creatorFeeBps: 100,
                    maxWalletBps: 0
                })
            );
            BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

            _buyCurve(buyer, curve, stock, 10 * 1e18);
            uint160 expectedSqrt = _predictPostBuySqrtPrice(curve, stock, 200 * 1e18);
            uint160 junkSqrt = i == 0
                ? uint160(uint256(expectedSqrt) * junkMultDiv[i])
                : uint160(uint256(expectedSqrt) / junkMultDiv[i]);

            PoolKey memory key = _buildPoolKey(tokenAddr, address(stock));
            attacker.preInit(key, junkSqrt);

            // Final buy crosses targetShares against a junk pre-init with zero liquidity
            _buyCurve(secondBuyer, curve, stock, 200 * 1e18);

            assertTrue(curve.isGraduated(), "Zero-liq junk pre-init must still graduate");
            assertFalse(curve.pendingGraduation(), "pendingGraduation should stay false");

            (bool init,, uint128 liq) = poolManager.getPoolState(key);
            assertTrue(init && liq > 0, "Full-range liquidity should be locked");

            uint256 curveSpotX36 = _curveSpotB20PerTokenX36(curve, stock);
            uint256 poolSpotX36 = _poolSpotB20PerTokenX36(tokenAddr, address(stock));
            _assertRelativeDiffWithin10Bps(
                poolSpotX36, curveSpotX36, "Reset pool price must match curve spot within 0.1%"
            );
        }
    }

    function test_Graduation_PreInitWithForeignLiquidity_DegradesSafelyAndRetries() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "ForeignLiq",
                symbol: "FRLQ",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        // Attacker buys tokens early so they can genuinely seed two-sided foreign LP on PoolManager
        uint256 attackerTokens = _buyCurve(address(attacker), curve, bCOIN, 4 * 1e18);
        assertGt(attackerTokens, 0);

        uint160 expectedSqrt = _predictPostBuySqrtPrice(curve, bCOIN, 100 * 1e18);
        // Set junk sqrtPriceX96 3x higher than expected target (9x spot price error, >0.1%)
        uint160 junkSqrt = uint160(uint256(expectedSqrt) * 3);
        PoolKey memory key = _buildPoolKey(tokenAddr, address(bCOIN));
        attacker.preInit(key, junkSqrt);

        uint128 foreignLiq = BulldotV4Math.computeFullRangeLiquidity(
            junkSqrt,
            tokenAddr < address(bCOIN) ? attackerTokens / 2 : 1e18,
            tokenAddr < address(bCOIN) ? 1e18 : attackerTokens / 2
        );
        bCOIN.mint(address(attacker), 5 * 1e18);
        attacker.modifyLiquidity(key, int256(uint256(foreignLiq)));

        // Final buy hits targetShares -> must NOT revert; must enter pendingGraduation and emit PoolPreInitialized
        bCOIN.mint(buyer, 100 * 1e18);
        vm.startPrank(buyer);
        bCOIN.approve(curveAddr, 100 * 1e18);
        vm.expectEmit(true, false, false, true, curveAddr);
        emit IBulldotBondingCurve.PoolPreInitialized(tokenAddr, junkSqrt);
        curve.buy(100 * 1e18, 0, buyer);
        vm.stopPrank();

        assertFalse(curve.isGraduated(), "isGraduated must remain false while foreign LP blocks graduation");
        assertTrue(curve.pendingGraduation(), "pendingGraduation must be true");

        // While pending, buys with minTokensOut=0 retry cleanly without reverting, and sells continue safely
        uint256 zeroBuyOut = _buyCurve(secondBuyer, curve, bCOIN, 2 * 1e18);
        assertEq(zeroBuyOut, 0, "Extra buy above target refunds cleanly without revert");

        uint256 sellTokenAmount = attackerTokens / 4;
        uint256 bCOINBeforeSell = bCOIN.balanceOf(address(attacker));
        vm.startPrank(address(attacker));
        BulldotToken(tokenAddr).approve(curveAddr, sellTokenAmount);
        uint256 soldB20 = curve.sell(sellTokenAmount, 0, address(attacker));
        vm.stopPrank();
        assertGt(soldB20, 0);
        assertEq(bCOIN.balanceOf(address(attacker)), bCOINBeforeSell + soldB20);
        assertFalse(curve.pendingGraduation(), "Selling below target should clear pendingGraduation");

        // Below targetShares, manual graduate() properly reverts TargetNotReached
        vm.prank(keeper);
        vm.expectRevert(BulldotBondingCurve.TargetNotReached.selector);
        curve.graduate();

        // Buying back past targetShares enters pendingGraduation again safely
        _buyCurve(secondBuyer, curve, bCOIN, 50 * 1e18);
        assertTrue(curve.pendingGraduation());
        assertFalse(curve.isGraduated());

        // Anyone retrying graduate() while blocker persists degrades safely without reverting
        vm.prank(keeper);
        curve.graduate();
        assertTrue(curve.pendingGraduation());
        assertFalse(curve.isGraduated());

        // Attacker removes foreign LP (bringing pool liquidity back to 0)
        attacker.modifyLiquidity(key, -int256(uint256(foreignLiq)));
        (,, uint128 liqAfterRemoval) = poolManager.getPoolState(key);
        assertEq(liqAfterRemoval, 0);

        // Now anyone can retry graduate() and complete graduation cleanly at spot price
        vm.prank(keeper);
        curve.graduate();

        assertTrue(curve.isGraduated(), "Retry graduate() should succeed once foreign LP clears");
        assertFalse(curve.pendingGraduation(), "pendingGraduation must reset to false");

        uint256 curveSpotX36 = _curveSpotB20PerTokenX36(curve, bCOIN);
        uint256 poolSpotX36 = _poolSpotB20PerTokenX36(tokenAddr, address(bCOIN));
        _assertRelativeDiffWithin10Bps(poolSpotX36, curveSpotX36, "Pool spot after retry must be within 0.1%");
    }

    function test_Graduation_PreInitWithForeignLiquidity_RetriesOncePriceAligned() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "AlignPrice",
                symbol: "ALGN",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        uint256 attackerTokens = _buyCurve(address(attacker), curve, bCOIN, 4 * 1e18);
        uint160 expectedSqrt = _predictPostBuySqrtPrice(curve, bCOIN, 100 * 1e18);
        // Set initial sqrt 1.05x above expected (> 0.1% spot difference), within easy swap reach
        uint160 skewedSqrt = uint160((uint256(expectedSqrt) * 105) / 100);

        PoolKey memory key = _buildPoolKey(tokenAddr, address(bCOIN));
        attacker.preInit(key, skewedSqrt);

        uint256 maxAmt0 = tokenAddr < address(bCOIN) ? attackerTokens / 4 : 2 * 1e18;
        uint256 maxAmt1 = tokenAddr < address(bCOIN) ? 2 * 1e18 : attackerTokens / 4;
        uint128 foreignLiq = BulldotV4Math.computeFullRangeLiquidity(skewedSqrt, maxAmt0, maxAmt1);
        bCOIN.mint(address(attacker), 10 * 1e18);
        attacker.modifyLiquidity(key, int256(uint256(foreignLiq)));

        _buyCurve(buyer, curve, bCOIN, 100 * 1e18);
        assertTrue(curve.pendingGraduation());
        assertFalse(curve.isGraduated());

        // Compute swap input needed to push mock pool reserves close enough to expectedSqrt (spot within <=0.1%)
        uint256 r0 = poolManager.poolReserve0(PoolId.unwrap(key.toId()));
        uint256 r1 = poolManager.poolReserve1(PoolId.unwrap(key.toId()));
        // Desired reserve0 / reserve1 corresponding to expectedSqrt -> move pool sqrt DOWN via zeroForOne swap
        // target r0_new = sqrt((r0 * r1) * 2^192 / expectedSqrt^2)
        uint256 targetR1PerR0X36 = tokenAddr < address(bCOIN)
            ? _curveSpotB20PerTokenX36(curve, bCOIN)
            : BulldotV4Math.mulDiv(1e72, 1, _curveSpotB20PerTokenX36(curve, bCOIN));
        uint256 kDivSlopeX18 = BulldotV4Math.mulDiv(r0 * r1, 1e18, targetR1PerR0X36 / 1e18);
        uint256 targetR0 = BulldotV4Math.sqrt(kDivSlopeX18);
        uint256 swapIn0 = targetR0 > r0 ? ((targetR0 - r0) * 1000) / 997 : 1;

        attacker.swapExactIn(key, true, swapIn0);

        (, uint160 alignedSqrt,) = poolManager.getPoolState(key);
        assertTrue(
            BulldotV4Math.isPriceWithin10Bps(alignedSqrt, expectedSqrt),
            "Pre-condition: swap should align pool within 10 bps"
        );

        // Anyone retries graduate() while foreign LP remains in the pool -> must succeed at aligned price!
        vm.prank(keeper);
        curve.graduate();

        assertTrue(curve.isGraduated(), "Graduation should succeed once price aligns within 0.1%");
        assertFalse(curve.pendingGraduation());

        uint256 curveSpotX36 = _curveSpotB20PerTokenX36(curve, bCOIN);
        uint256 poolSpotX36 = _poolSpotB20PerTokenX36(tokenAddr, address(bCOIN));
        _assertRelativeDiffWithin10Bps(poolSpotX36, curveSpotX36, "Pool spot must stay within 0.1% of curve spot");
    }

    // --- Instant Launch Pre-Initialization Cases ---

    function test_InstantLaunch_PreInitAtCorrectPrice() public {
        address predictedToken = vm.computeCreateAddress(address(factory), vm.getNonce(address(factory)));
        uint256 b20In = 20 * 1e18;
        uint16 creatorFeeBps = 100;
        uint256 netB20 = b20In - (b20In * creatorFeeBps) / 10_000;
        uint256 tokenTotalSupply = 1_000_000_000 * 1e18;

        uint160 expectedSqrt = _computeTargetSqrt(predictedToken, address(bCOIN), tokenTotalSupply, netB20);
        PoolKey memory key = _buildPoolKey(predictedToken, address(bCOIN));
        attacker.preInit(key, expectedSqrt);

        bCOIN.mint(creator, b20In);
        vm.startPrank(creator);
        bCOIN.approve(address(factory), b20In);
        (address launchedToken,) = factory.createInstantPool(
            IBulldotFactory.InstantPoolParams({
                name: "InstantExact",
                symbol: "INEX",
                b20Stock: address(bCOIN),
                b20Amount: b20In,
                feeRecipient: creator,
                creatorFeeBps: creatorFeeBps
            })
        );
        vm.stopPrank();

        assertEq(launchedToken, predictedToken);
        assertFalse(factory.pendingInstantPool(launchedToken));

        (, uint160 finalSqrt, uint128 finalLiq) = poolManager.getPoolState(key);
        assertGt(finalLiq, 0, "Instant pool must hold locked LP");
        assertEq(finalSqrt, expectedSqrt);

        uint256 targetSpotX36 = BulldotV4Math.mulDiv(netB20, 1e36, tokenTotalSupply);
        uint256 poolSpotX36 = _poolSpotB20PerTokenX36(launchedToken, address(bCOIN));
        _assertRelativeDiffWithin10Bps(poolSpotX36, targetSpotX36, "Instant pool spot must match target");
    }

    function test_InstantLaunch_PreInitAtJunkPriceZeroLiquidity() public {
        for (uint256 dir = 0; dir < 2; dir++) {
            address predictedToken = vm.computeCreateAddress(address(factory), vm.getNonce(address(factory)));
            uint256 b20In = 25 * 1e18;
            uint256 netB20 = b20In - (b20In * 100) / 10_000;
            uint256 tokenTotalSupply = 1_000_000_000 * 1e18;

            uint160 expectedSqrt = _computeTargetSqrt(predictedToken, address(bCOIN), tokenTotalSupply, netB20);
            uint160 junkSqrt = dir == 0 ? uint160(uint256(expectedSqrt) * 20) : uint160(uint256(expectedSqrt) / 20);

            PoolKey memory key = _buildPoolKey(predictedToken, address(bCOIN));
            attacker.preInit(key, junkSqrt);

            bCOIN.mint(creator, b20In);
            vm.startPrank(creator);
            bCOIN.approve(address(factory), b20In);
            (address launchedToken,) = factory.createInstantPool(
                IBulldotFactory.InstantPoolParams({
                    name: dir == 0 ? "InstJunkHi" : "InstJunkLo",
                    symbol: dir == 0 ? "IJHI" : "IJLO",
                    b20Stock: address(bCOIN),
                    b20Amount: b20In,
                    feeRecipient: creator,
                    creatorFeeBps: 100
                })
            );
            vm.stopPrank();

            assertEq(launchedToken, predictedToken);
            assertFalse(factory.pendingInstantPool(launchedToken));

            (,, uint128 finalLiq) = poolManager.getPoolState(key);
            assertGt(finalLiq, 0, "Pool must hold full-range LP after zero-liq reset");

            uint256 targetSpotX36 = BulldotV4Math.mulDiv(netB20, 1e36, tokenTotalSupply);
            uint256 poolSpotX36 = _poolSpotB20PerTokenX36(launchedToken, address(bCOIN));
            _assertRelativeDiffWithin10Bps(poolSpotX36, targetSpotX36, "Reset instant pool spot diverges >0.1%");
        }
    }

    function test_InstantLaunch_PreInitWithForeignLiquidity_DegradesSafelyAndRetries() public {
        address predictedToken = vm.computeCreateAddress(address(factory), vm.getNonce(address(factory)));
        uint256 b20In = 30 * 1e18;
        uint16 creatorFeeBps = 100;
        uint256 netB20 = b20In - (b20In * creatorFeeBps) / 10_000;
        uint256 tokenTotalSupply = 1_000_000_000 * 1e18;

        PoolKey memory key = _buildPoolKey(predictedToken, address(bCOIN));

        // Seed realistic single-sided foreign liquidity needing 0 units of not-yet-deployed predictedToken:
        // If predictedToken == currency0, sqrtP = 2^97 yields amount0 == (1 << 96) / 2^97 == 0 and amount1 == 2 wei.
        // If predictedToken == currency1, sqrtP = 2^96 - 1 yields amount1 == (1 * (2^96 - 1)) >> 96 == 0 and amount0 == 1 wei.
        uint128 foreignLiq = 1;
        uint160 junkSqrt = predictedToken < address(bCOIN) ? uint160(uint256(1) << 97) : uint160((uint256(1) << 96) - 1);

        attacker.preInit(key, junkSqrt);
        bCOIN.mint(address(attacker), 1e20);
        attacker.modifyLiquidity(key, int256(uint256(foreignLiq)));

        // Instant launch must NOT revert; it enters pendingInstantPool and escrows netB20 + 1B tokens safely
        bCOIN.mint(creator, b20In);
        vm.startPrank(creator);
        bCOIN.approve(address(factory), b20In);
        vm.expectEmit(true, false, false, true, address(factory));
        emit IBulldotFactory.PoolPreInitialized(predictedToken, junkSqrt);
        (address token1,) = factory.createInstantPool(
            IBulldotFactory.InstantPoolParams({
                name: "PendingInst",
                symbol: "PINS",
                b20Stock: address(bCOIN),
                b20Amount: b20In,
                feeRecipient: creator,
                creatorFeeBps: creatorFeeBps
            })
        );
        vm.stopPrank();

        assertEq(token1, predictedToken);
        assertTrue(factory.pendingInstantPool(token1));
        assertEq(BulldotToken(token1).balanceOf(address(factory)), tokenTotalSupply);
        assertEq(bCOIN.balanceOf(address(factory)), netB20);

        // Launch a SECOND clean instant pool with the same bCOIN stock while token1 is pending;
        // verify token2's rounding dust sweep leaves token1's escrowed netB20 untouched!
        bCOIN.mint(creator, 10 * 1e18);
        vm.startPrank(creator);
        bCOIN.approve(address(factory), 10 * 1e18);
        (address token2,) = factory.createInstantPool(
            IBulldotFactory.InstantPoolParams({
                name: "SiblingInst",
                symbol: "SIBL",
                b20Stock: address(bCOIN),
                b20Amount: 10 * 1e18,
                feeRecipient: creator,
                creatorFeeBps: 0
            })
        );
        vm.stopPrank();
        assertFalse(factory.pendingInstantPool(token2));
        assertEq(bCOIN.balanceOf(address(factory)), netB20, "Escrowed pending B20 must never be swept by sibling");

        // Early retry before foreign LP clears remains safely pending
        vm.prank(keeper);
        factory.retryInstantPool(token1);
        assertTrue(factory.pendingInstantPool(token1));

        // Attacker withdraws foreign LP -> pool now has zero liquidity at junk price
        attacker.modifyLiquidity(key, -int256(uint256(foreignLiq)));

        // Anyone retries retryInstantPool(token1) -> succeeds cleanly at exact target spot price!
        vm.prank(keeper);
        factory.retryInstantPool(token1);

        assertFalse(factory.pendingInstantPool(token1), "pendingInstantPool must clear after completion");
        assertEq(BulldotToken(token1).balanceOf(address(factory)), 0, "Factory should hold 0 tokens after completion");
        assertEq(bCOIN.balanceOf(address(factory)), 0, "Factory should hold 0 B20 after completion");

        // Non-pending pool retry reverts cleanly
        vm.prank(keeper);
        vm.expectRevert(BulldotFactory.InstantPoolNotPending.selector);
        factory.retryInstantPool(token1);

        uint256 targetSpotX36 = BulldotV4Math.mulDiv(netB20, 1e36, tokenTotalSupply);
        uint256 poolSpotX36 = _poolSpotB20PerTokenX36(token1, address(bCOIN));
        _assertRelativeDiffWithin10Bps(
            poolSpotX36, targetSpotX36, "Retried instant pool spot must equal target within 0.1%"
        );
    }
}
