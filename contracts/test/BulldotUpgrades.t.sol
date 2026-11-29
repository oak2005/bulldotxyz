// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {BulldotFactory} from "../src/BulldotFactory.sol";
import {BulldotCurveDeployer} from "../src/BulldotCurveDeployer.sol";
import {BulldotBondingCurve} from "../src/BulldotBondingCurve.sol";
import {BulldotToken} from "../src/BulldotToken.sol";
import {BulldotRouter} from "../src/BulldotRouter.sol";
import {BulldotFeeVault} from "../src/BulldotFeeVault.sol";
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockEquityPriceFeed} from "../src/mocks/MockEquityPriceFeed.sol";
import {MockUniswapV4PoolManager} from "../src/mocks/MockUniswapV4PoolManager.sol";
import {IBulldotFactory} from "../src/interfaces/IBulldotFactory.sol";
import {PoolId} from "../src/interfaces/IUniswapV4Minimal.sol";

contract BulldotUpgradesTest is Test {
    BulldotFactory public factory;
    BulldotRouter public router;
    BulldotFeeVault public feeVault;
    MockUniswapV4PoolManager public poolManager;

    MockB20Stock public bCOIN;
    MockB20Stock public bNVDA;
    MockB20Stock public bTSLA;

    MockEquityPriceFeed public coinFeed;
    MockEquityPriceFeed public nvdaFeed;

    address public owner = address(0xAAAA);
    address public creator = address(0xBBBB);
    address public trader = address(0xCCCC);
    address public treasuryAddr = address(0xDDDD);
    address public protocolTreasury = 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A;
    address public constant DEAD = address(0x000000000000000000000000000000000000dEaD);

    function setUp() public {
        vm.startPrank(owner);
        poolManager = new MockUniswapV4PoolManager();
        bCOIN = new MockB20Stock("Coinbase Tokenized Stock", "bCOIN");
        bNVDA = new MockB20Stock("NVIDIA Tokenized Stock", "bNVDA");
        bTSLA = new MockB20Stock("Tesla Tokenized Stock", "bTSLA");

        coinFeed = new MockEquityPriceFeed("COIN / USD", 250 * 1e8, true);
        nvdaFeed = new MockEquityPriceFeed("NVDA / USD", 140 * 1e8, true);

        feeVault = new BulldotFeeVault();
        BulldotCurveDeployer deployer = new BulldotCurveDeployer();

        address[] memory stocks = new address[](3);
        stocks[0] = address(bCOIN);
        stocks[1] = address(bNVDA);
        stocks[2] = address(bTSLA);

        factory = new BulldotFactory(
            address(poolManager),
            address(0),
            protocolTreasury,
            address(feeVault),
            address(0),
            address(deployer),
            stocks
        );
        feeVault.setFactory(address(factory));
        router = new BulldotRouter(address(factory), address(poolManager));
        vm.stopPrank();

        bCOIN.mint(creator, 1_000 * 1e18);
        bCOIN.mint(trader, 5_000 * 1e18);
        bNVDA.mint(trader, 5_000 * 1e18);
        bTSLA.mint(trader, 5_000 * 1e18);

        vm.deal(trader, 100 ether);
        vm.deal(creator, 100 ether);

        vm.startPrank(creator);
        bCOIN.approve(address(router), type(uint256).max);
        bCOIN.approve(address(factory), type(uint256).max);
        bCOIN.approve(address(feeVault), type(uint256).max);
        vm.stopPrank();

        vm.startPrank(trader);
        bCOIN.approve(address(router), type(uint256).max);
        bNVDA.approve(address(router), type(uint256).max);
        bTSLA.approve(address(router), type(uint256).max);
        bCOIN.approve(address(feeVault), type(uint256).max);
        vm.stopPrank();

        // Seed ETH / bCOIN v4 pool for 2-hop router quotes & swaps (1 ETH = 10 bCOIN)
        vm.prank(creator);
        router.seedEthStockPool{value: 10 ether}(address(bCOIN), 100 * 1e18);
    }

    // =========================================================================
    // 1. RESTRICTIONS & B20 POLICY TESTS
    // =========================================================================

    function test_B20Policy_BlockedAddressRevertsOnFaucetAndTransfers() public {
        assertTrue(bCOIN.isAuthorized(trader));
        bCOIN.setBlocked(trader, true);
        assertFalse(bCOIN.isAuthorized(trader));

        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, trader));
        bCOIN.faucet();

        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, trader));
        bCOIN.transfer(creator, 1e18);

        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, trader));
        bCOIN.transfer(trader, 1e18);
    }

    function test_B20Policy_BlockedRouterRevertsClearly() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Policy Token",
                symbol: "POL",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );

        // Blocking router rejects ETH->Stock->Token and Direct B20 swaps cleanly with AddressBlocked(router)
        bCOIN.setBlocked(address(router), true);

        vm.prank(trader);
        vm.expectRevert(); // Wrapped by PoolManager/Router transfer from PoolManager to router
        router.swapEthForTokens{value: 1 ether}(curveAddr, address(bCOIN), 0, trader, block.timestamp + 60);

        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, address(router)));
        router.swapB20ForTokens(tokenAddr, address(bCOIN), 1e18, 0, trader, block.timestamp + 60);
    }

    function test_B20Policy_BlockedFeeRecipientsBufferAndDoNotBrickTrading() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Safe Fee Curve",
                symbol: "SFC",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );

        // Block BOTH creator feeRecipient and protocolFeeRecipient
        bCOIN.setBlocked(creator, true);
        bCOIN.setBlocked(protocolTreasury, true);

        // Trading still succeeds and feeVault buffers creator fees without reverting user trade
        vm.prank(trader);
        uint256 out = router.swapB20ForTokens(curveAddr, address(bCOIN), 10 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(out > 0);

        (, , , uint256 pendingRaw, ) = feeVault.getFeeMetrics(tokenAddr, address(bCOIN));
        assertTrue(pendingRaw > 0, "Creator fees should remain safely buffered inside FeeVault");

        // Attempting claim while blocked reverts with AddressBlocked(creator)
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, creator));
        feeVault.claimFees(tokenAddr, address(bCOIN));

        // Unblocking restores claiming
        bCOIN.setBlocked(creator, false);
        vm.prank(creator);
        uint256 claimed = feeVault.claimFees(tokenAddr, address(bCOIN));
        assertEq(claimed, pendingRaw);
    }

    function test_B20Policy_BlockedDeadAddressDoesNotBrickGraduationOrInstantLaunch() public {
        // Block 0x...dEaD burn address under B20 policy
        bCOIN.setBlocked(DEAD, true);

        // 1. Curve redirect to 0x...dEaD holds fees until unblocked
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Dead Policy Curve",
                symbol: "DPC",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );

        vm.prank(creator);
        feeVault.redirectFeeRecipient(tokenAddr, DEAD);

        // Buying through graduation succeeds even with 0x...dEaD blocked (rounding dust stays safely in immutable curve)
        vm.prank(trader);
        router.swapB20ForTokens(curveAddr, address(bCOIN), 60 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(BulldotBondingCurve(curveAddr).isGraduated(), "Graduation must still succeed when 0xDead is blocked");

        // Claiming fees to blocked 0x...dEaD reverts cleanly, preserving balance in FeeVault
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, DEAD));
        feeVault.claimFees(tokenAddr, address(bCOIN));

        // 2. Instant pool launch also succeeds when 0x...dEaD is blocked
        vm.prank(creator);
        (address instantToken, PoolId pid) = factory.createInstantPool(
            IBulldotFactory.InstantPoolParams({
                name: "Dead Policy Instant",
                symbol: "DPI",
                b20Stock: address(bCOIN),
                b20Amount: 10 * 1e18,
                feeRecipient: DEAD,
                creatorFeeBps: 100
            })
        );
        assertTrue(instantToken != address(0));
        assertTrue(PoolId.unwrap(pid) != bytes32(0));
    }

    function test_B20Policy_BlockedLPLockContractBlocksInboundB20() public {
        vm.prank(creator);
        (, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Lock Policy Token",
                symbol: "LPT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );

        // Blocking the curve/LP lock contract stops inbound B20 transfers into the contract
        bCOIN.setBlocked(curveAddr, true);
        vm.prank(trader);
        bCOIN.approve(curveAddr, type(uint256).max);
        vm.prank(trader);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, curveAddr));
        BulldotBondingCurve(curveAddr).buy(5 * 1e18, 0, trader);

        // Blocking the factory (LP lock holder for instant launch) stops instant pool deposit
        bCOIN.setBlocked(address(factory), true);
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(MockB20Stock.AddressBlocked.selector, address(factory)));
        factory.createInstantPool(
            IBulldotFactory.InstantPoolParams({
                name: "Blocked Factory Instant",
                symbol: "BFI",
                b20Stock: address(bCOIN),
                b20Amount: 5 * 1e18,
                feeRecipient: creator,
                creatorFeeBps: 0
            })
        );
    }

    // =========================================================================
    // 2. MULTIPLIER REALISM (DIVIDENDS + SPLITS: MID-CURVE, AT GRAD, POST-V4)
    // =========================================================================

    function test_MultiplierRealism_MidCurveDividendAndLargeSplit() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Split Proof Token",
                symbol: "SPT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        BulldotBondingCurve curve = BulldotBondingCurve(curveAddr);

        // Buy 20 bCOIN at 1.0x multiplier (20 canonical shares net of ~1% fee)
        vm.prank(trader);
        uint256 tokens1 = router.swapB20ForTokens(curveAddr, address(bCOIN), 20 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(tokens1 > 0);

        // Apply three realistic dividend multiplier increases mid-curve (+200 bps each -> ~1.0612x)
        bCOIN.applyDividendAdjustment(200);
        bCOIN.applyDividendAdjustment(200);
        bCOIN.applyDividendAdjustment(200);

        // Apply massive 5x forward stock split mid-curve (multiplier -> ~5.306x)!
        // Old token-denominated curves would overflow 800M tokens here and revert with InsufficientReserve.
        bCOIN.simulateStockSplit(5 * 1e18);

        // Second trader buys 100 raw split bCOIN (= 20 canonical shares) cleanly without InsufficientReserve
        vm.prank(trader);
        uint256 tokens2 = router.swapB20ForTokens(curveAddr, address(bCOIN), 100 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(tokens2 > 0, "Post-split curve buy must succeed");
        assertTrue(tokens1 + tokens2 < curve.TOTAL_CURVE_TOKENS(), "Tokens sold must never exceed curve cap");
        assertFalse(curve.isGraduated(), "~39.6 shares < 50 target shares");

        // Verify selling half back remains strictly solvent
        vm.startPrank(trader);
        BulldotToken(tokenAddr).approve(address(router), type(uint256).max);
        uint256 soldB20 = router.swapTokensForB20(curveAddr, address(bCOIN), tokens2 / 2, 0, trader, block.timestamp + 60);
        vm.stopPrank();
        assertTrue(soldB20 > 0);
    }

    function test_MultiplierRealism_ChangeAtGraduationAndPostV4Pool() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Grad Split Token",
                symbol: "GST",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );

        // Buy 45 bCOIN (= ~44.5 shares at 1.0x)
        vm.prank(trader);
        router.swapB20ForTokens(curveAddr, address(bCOIN), 45 * 1e18, 0, trader, block.timestamp + 60);

        // 2x stock split + 500 bps dividend right AT graduation (multiplier = 2.10x)!
        // Only ~5.5 remaining shares -> ~11.6 raw bCOIN net (~11.8 gross) needed to graduate
        bCOIN.simulateStockSplit(2 * 1e18);
        bCOIN.applyDividendAdjustment(500);

        // At 2.10x multiplier, ~28.81 remaining canonical shares = ~61.2 raw bCOIN gross
        uint256 balBefore = bCOIN.balanceOf(trader);
        vm.prank(trader);
        router.swapB20ForTokens(curveAddr, address(bCOIN), 75 * 1e18, 0, trader, block.timestamp + 60);
        uint256 balAfter = bCOIN.balanceOf(trader);

        assertTrue(BulldotBondingCurve(curveAddr).isGraduated(), "Curve should graduate cleanly at updated multiplier");
        assertTrue(balBefore - balAfter < 63 * 1e18, "Excess over-subscription at 2.1x multiplier must be refunded");

        // Post-graduation Uniswap v4 pool: apply ANOTHER multiplier jump (3x) and verify bidirectional v4 swaps succeed
        bCOIN.simulateStockSplit(3 * 1e18);

        vm.prank(trader);
        uint256 v4OutTokens = router.swapB20ForTokens(tokenAddr, address(bCOIN), 5 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(v4OutTokens > 0, "Post-graduation v4 buy works across multiplier change");

        vm.startPrank(trader);
        BulldotToken(tokenAddr).approve(address(router), type(uint256).max);
        uint256 v4OutStock = router.swapTokensForB20(tokenAddr, address(bCOIN), v4OutTokens / 2, 0, trader, block.timestamp + 60);
        vm.stopPrank();
        assertTrue(v4OutStock > 0, "Post-graduation v4 sell works across multiplier change");
    }

    function test_MultiplierRealism_ReverseSplitAutoGraduatesSafely() public {
        vm.prank(creator);
        (, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Reverse Split Token",
                symbol: "RST",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 0,
                maxWalletBps: 0
            })
        );

        // Deposit 30 bCOIN at 1.0x multiplier (30 shares < 50 target)
        vm.prank(trader);
        router.swapB20ForTokens(curveAddr, address(bCOIN), 30 * 1e18, 0, trader, block.timestamp + 60);
        assertFalse(BulldotBondingCurve(curveAddr).isGraduated());

        // 2:1 reverse split (multiplier drops 1.0x -> 0.5x): 30 raw tokens now represent 60 canonical shares (>= 50 target!)
        bCOIN.simulateStockSplit(0.5 * 1e18);

        uint256 beforeBal = bCOIN.balanceOf(trader);
        vm.prank(trader);
        uint256 out = router.swapB20ForTokens(curveAddr, address(bCOIN), 2 * 1e18, 0, trader, block.timestamp + 60);
        uint256 afterBal = bCOIN.balanceOf(trader);

        assertEq(out, 0);
        assertEq(afterBal, beforeBal, "Buyer deposit must be 100% refunded when reverse split triggers graduation");
        assertTrue(BulldotBondingCurve(curveAddr).isGraduated(), "Curve should auto-graduate safely");
    }

    // =========================================================================
    // 3. CHAINLINK AGGREGATOR MOCK FEED & TOTAL RETURN / MARKET STATUS
    // =========================================================================

    function test_EquityPriceFeed_TotalReturnAndMarketClosed() public {
        assertEq(coinFeed.decimals(), 8);
        assertEq(coinFeed.description(), "COIN / USD");
        (, int256 answer, , uint256 updatedAt, ) = coinFeed.latestRoundData();
        assertEq(answer, 250 * 1e8);
        assertTrue(updatedAt > 0);
        assertTrue(coinFeed.isMarketOpen());

        // Update spot to $252.00 and dividend-reinvested total return to $258.50 while NYSE closes
        coinFeed.setPrice(252 * 1e8, 258.5 * 1e8);
        coinFeed.setMarketOpen(false);

        (, int256 latestSpot, , , ) = coinFeed.latestRoundData();
        assertEq(latestSpot, 252 * 1e8);
        assertEq(coinFeed.totalReturnAnswer(), 258.5 * 1e8);
        assertFalse(coinFeed.isMarketOpen());
    }

    // =========================================================================
    // 4. ITEMIZED FEE QUOTE & COMMUNITY STOCK TREASURY DASHBOARD
    // =========================================================================

    function test_FeeTransparency_DetailedQuoteBreakdown() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "Fee Quote Token",
                symbol: "FQT",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 150, // 1.50%
                maxWalletBps: 0
            })
        );

        // Curve direct B20 quote
        BulldotRouter.FeeQuoteBreakdown memory qDirect = router.getDetailedQuote(
            curveAddr,
            address(bCOIN),
            10 * 1e18,
            false,
            false
        );
        assertEq(qDirect.creatorFeeB20, 0.15 * 1e18, "Creator fee = 1.50%");
        assertEq(qDirect.protocolFeeB20, 0.01 * 1e18, "Protocol fee = 0.10%");
        assertEq(qDirect.poolFeeB20, 0);
        assertEq(qDirect.ethHopFeeB20, 0);
        assertEq(qDirect.totalFeeB20, qDirect.creatorFeeB20 + qDirect.protocolFeeB20);

        // Curve 2-hop ETH quote includes ETH->Stock v4 hop fee
        BulldotRouter.FeeQuoteBreakdown memory qEth = router.getDetailedQuote(
            tokenAddr,
            address(bCOIN),
            1 ether,
            false,
            true
        );
        assertTrue(qEth.ethHopFeeB20 > 0, "ETH hop fee disclosed");
        assertTrue(qEth.creatorFeeB20 > 0, "Creator fee disclosed");
        assertTrue(qEth.protocolFeeB20 > 0, "Protocol fee disclosed");
        assertEq(
            qEth.totalFeeB20,
            qEth.creatorFeeB20 + qEth.protocolFeeB20 + qEth.poolFeeB20 + qEth.ethHopFeeB20
        );

        // Execute real ETH trade and confirm received tokens match itemized quote closely
        vm.prank(trader);
        uint256 actualTokensOut = router.swapEthForTokens{value: 1 ether}(
            tokenAddr,
            address(bCOIN),
            0,
            trader,
            block.timestamp + 60
        );
        assertApproxEqRel(actualTokensOut, qEth.amountOut, 0.01e18);
    }

    function test_CommunityStockTreasury_SplitSettleAndContribute() public {
        vm.prank(creator);
        (address tokenAddr, address curveAddr) = factory.createBondingCurveWithTreasury(
            IBulldotFactory.BondingCurveParams({
                name: "Treasury Dao",
                symbol: "TDAO",
                b20Stock: address(bCOIN),
                feeRecipient: creator,
                creatorFeeBps: 200, // 2.00%
                maxWalletBps: 0
            }),
            treasuryAddr,
            5_000 // 50% of creator fees allocated to Stock Treasury
        );

        vm.prank(trader);
        router.swapB20ForTokens(curveAddr, address(bCOIN), 20 * 1e18, 0, trader, block.timestamp + 60);

        // Creator fee = 2% of 20 bCOIN = 0.40 bCOIN -> 0.20 bCOIN to creator, 0.20 bCOIN to Stock Treasury
        (
            address tAddr,
            uint16 tBps,
            uint256 feesRaw,
            uint256 feesShares,
            uint256 pendingTreasury,
            uint256 purchasedRaw,
            ,
            uint256 purchaseCount
        ) = feeVault.getCommunityTreasuryMetrics(tokenAddr, address(bCOIN));

        assertEq(tAddr, treasuryAddr);
        assertEq(tBps, 5_000);
        assertEq(feesRaw, 0.2 * 1e18);
        assertEq(feesShares, 0.2 * 1e18);
        assertEq(pendingTreasury, 0.2 * 1e18);
        assertEq(purchasedRaw, 0);
        assertEq(purchaseCount, 0);

        // Treasury settles pending allocation
        vm.prank(treasuryAddr);
        uint256 settled = feeVault.settleTreasuryAllocation(tokenAddr, address(bCOIN));
        assertEq(settled, 0.2 * 1e18);
        assertEq(bCOIN.balanceOf(treasuryAddr), 0.2 * 1e18);

        // Community member directly contributes +0.5 bCOIN to Stock Treasury ledger
        vm.prank(trader);
        feeVault.contributeToStockTreasury(tokenAddr, address(bCOIN), 0.5 * 1e18);

        (, , , , uint256 pendingAfter, uint256 purchasedAfter, , uint256 countAfter) = feeVault
            .getCommunityTreasuryMetrics(tokenAddr, address(bCOIN));
        assertEq(pendingAfter, 0);
        assertEq(purchasedAfter, 0.7 * 1e18);
        assertEq(countAfter, 2);
        assertEq(bCOIN.balanceOf(treasuryAddr), 0.7 * 1e18);
    }

    // =========================================================================
    // 5. PER-STOCK CONFIGURABLE VIRTUAL & GRADUATION THRESHOLDS
    // =========================================================================

    function test_PerStockThresholds_ScaledToSharePrice() public {
        vm.startPrank(owner);
        // Scale to ~$10,000 graduation threshold:
        // bNVDA @ $140/sh -> target ~71 shares (init 42, target 71)
        factory.setStockCurveConfig(address(bNVDA), 42 * 1e18, 71 * 1e18);
        // bTSLA @ $340/sh -> target ~29 shares (init 17, target 29)
        factory.setStockCurveConfig(address(bTSLA), 17 * 1e18, 29 * 1e18);

        // Guard rejects impossible threshold configs that would exhaust 800M token supply
        vm.expectRevert(BulldotFactory.InvalidCurveConfig.selector);
        factory.setStockCurveConfig(address(bCOIN), 10 * 1e18, 100 * 1e18);
        vm.stopPrank();

        vm.startPrank(creator);
        (, address nvdaCurve) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "NVDA Meme",
                symbol: "NVDM",
                b20Stock: address(bNVDA),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        (, address tslaCurve) = factory.createBondingCurve(
            IBulldotFactory.BondingCurveParams({
                name: "TSLA Meme",
                symbol: "TSLM",
                b20Stock: address(bTSLA),
                feeRecipient: creator,
                creatorFeeBps: 100,
                maxWalletBps: 0
            })
        );
        vm.stopPrank();

        assertEq(BulldotBondingCurve(nvdaCurve).initialVirtualShares(), 42 * 1e18);
        assertEq(BulldotBondingCurve(nvdaCurve).targetShares(), 71 * 1e18);
        assertEq(BulldotBondingCurve(tslaCurve).initialVirtualShares(), 17 * 1e18);
        assertEq(BulldotBondingCurve(tslaCurve).targetShares(), 29 * 1e18);

        // TSLA graduates with ~30 raw shares deposited, while NVDA stays in-curve until 71 shares
        vm.prank(trader);
        router.swapB20ForTokens(tslaCurve, address(bTSLA), 35 * 1e18, 0, trader, block.timestamp + 60);
        assertTrue(BulldotBondingCurve(tslaCurve).isGraduated());

        vm.prank(trader);
        router.swapB20ForTokens(nvdaCurve, address(bNVDA), 35 * 1e18, 0, trader, block.timestamp + 60);
        assertFalse(BulldotBondingCurve(nvdaCurve).isGraduated());
    }
}
