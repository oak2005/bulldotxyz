// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {BulldotFactory} from "../src/BulldotFactory.sol";
import {BulldotCurveDeployer} from "../src/BulldotCurveDeployer.sol";
import {BulldotBondingCurve} from "../src/BulldotBondingCurve.sol";
import {BulldotToken} from "../src/BulldotToken.sol";
import {BulldotFeeVault} from "../src/BulldotFeeVault.sol";
import {BulldotRouter} from "../src/BulldotRouter.sol";
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockEquityPriceFeed} from "../src/mocks/MockEquityPriceFeed.sol";
import {IBulldotFactory} from "../src/interfaces/IBulldotFactory.sol";
import {IB20Stock} from "../src/interfaces/IB20Stock.sol";

contract PolicyRevertProbe {
    event PolicyRevertVerified(address indexed blockedAccount, bytes4 selector);

    function verifyBlockedTransfer(address b20Stock, address blockedAccount) external returns (bool reverted, bytes4 selector) {
        try IB20Stock(b20Stock).transfer(blockedAccount, 1) {
            return (false, bytes4(0));
        } catch (bytes memory errData) {
            if (errData.length >= 4) {
                assembly {
                    selector := mload(add(errData, 32))
                }
            }
            emit PolicyRevertVerified(blockedAccount, selector);
            return (true, selector);
        }
    }
}

/**
 * @title DemoFlowScript
 * @notice Automated Base Sepolia end-to-end demo covering all upgrade guarantees:
 *         1) Launch curve with disclosed Community Stock Treasury fee split & stock-scaled threshold
 *         2) Buy with ETH via real Base Sepolia Uniswap v4 PoolManager -> bCOIN -> Bonding Curve
 *         3) Multiplier change (dividend adjustment + stock split) mid-curve without reserve exhaustion
 *         4) Blocked-address compliance policy check (`AddressBlocked` revert proof + recovery)
 *         5) Graduate bonding curve permanently into real Base Sepolia Uniswap v4 PoolManager & execute v4 swap
 *         6) Settle & print full itemized Fee & Community Stock Treasury report
 */
