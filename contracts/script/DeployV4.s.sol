// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {BulldotFactory} from "../src/BulldotFactory.sol";
import {BulldotCurveDeployer} from "../src/BulldotCurveDeployer.sol";
import {BulldotFeeVault} from "../src/BulldotFeeVault.sol";
import {BulldotRouter} from "../src/BulldotRouter.sol";
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockB20Registry} from "../src/mocks/MockB20Registry.sol";
import {MockEquityPriceFeed} from "../src/mocks/MockEquityPriceFeed.sol";

/**
 * @title DeployV4Script
 * @notice Deploys V4 protocol contracts onto Base Sepolia (Chain ID 84532):
 *         - Price-continuous graduation in `BulldotBondingCurve` (spot-matched Uniswap v4 LP seeding + surplus burn)
 *         - `BulldotFeeVault` as single source of truth for fee recipients (one-time `factoryLocked`, factory-gated registration)
 *         - Compliance-enabled `MockB20Stock` mocks + `MockEquityPriceFeed` + `MockB20Registry`
 *         - Per-stock USD-scaled curve thresholds + seeded 0.05% ETH/Stock Uniswap v4 pools
 */
contract DeployV4Script is Script {
    using stdJson for string;

    /**
     * @notice Executes V4 deployment, vault factory binding, threshold setup, and ETH/Stock v4 pool seeding.
     */
    function run() external {
        uint256 chainId = block.chainid;
        require(chainId == 84532, "BASE_SEPOLIA_ONLY");

        string memory root = vm.projectRoot();
        string memory json = vm.readFile(string.concat(root, "/config/84532.json"));
        address poolManager = json.readAddress(".uniswapV4.poolManager");
        address positionManager = json.readAddress(".uniswapV4.positionManager");
        address treasury = json.readAddress(".protocolFeeRecipient");

        uint256 pk = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        if (pk != 0) vm.startBroadcast(pk);
        else vm.startBroadcast();

        MockB20Stock bCOIN = new MockB20Stock("Coinbase Tokenized Stock (V4)", "bCOIN");
        MockB20Stock bNVDA = new MockB20Stock("NVIDIA Tokenized Stock (V4)", "bNVDA");
        MockB20Stock bAAPL = new MockB20Stock("Apple Tokenized Stock (V4)", "bAAPL");
        MockB20Stock bTSLA = new MockB20Stock("Tesla Tokenized Stock (V4)", "bTSLA");

        MockEquityPriceFeed coinFeed = new MockEquityPriceFeed("COIN / USD", 250 * 1e8, true);
        MockEquityPriceFeed nvdaFeed = new MockEquityPriceFeed("NVDA / USD", 140 * 1e8, true);
        MockEquityPriceFeed aaplFeed = new MockEquityPriceFeed("AAPL / USD", 230 * 1e8, true);
        MockEquityPriceFeed tslaFeed = new MockEquityPriceFeed("TSLA / USD", 340 * 1e8, true);

        MockB20Registry registry = new MockB20Registry();
        registry.registerStock(address(bCOIN), "COIN", "CUSIP19260Q107", address(coinFeed));
        registry.registerStock(address(bNVDA), "NVDA", "CUSIP67066G104", address(nvdaFeed));
        registry.registerStock(address(bAAPL), "AAPL", "CUSIP037833100", address(aaplFeed));
        registry.registerStock(address(bTSLA), "TSLA", "CUSIP88160R101", address(tslaFeed));

        address[] memory stocks = new address[](4);
        stocks[0] = address(bCOIN);
        stocks[1] = address(bNVDA);
        stocks[2] = address(bAAPL);
        stocks[3] = address(bTSLA);

        BulldotFeeVault feeVault = new BulldotFeeVault();
        BulldotCurveDeployer deployer = new BulldotCurveDeployer();
        BulldotFactory factory = new BulldotFactory(
            poolManager,
            positionManager,
            treasury,
            address(feeVault),
            address(registry),
            address(deployer),
            stocks
        );
        // Permanently bind Factory -> FeeVault (one-time setter sets factoryLocked = true)
        feeVault.setFactory(address(factory));
        require(feeVault.factoryLocked(), "FEE_VAULT_NOT_LOCKED");

        BulldotRouter router = new BulldotRouter(address(factory), poolManager);

        // Configure per-stock thresholds scaled to USD share price (~$10,000 graduation cap):
        // bCOIN @ $250/sh -> 40 shares target (24 initial virtual)
        // bNVDA @ $140/sh -> 71 shares target (42 initial virtual)
        // bAAPL @ $230/sh -> 43 shares target (26 initial virtual)
        // bTSLA @ $340/sh -> 29 shares target (17 initial virtual)
        factory.setStockCurveConfig(address(bCOIN), 24 * 1e18, 40 * 1e18);
        factory.setStockCurveConfig(address(bNVDA), 42 * 1e18, 71 * 1e18);
        factory.setStockCurveConfig(address(bAAPL), 26 * 1e18, 43 * 1e18);
        factory.setStockCurveConfig(address(bTSLA), 17 * 1e18, 29 * 1e18);

        address broadcaster = router.owner();
        uint256[4] memory seedAmounts = [
            uint256(3000000000000000), // 0.003 bCOIN (~$0.75)
            uint256(5357142857142857), // 0.00535 bNVDA (~$0.75)
            uint256(3260869565217391), // 0.00326 bAAPL (~$0.75)
            uint256(2205882352941176)  // 0.00221 bTSLA (~$0.75)
        ];
        for (uint256 i = 0; i < 4; i++) {
            router.setEthPoolConfig(stocks[i], 500, 10);
            MockB20Stock(stocks[i]).mint(broadcaster, seedAmounts[i]);
            MockB20Stock(stocks[i]).approve(address(router), seedAmounts[i]);
            router.seedEthStockPool{value: 0.00025 ether}(stocks[i], seedAmounts[i]);
        }

        vm.stopBroadcast();

        console2.log("=== DEPLOY V4 SUMMARY (BASE SEPOLIA) ===");
        console2.log("BlockNumber:", block.number);
        console2.log("Factory:", address(factory));
        console2.log("CurveDeployer:", address(deployer));
        console2.log("FeeVault:", address(feeVault));
        console2.log("FeeVault FactoryLocked:", feeVault.factoryLocked());
        console2.log("Router:", address(router));
        console2.log("Registry:", address(registry));
        console2.log("bCOIN / COINFeed:", address(bCOIN), address(coinFeed));
        console2.log("bNVDA / NVDAFeed:", address(bNVDA), address(nvdaFeed));
        console2.log("bAAPL / AAPLFeed:", address(bAAPL), address(aaplFeed));
        console2.log("bTSLA / TSLAFeed:", address(bTSLA), address(tslaFeed));
    }
}
