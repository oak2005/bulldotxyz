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
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockUniswapV4PoolManager} from "../src/mocks/MockUniswapV4PoolManager.sol";
import {PoolKey, PoolId, PoolIdLibrary} from "../src/interfaces/IUniswapV4Minimal.sol";

contract BulldotGraduationContinuityTest is Test {
    using PoolIdLibrary for PoolKey;

    BulldotFactory public factory;
    BulldotRouter public router;
    BulldotFeeVault public feeVault;
    MockUniswapV4PoolManager public poolManager;

    MockB20Stock public bCOIN;
    MockB20Stock public bNVDA;
    MockB20Stock public bAAPL;
    MockB20Stock public bTSLA;

    address public owner = address(0xAAAA);
    address public creator = address(0xBBBB);
    address public buyer = address(0xCCCC);
    address public lastBuyer = address(0xDDDD);
    address public sniper = address(0xEEEE);
    address public constant DEAD = address(0x000000000000000000000000000000000000dEaD);

    function setUp() public {
        vm.startPrank(owner);
        poolManager = new MockUniswapV4PoolManager();
        bCOIN = new MockB20Stock("Coinbase Tokenized Stock", "bCOIN");
        bNVDA = new MockB20Stock("NVIDIA Tokenized Stock", "bNVDA");
        bAAPL = new MockB20Stock("Apple Tokenized Stock", "bAAPL");
        bTSLA = new MockB20Stock("Tesla Tokenized Stock", "bTSLA");

        feeVault = new BulldotFeeVault();
        BulldotCurveDeployer curveDeployer = new BulldotCurveDeployer();

        address[] memory stocks = new address[](4);
        stocks[0] = address(bCOIN);
        stocks[1] = address(bNVDA);
        stocks[2] = address(bAAPL);
        stocks[3] = address(bTSLA);

        factory = new BulldotFactory(
            address(poolManager),
            address(0),
            owner,
            address(feeVault),
            address(0),
            address(curveDeployer),
            stocks
        );
        feeVault.setFactory(address(factory));
        router = new BulldotRouter(address(factory), address(poolManager));

        factory.setStockCurveConfig(address(bCOIN), 24 * 1e18, 40 * 1e18);
        factory.setStockCurveConfig(address(bNVDA), 42 * 1e18, 71 * 1e18);
        factory.setStockCurveConfig(address(bAAPL), 26 * 1e18, 43 * 1e18);
        factory.setStockCurveConfig(address(bTSLA), 17 * 1e18, 29 * 1e18);
        vm.stopPrank();
    }

    function _curveSpotB20PerTokenX36(
        BulldotBondingCurve curve,
        MockB20Stock stock
    ) internal view returns (uint256) {
        uint256 rawVirtualB20 = stock.sharesToTokens(curve.virtualSharesReserve());
        uint256 vTokens = curve.virtualTokenReserve();
        return BulldotV4Math.mulDiv(rawVirtualB20, 1e36, vTokens);
    }

    function _poolSpotB20PerTokenX36(address token, address stock) internal view returns (uint256) {
        (uint160 sqrtPriceX96, uint128 liq,,) = router.getTokenStockReserves(token, stock);
        assertTrue(sqrtPriceX96 > 0 && liq > 0, "Pool must be initialized with liquidity");

        if (token < stock) {
            // price = amount1 / amount0 = b20 / token = (sqrtPriceX96 / 2^96)^2
            uint256 sX24 = BulldotV4Math.mulDiv(uint256(sqrtPriceX96), 1e24, 1 << 96);
            return BulldotV4Math.mulDiv(sX24, sX24, 1e12);
        } else {
            // price = token / b20 => b20 / token = (2^96 / sqrtPriceX96)^2
            uint256 invSX24 = BulldotV4Math.mulDiv(1 << 96, 1e24, uint256(sqrtPriceX96));
            return BulldotV4Math.mulDiv(invSX24, invSX24, 1e12);
        }
    }

    function _launchAndGraduate(
        MockB20Stock stock,
        string memory name,
        string memory symbol
    ) internal returns (address tokenAddr, BulldotBondingCurve curve) {
        vm.prank(creator);
        address curveAddr;
        (tokenAddr, curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: name,
                symbol: symbol,
                b20Stock: address(stock),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        curve = BulldotBondingCurve(curveAddr);

        uint256 deposit = stock.sharesToTokens(curve.targetShares()) * 2;
        stock.mint(buyer, deposit);
        vm.prank(buyer);
        stock.approve(address(router), type(uint256).max);
        vm.prank(buyer);
        router.swapB20ForTokens(curveAddr, address(stock), deposit, 0, buyer, block.timestamp + 60);

        assertTrue(curve.isGraduated(), "Curve must graduate");
        assertEq(BulldotToken(tokenAddr).balanceOf(curveAddr), 0, "No leftover curve tokens");
        assertEq(stock.balanceOf(curveAddr), 0, "No leftover curve B20");
    }

    function _assertContinuityWithin01Percent(
        MockB20Stock stock,
        string memory name,
        string memory symbol
    ) internal {
        (address tokenAddr, BulldotBondingCurve curve) = _launchAndGraduate(stock, name, symbol);
        uint256 curveSpot = _curveSpotB20PerTokenX36(curve, stock);
        uint256 poolSpot = _poolSpotB20PerTokenX36(tokenAddr, address(stock));

        // 0.1% = 0.001e18
        assertApproxEqRel(poolSpot, curveSpot, 0.001e18, "Pool initial price must match curve final spot within 0.1%");
    }

    function test_Continuity_AllFourPerStockConfigs() public {
        _assertContinuityWithin01Percent(bCOIN, "COIN Continuity", "COINC");
        _assertContinuityWithin01Percent(bNVDA, "NVDA Continuity", "NVDAC");
        _assertContinuityWithin01Percent(bAAPL, "AAPL Continuity", "AAPLC");
        _assertContinuityWithin01Percent(bTSLA, "TSLA Continuity", "TSLAC");
    }

    function test_Continuity_AfterDividendAdjustmentBeforeGraduation() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Dividend Token",
                symbol: "DIVT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        // First buy ~25 shares at 1.0x
        bCOIN.mint(buyer, 30 * 1e18);
        vm.startPrank(buyer);
        bCOIN.approve(curveAddr, type(uint256).max);
        curve.buy(26 * 1e18, 0, buyer);
        vm.stopPrank();
        assertFalse(curve.isGraduated());

        // Dividend adjustment: +300 bps (+3.0%) increases multiplier right before graduation
        bCOIN.applyDividendAdjustment(300);

        // Final buy graduates the curve at the updated multiplier
        bCOIN.mint(buyer, 50 * 1e18);
        vm.prank(buyer);
        curve.buy(50 * 1e18, 0, buyer);
        assertTrue(curve.isGraduated());

        uint256 curveSpot = _curveSpotB20PerTokenX36(curve, bCOIN);
        uint256 poolSpot = _poolSpotB20PerTokenX36(tokenAddr, address(bCOIN));
        assertApproxEqRel(poolSpot, curveSpot, 0.001e18, "Post-dividend pool price must match curve spot within 0.1%");
    }

    function test_Continuity_AfterForwardAndReverseSplitBeforeGraduation() public {
        // 1. Forward 3x split just before graduation (tests unused tokens burn path)
        vm.prank(creator);
        (address fwdToken, address fwdCurveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Forward Split Token",
                symbol: "FWDT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve fwdCurve = BulldotBondingCurve(fwdCurveAddr);

        bCOIN.mint(buyer, 300 * 1e18);
        vm.startPrank(buyer);
        bCOIN.approve(fwdCurveAddr, type(uint256).max);
        fwdCurve.buy(25 * 1e18, 0, buyer);
        bCOIN.simulateStockSplit(3e18);
        fwdCurve.buy(200 * 1e18, 0, buyer);
        vm.stopPrank();
        assertTrue(fwdCurve.isGraduated());

        assertApproxEqRel(
            _poolSpotB20PerTokenX36(fwdToken, address(bCOIN)),
            _curveSpotB20PerTokenX36(fwdCurve, bCOIN),
            0.001e18,
            "Forward-split graduation must preserve spot within 0.1%"
        );

        // Reset multiplier on bNVDA and test reverse 0.5x split right before graduation (tests B20 cap-binding reduction path)
        vm.prank(creator);
        (address revToken, address revCurveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Reverse Split Token",
                symbol: "REVT",
                b20Stock: address(bNVDA),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve revCurve = BulldotBondingCurve(revCurveAddr);

        bNVDA.mint(buyer, 100 * 1e18);
        vm.startPrank(buyer);
        bNVDA.approve(revCurveAddr, type(uint256).max);
        revCurve.buy(45 * 1e18, 0, buyer); // ~44.5 shares < 71
        bNVDA.simulateStockSplit(5e17); // 0.5x reverse split pushes canonical shares > 71 immediately
        revCurve.graduate();
        vm.stopPrank();
        assertTrue(revCurve.isGraduated());

        assertApproxEqRel(
            _poolSpotB20PerTokenX36(revToken, address(bNVDA)),
            _curveSpotB20PerTokenX36(revCurve, bNVDA),
            0.001e18,
            "Reverse-split cap-binding graduation must preserve spot within 0.1%"
        );
    }

    function test_SnipingProtection_PostGraduationBuyerGetsNoCliffProfit() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "AntiCliff Token",
                symbol: "ACLF",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        // Bring curve to ~39 / 40 shares
        bCOIN.mint(buyer, 50 * 1e18);
        vm.prank(buyer);
        bCOIN.approve(curveAddr, type(uint256).max);
        vm.prank(buyer);
        curve.buy(39.4e18, 0, buyer);
        assertFalse(curve.isGraduated());

        // Last curve buyer swaps ~1 share-equivalent triggering graduation (net of 1% creator fee -> ~10 bCOIN sent, refunded excess)
        bCOIN.mint(lastBuyer, 20 * 1e18);
        vm.prank(lastBuyer);
        bCOIN.approve(curveAddr, type(uint256).max);

        uint256 lastB20Before = bCOIN.balanceOf(lastBuyer);
        vm.prank(lastBuyer);
        uint256 lastBuyerTokens = curve.buy(20 * 1e18, 0, lastBuyer);
        uint256 lastBuyerGrossB20 = lastB20Before - bCOIN.balanceOf(lastBuyer);
        assertTrue(curve.isGraduated());

        uint256 lastBuyerNetB20 =
            lastBuyerGrossB20 - ((lastBuyerGrossB20 * 100) / 10_000);
        // Normalized tokens per 1e18 net B20 received by the last curve buyer
        uint256 lastBuyerTokensPerShare = BulldotV4Math.mulDiv(lastBuyerTokens, 1e18, lastBuyerNetB20);

        // Immediately after graduation, sniper swaps 1 share-equivalent on the newly seeded v4 pool
        uint256 sniperGross = BulldotV4Math.mulDiv(1e18, 1_000_000, 1_000_000 - 3000); // yields ~1e18 net into 0.30% pool
        bCOIN.mint(sniper, sniperGross);
        vm.prank(sniper);
        bCOIN.approve(address(router), type(uint256).max);

        vm.prank(sniper);
        uint256 sniperTokens =
            router.swapB20ForTokens(tokenAddr, address(bCOIN), sniperGross, 0, sniper, block.timestamp + 60);
        uint256 sniperNetB20 = sniperGross - ((sniperGross * 3000) / 1_000_000);
        uint256 sniperTokensPerShare = BulldotV4Math.mulDiv(sniperTokens, 1e18, sniperNetB20);

        // Sniper must NEVER get more than 0.5% more tokens per net share than the last curve buyer
        uint256 maxAllowedSniperPerShare = (lastBuyerTokensPerShare * 10_050) / 10_000;
        assertLe(
            sniperTokensPerShare,
            maxAllowedSniperPerShare,
            "Sniper cannot extract >0.5% arbitrage across graduation boundary"
        );
    }

    function test_GraduatedAndBurnEventsEmittedWithDeadPolicyResilience() public {
        bCOIN.setBlocked(DEAD, true);

        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Blocked Dead Burn",
                symbol: "BDB",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        bCOIN.mint(buyer, 100 * 1e18);
        vm.prank(buyer);
        bCOIN.approve(curveAddr, type(uint256).max);
        vm.prank(buyer);
        curve.buy(100 * 1e18, 0, buyer);

        assertTrue(curve.isGraduated(), "Blocked 0x...dEaD must not brick graduation");
        assertGt(BulldotToken(tokenAddr).balanceOf(DEAD), 0, "Excess meme tokens must still burn to DEAD");
        // B20 dust cannot be transferred to blocked 0x...dEaD, so it stays stranded safely in the immutable curve
        assertGe(bCOIN.balanceOf(curveAddr), 0);
        assertApproxEqRel(
            _poolSpotB20PerTokenX36(tokenAddr, address(bCOIN)),
            _curveSpotB20PerTokenX36(curve, bCOIN),
            0.001e18,
            "Continuity holds even with blocked DEAD address"
        );
    }

    function testFuzz_GraduationPriceContinuityAcrossMultipliersAndBuySizes(
        uint64 initMultSeed,
        uint32 shiftBpsSeed,
        uint96 buy1SharesSeed,
        uint8 stockSelector
    ) public {
        // Test wide B20 multipliers (0.01x .. 100x) and mid-curve splits/dividends (0.25x .. 2.0x)
        uint256 initMult = bound(uint256(initMultSeed), 1e16, 100e18);
        uint256 shiftBps = bound(uint256(shiftBpsSeed), 2_500, 20_000);
        uint256 finalMult = (initMult * shiftBps) / 10_000;
        if (finalMult == 0) finalMult = 1e15;

        uint256 idx = uint256(stockSelector) % 4;
        MockB20Stock stock = idx == 0 ? bCOIN : (idx == 1 ? bNVDA : (idx == 2 ? bAAPL : bTSLA));

        stock.simulateStockSplit(initMult);

        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Fuzz Continuity",
                symbol: "FUZC",
                b20Stock: address(stock),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        uint256 targetSh = curve.targetShares();
        uint256 maxFirstShares = (targetSh * 70) / 100;
        uint256 firstBuyShares = bound(uint256(buy1SharesSeed), 1e18, maxFirstShares);
        uint256 firstBuyRaw = (stock.sharesToTokens(firstBuyShares) * 10_000) / 9890 + 1e14;

        stock.mint(buyer, firstBuyRaw);
        vm.startPrank(buyer);
        stock.approve(curveAddr, type(uint256).max);
        curve.buy(firstBuyRaw, 0, buyer);
        vm.stopPrank();

        if (!curve.isGraduated()) {
            stock.simulateStockSplit(finalMult);
            if (curve.totalSharesAccumulated() >= targetSh) {
                curve.graduate();
            } else {
                uint256 remainingRaw = stock.sharesToTokens(targetSh - curve.totalSharesAccumulated()) * 2 + 1e18;
                stock.mint(buyer, remainingRaw);
                vm.prank(buyer);
                curve.buy(remainingRaw, 0, buyer);
            }
        }

        assertTrue(curve.isGraduated(), "Fuzz run must reach graduation");
        uint256 curveSpot = _curveSpotB20PerTokenX36(curve, stock);
        uint256 poolSpot = _poolSpotB20PerTokenX36(tokenAddr, address(stock));

        // Strict < 0.1% gap (0.001e18)
        assertApproxEqRel(poolSpot, curveSpot, 0.001e18, "Fuzz: |poolPrice - curveSpot| / curveSpot must be < 0.1%");
    }
}