contract DemoFlowScript is Script {
    using stdJson for string;

    function run() external {
        uint256 chainId = block.chainid;
        require(chainId == 84532, "RUN_ON_BASE_SEPOLIA_OR_FORK");

        string memory root = vm.projectRoot();
        string memory json = vm.readFile(string.concat(root, "/config/84532.json"));
        address poolManager = json.readAddress(".uniswapV4.poolManager");
        address positionManager = json.readAddress(".uniswapV4.positionManager");
        address protocolTreasury = json.readAddress(".protocolFeeRecipient");

        uint256 pk = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        if (pk != 0) vm.startBroadcast(pk);
        else vm.startBroadcast();

        // Setup fresh V3 suite against live Base Sepolia PoolManager
        MockB20Stock bCOIN = new MockB20Stock("Coinbase Tokenized Stock (Demo)", "bCOIN");
        MockEquityPriceFeed coinFeed = new MockEquityPriceFeed("COIN / USD", 250 * 1e8, true);

        address[] memory stocks = new address[](1);
        stocks[0] = address(bCOIN);

        BulldotFeeVault feeVault = new BulldotFeeVault();
        BulldotCurveDeployer deployer = new BulldotCurveDeployer();
        BulldotFactory factory = new BulldotFactory(
            poolManager,
            positionManager,
            protocolTreasury,
            address(feeVault),
            address(0),
            address(deployer),
            stocks
        );
        feeVault.setFactory(address(factory));

        // Low Sepolia demo threshold: 6 virtual / 10 target canonical shares so full cycle fits small testnet ETH
        factory.setStockCurveConfig(address(bCOIN), 6 * 1e18, 10 * 1e18);

        BulldotRouter router = new BulldotRouter(address(factory), poolManager);
        address actor = router.owner();
        address stockTreasury = address(0x0000000000000000000000000000000000007EA5);
        address blockedWallet = address(0x000000000000000000000000000000000000B10C);

        // Seed deep ETH / bCOIN pool inside live Base Sepolia Uniswap v4 PoolManager (1 ETH = 200 demo bCOIN)
        router.setEthPoolConfig(address(bCOIN), 500, 10);
        bCOIN.mint(actor, 5_000 * 1e18);
        bCOIN.approve(address(router), type(uint256).max);
        router.seedEthStockPool{value: 0.005 ether}(address(bCOIN), 100 * 1e18);

        console2.log("=== BULLDOTXYZ BASE SEPOLIA END-TO-END DEMO ===");
        console2.log("Actor:", actor);
        console2.log("PoolManager:", poolManager);

        // 1. LAUNCH (with 40% of creator fee redirected to Community Stock Treasury)
        (address memeToken, address curveAddr) = factory.createBondingCurveWithTreasury(
            IBulldotFactory.BondingCurveParams({
                name: "Sepolia Demo Bull",
                symbol: "SDBULL",
                b20Stock: address(bCOIN),
                feeRecipient: actor,
                creatorFeeBps: 150, // 1.50%
                maxWalletBps: 0
            }),
            stockTreasury,
            4_000 // 40% -> Stock Treasury
        );
        console2.log("[1/6] Launched Token / Curve:", memeToken, curveAddr);
        console2.log("      Per-stock Target Shares:", BulldotBondingCurve(curveAddr).targetShares());

        // 2. PRE-TRADE DETAILED FEE QUOTE + BUY WITH ETH
        BulldotRouter.FeeQuoteBreakdown memory ethQuote = router.getDetailedQuote(
            curveAddr,
            address(bCOIN),
            0.0002 ether,
            false,
            true
        );
        console2.log("[2/6] Pre-trade ETH Quote out (tokens):", ethQuote.amountOut);
        console2.log("      Creator / Protocol / ETH-Hop Fee (bCOIN):", ethQuote.creatorFeeB20, ethQuote.protocolFeeB20, ethQuote.ethHopFeeB20);

        uint256 tokensBought = router.swapEthForTokens{value: 0.0002 ether}(
            curveAddr,
            address(bCOIN),
            0,
            actor,
            block.timestamp + 300
        );
        console2.log("      Executed ETH -> bCOIN -> Token swap! Tokens received:", tokensBought);

        // 3. MULTIPLIER CHANGE MID-CURVE (STOCK SPLIT + DIVIDEND ADJUSTMENT)
        bCOIN.simulateStockSplit(2 * 1e18); // 2x forward split -> 2.00x
        bCOIN.applyDividendAdjustment(200); // +2.0% dividend -> 2.04x multiplier
        coinFeed.setPrice(250 * 1e8, 255 * 1e8);
        uint256 liveMult = bCOIN.multiplier();
        console2.log("[3/6] Multiplier updated mid-curve (2x split + dividend):", liveMult);

        // Buy more post-split without hitting InsufficientReserve
        uint256 postSplitOut = router.swapB20ForTokens(
            curveAddr,
            address(bCOIN),
            8 * 1e18,
            0,
            actor,
            block.timestamp + 300
        );
        console2.log("      Post-split curve buy succeeded! Tokens received:", postSplitOut);

        // 4. BLOCKED-ADDRESS COMPLIANCE REVERT PROOF (via on-chain PolicyRevertProbe)
        PolicyRevertProbe probe = new PolicyRevertProbe();
        bCOIN.mint(address(probe), 1e16);
        bCOIN.setBlocked(blockedWallet, true);
        require(!bCOIN.isAuthorized(blockedWallet), "Blocked policy flag failed");
        (bool reverted, bytes4 errSelector) = probe.verifyBlockedTransfer(address(bCOIN), blockedWallet);
        require(reverted && errSelector == MockB20Stock.AddressBlocked.selector, "Expected AddressBlocked revert");
        console2.log("[4/6] Blocked address policy revert verified cleanly! reverted =", reverted);

        // 5. GRADUATE CURVE PERMANENTLY INTO LIVE UNISWAP V4 & TEST V4 SWAP
        router.swapB20ForTokens(curveAddr, address(bCOIN), 30 * 1e18, 0, actor, block.timestamp + 300);
        require(BulldotBondingCurve(curveAddr).isGraduated(), "Graduation did not complete");

        uint256 v4PostGradOut = router.swapB20ForTokens(
            memeToken,
            address(bCOIN),
            2 * 1e18,
            0,
            actor,
            block.timestamp + 300
        );
        console2.log("[5/6] Graduated to Base Sepolia Uniswap v4! Post-grad v4 buy tokens:", v4PostGradOut);

        // 6. FEE & COMMUNITY STOCK TREASURY REPORT
        uint256 settledTreasury = feeVault.settleTreasuryAllocation(memeToken, address(bCOIN));
        (
            uint256 rawRecv,
            uint256 sharesRecv,
            uint256 rawClaimed,
            uint256 pendingCreatorRaw,

        ) = feeVault.getFeeMetrics(memeToken, address(bCOIN));
        (
            ,
            uint16 splitBps,
            uint256 tFeesRaw,
            ,
            uint256 tPendingRaw,
            uint256 tPurchasedRaw,
            ,
            uint256 tCount
        ) = feeVault.getCommunityTreasuryMetrics(memeToken, address(bCOIN));

        console2.log("[6/6] === FEE & COMMUNITY TREASURY REPORT ===");
        console2.log("      Total FeeVault Raw / Shares:", rawRecv, sharesRecv);
        console2.log("      Creator Pending / Claimed Raw:", pendingCreatorRaw, rawClaimed);
        console2.log("      Treasury Share Bps / Settled Raw:", splitBps, settledTreasury);
        console2.log("      Treasury Allocated / Pending / Purchased / TxCount:", tFeesRaw, tPendingRaw);
        console2.log("      Treasury Total Delivered / Settlement Count:", tPurchasedRaw, tCount);
        console2.log("      Protocol Fee Hard Cap (<= 10 bps):", BulldotBondingCurve(curveAddr).protocolFeeBps());

        vm.stopBroadcast();
    }
}
