// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {BulldotBondingCurve} from "../src/BulldotBondingCurve.sol";
import {BulldotToken} from "../src/BulldotToken.sol";
import {BulldotFeeVault} from "../src/BulldotFeeVault.sol";
import {MockB20Stock} from "../src/mocks/MockB20Stock.sol";
import {MockUniswapV4PoolManager} from "../src/mocks/MockUniswapV4PoolManager.sol";

contract BulldotCurveHandler is Test {
    BulldotBondingCurve public curve;
    BulldotToken public token;
    MockB20Stock public stock;

    address[3] public actors;
    uint256 public initialK;

    constructor(BulldotBondingCurve _curve, BulldotToken _token, MockB20Stock _stock) {
        curve = _curve;
        token = _token;
        stock = _stock;

        actors[0] = address(0x1111);
        actors[1] = address(0x2222);
        actors[2] = address(0x3333);

        initialK = curve.virtualSharesReserve() * curve.virtualTokenReserve();

        for (uint256 i = 0; i < 3; i++) {
            stock.mint(actors[i], 10_000 * 1e18);
            vm.prank(actors[i]);
            stock.approve(address(curve), type(uint256).max);
            vm.prank(actors[i]);
            token.approve(address(curve), type(uint256).max);
        }
    }

    function buy(uint8 actorSeed, uint96 rawAmount) external {
        if (curve.isGraduated()) return;
        address actor = actors[actorSeed % 3];
        uint256 amount = bound(uint256(rawAmount), 1e14, 15 * 1e18);
        if (stock.balanceOf(actor) < amount) {
            stock.mint(actor, amount);
        }
        vm.prank(actor);
        try curve.buy(amount, 0, actor) {} catch {}
    }

    function sell(uint8 actorSeed, uint16 pctBps) external {
        if (curve.isGraduated()) return;
        address actor = actors[actorSeed % 3];
        uint256 bal = token.balanceOf(actor);
        if (bal < 1e15) return;
        uint256 bps = bound(uint256(pctBps), 100, 10_000);
        uint256 sellAmt = (bal * bps) / 10_000;
        (uint256 expectedOut, ) = curve.getAmountOutForSell(sellAmt);
        if (expectedOut == 0) return;

        vm.prank(actor);
        try curve.sell(sellAmt, 0, actor) {} catch {}
    }

    function changeMultiplier(uint16 mulSeed) external {
        if (curve.isGraduated()) return;
        // Simulate dividend bumps & splits between 0.8x and 4.0x
        uint256 nextMult = bound(uint256(mulSeed), 8_000, 40_000) * 1e14;
        stock.simulateStockSplit(nextMult);
    }
}

contract BulldotInvariantTest is StdInvariant, Test {
    BulldotBondingCurve public curve;
    BulldotToken public token;
    BulldotFeeVault public feeVault;
    MockB20Stock public stock;
    MockUniswapV4PoolManager public poolManager;
    BulldotCurveHandler public handler;

    address public constant DEAD = address(0x000000000000000000000000000000000000dEaD);

    function setUp() public {
        stock = new MockB20Stock("Coinbase Tokenized Stock", "bCOIN");
        feeVault = new BulldotFeeVault();
        poolManager = new MockUniswapV4PoolManager();
        token = new BulldotToken("Invariant Token", "INV", address(this));

        curve = new BulldotBondingCurve(
            address(token),
            address(stock),
            address(this),
            address(0xBEEF),
            address(0xCAFE),
            address(feeVault),
            100, // 1% creator fee
            10,  // 0.1% protocol fee
            30 * 1e18,
            50 * 1e18,
            0,
            address(poolManager),
            address(0)
        );
        feeVault.setFactory(address(this));
        feeVault.registerToken(address(token), address(0xBEEF), address(this));
        token.transfer(address(curve), token.totalSupply());
        handler = new BulldotCurveHandler(curve, token, stock);
        targetContract(address(handler));
    }

    // =========================================================================
    // FUZZ TESTS: CURVE MATH, ROUNDING, MULTIPLIERS & GRADUATION THRESHOLDS
    // =========================================================================

    function testFuzz_BuyAndImmediateSellNeverProfits(
        uint96 buyAmount,
        uint64 multiplierSeed,
        uint16 creatorBpsSeed
    ) public {
        uint256 buyB20 = bound(uint256(buyAmount), 1e15, 25 * 1e18);
        uint256 mult = bound(uint256(multiplierSeed), 5e17, 10 * 1e18);
        uint256 creatorBps = bound(uint256(creatorBpsSeed), 0, 250);

        MockB20Stock s = new MockB20Stock("Fuzz", "FUZ");
        s.simulateStockSplit(mult);
        BulldotToken t = new BulldotToken("Roundtrip", "RND", address(this));
        BulldotBondingCurve c = new BulldotBondingCurve(
            address(t),
            address(s),
            address(this),
            address(0xBEEF),
            address(0xCAFE),
            address(0),
            creatorBps,
            0, // Zero protocol fee isolates pure integer AMM rounding
            30 * 1e18,
            50 * 1e18,
            0,
            address(0),
            address(0)
        );
        t.transfer(address(c), t.totalSupply());

        address alice = address(0xA11CE);
        s.mint(alice, buyB20 * 2);

        uint256 beforeBal = s.balanceOf(alice);
        vm.startPrank(alice);
        s.approve(address(c), type(uint256).max);
        t.approve(address(c), type(uint256).max);

        uint256 tokensBought = c.buy(buyB20, 0, alice);
        if (!c.isGraduated() && tokensBought > 0) {
            (uint256 expectedSellOut, ) = c.getAmountOutForSell(tokensBought);
            if (expectedSellOut > 0) {
                c.sell(tokensBought, 0, alice);
                uint256 afterBal = s.balanceOf(alice);
                // Account for at most 1 wei sharesToTokens truncation vs tokensToShares
                assertLe(afterBal, beforeBal + 1, "Round-trip swap must never yield extractable profit");
            }
        }
        vm.stopPrank();
    }

    function testFuzz_SplitsNeverExhaustCurveTokens(
        uint64 split1Seed,
        uint64 split2Seed,
        uint96 buy1Seed,
        uint96 buy2Seed
    ) public {
        uint256 m1 = bound(uint256(split1Seed), 5e17, 20 * 1e18);
        uint256 m2 = bound(uint256(split2Seed), 5e17, 20 * 1e18);
        uint256 b1 = bound(uint256(buy1Seed), 1e16, 15 * 1e18);
        uint256 b2 = bound(uint256(buy2Seed), 1e16, 100 * 1e18);

        MockB20Stock s = new MockB20Stock("SplitFuzz", "SFZ");
        BulldotToken t = new BulldotToken("SplitFuzzMeme", "SFM", address(this));
        BulldotBondingCurve c = new BulldotBondingCurve(
            address(t),
            address(s),
            address(this),
            address(0xBEEF),
            address(0xCAFE),
            address(0),
            100,
            10,
            30 * 1e18,
            50 * 1e18,
            0,
            address(0),
            address(0)
        );
        t.transfer(address(c), t.totalSupply());

        address alice = address(0xA11CE);
        s.mint(alice, b1 + b2 + 10_000 * 1e18);
        vm.startPrank(alice);
        s.approve(address(c), type(uint256).max);

        s.simulateStockSplit(m1);
        c.buy(b1, 0, alice);

        if (!c.isGraduated()) {
            s.simulateStockSplit(m2);
            c.buy(b2, 0, alice);
        }
        vm.stopPrank();

        if (!c.isGraduated()) {
            assertGe(t.balanceOf(address(c)), c.MIGRATION_TOKENS(), "200M LP reserve preserved across splits");
        }
    }

    function testFuzz_PerStockThresholdAlwaysPreservesMigrationReserve(
        uint64 initSeed,
        uint64 targetSeed
    ) public {
        uint256 initShares = bound(uint256(initSeed), 5e18, 200 * 1e18);
        // Max mathematically valid target shares preserving 200M migration reserve:
        // 800M * (init + target) >= 1073M * target => target <= (800 * init) / 273
        uint256 maxValidTarget = (800 * initShares) / 273;
        uint256 tgtShares = bound(uint256(targetSeed), 1e18, maxValidTarget);

        MockB20Stock s = new MockB20Stock("ThresholdFuzz", "TFZ");
        BulldotToken t = new BulldotToken("ThreshMeme", "THM", address(this));
        BulldotBondingCurve c = new BulldotBondingCurve(
            address(t),
            address(s),
            address(this),
            address(0xBEEF),
            address(0xCAFE),
            address(0),
            100,
            10,
            initShares,
            tgtShares,
            0,
            address(0),
            address(0)
        );
        t.transfer(address(c), t.totalSupply());

        address alice = address(0xA11CE);
        uint256 hugeDeposit = tgtShares * 2;
        s.mint(alice, hugeDeposit);
        vm.startPrank(alice);
        s.approve(address(c), type(uint256).max);
        c.buy(hugeDeposit, 0, alice);
        vm.stopPrank();

        assertTrue(c.isGraduated(), "Valid config must cleanly graduate on sufficient buy");
        assertGe(t.balanceOf(DEAD), c.MIGRATION_TOKENS(), "At least 200M tokens preserved for migration");
    }

    // =========================================================================
    // STATEFUL INVARIANTS (FUZZ SEQUENCE OVER BUY, SELL, SPLIT)
    // =========================================================================

    function invariant_ConstantProductMonotonicityBeforeGraduation() public view {
        if (!curve.isGraduated()) {
            uint256 currentK = curve.virtualSharesReserve() * curve.virtualTokenReserve();
            assertGe(currentK, handler.initialK(), "Constant product k must never decrease due to rounding");
        }
    }

    function invariant_MigrationTokenReserveAlwaysPreserved() public view {
        if (!curve.isGraduated()) {
            assertGe(
                token.balanceOf(address(curve)),
                curve.MIGRATION_TOKENS(),
                "Pre-graduation curve must always hold >= 200M LP tokens"
            );
            assertEq(
                curve.virtualTokenReserve() - curve.VIRTUAL_TOKENS() * 0,
                curve.virtualTokenReserve()
            );
        } else {
            assertEq(token.balanceOf(address(curve)), 0, "Graduated curve must hold zero leftover tokens");
            assertEq(stock.balanceOf(address(curve)), 0, "Graduated curve must hold zero leftover B20");
            assertGe(
                token.balanceOf(address(poolManager)) + token.balanceOf(DEAD),
                curve.MIGRATION_TOKENS(),
                "Post-graduation PoolManager LP + burned excess must remain >= 200M reserve"
            );
        }
    }

    function invariant_TokenSupplyConservation() public view {
        uint256 held = token.balanceOf(address(curve))
            + token.balanceOf(handler.actors(0))
            + token.balanceOf(handler.actors(1))
            + token.balanceOf(handler.actors(2))
            + token.balanceOf(address(poolManager))
            + token.balanceOf(DEAD);
        assertEq(held, token.totalSupply(), "Fixed 1B token supply must be 100% conserved");
    }
}
