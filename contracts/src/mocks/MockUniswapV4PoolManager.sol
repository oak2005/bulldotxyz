// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {
    PoolKey,
    PoolId,
    PoolIdLibrary,
    PoolStateLibrary,
    IPoolManager,
    IUnlockCallback
} from "../interfaces/IUniswapV4Minimal.sol";
import {IB20Stock} from "../interfaces/IB20Stock.sol";
import {BulldotV4Math} from "../libraries/BulldotV4Math.sol";

/**
 * @notice SECURITY NOTES:
 * - Standalone mock of Uniswap v4 PoolManager for unit testing on local anvil.
 * - Simulates pool initialization, liquidity seeding, constant-product swaps, ETH settle/take, and extsload slots.
 */
contract MockUniswapV4PoolManager is IPoolManager {
    using PoolIdLibrary for PoolKey;

    bytes32 internal constant POOLS_SLOT = bytes32(uint256(6));

    mapping(bytes32 => bool) public initializedPools;
    mapping(bytes32 => uint160) public poolSqrtPriceX96;
    mapping(bytes32 => uint128) public poolLiquidity;
    mapping(bytes32 => uint256) public poolReserve0;
    mapping(bytes32 => uint256) public poolReserve1;

    // Reverse lookup from derived storage slot -> value for extsload simulation
    mapping(bytes32 => bytes32) internal _slots;

    event PoolInitialized(
        bytes32 indexed poolId, address currency0, address currency1, uint24 fee, uint160 sqrtPriceX96
    );
    event LiquidityModified(bytes32 indexed poolId, int24 tickLower, int24 tickUpper, int256 liquidityDelta);

    receive() external payable {}

    function _updateExtsloadSlots(bytes32 id, uint160 sqrtPriceX96, uint128 liq) internal {
        bytes32 stateSlot = keccak256(abi.encodePacked(id, POOLS_SLOT));
        _slots[stateSlot] = bytes32(uint256(sqrtPriceX96));
        _slots[bytes32(uint256(stateSlot) + 3)] = bytes32(uint256(liq));
    }

    function initialize(PoolKey memory key, uint160 sqrtPriceX96) external override returns (int24 tick) {
        bytes32 id = PoolId.unwrap(key.toId());
        require(!initializedPools[id], "ALREADY_INITIALIZED");
        require(key.currency0 < key.currency1, "CURRENCY_NOT_SORTED");
        require(sqrtPriceX96 > 0, "INVALID_SQRT_PRICE");

        initializedPools[id] = true;
        poolSqrtPriceX96[id] = sqrtPriceX96;
        _updateExtsloadSlots(id, sqrtPriceX96, 0);

        emit PoolInitialized(id, key.currency0, key.currency1, key.fee, sqrtPriceX96);
        return 0;
    }

    function unlock(bytes calldata data) external override returns (bytes memory) {
        return IUnlockCallback(msg.sender).unlockCallback(data);
    }

    function modifyLiquidity(PoolKey memory key, ModifyLiquidityParams memory params, bytes calldata)
        external
        override
        returns (int256 callerDelta, int256 feesAccrued)
    {
        bytes32 id = PoolId.unwrap(key.toId());
        require(initializedPools[id], "POOL_NOT_INITIALIZED");
        require(params.liquidityDelta != 0, "ZERO_LIQ");

        uint160 sqrtP = poolSqrtPriceX96[id];
        if (params.liquidityDelta > 0) {
            uint128 added = uint128(uint256(params.liquidityDelta));
            uint256 amount0 = (uint256(added) << 96) / uint256(sqrtP);
            uint256 amount1 = (uint256(added) * uint256(sqrtP)) >> 96;

            poolLiquidity[id] += added;
            poolReserve0[id] += amount0;
            poolReserve1[id] += amount1;
            _updateExtsloadSlots(id, sqrtP, poolLiquidity[id]);

            emit LiquidityModified(id, params.tickLower, params.tickUpper, params.liquidityDelta);

            int256 packed =
                (int256(-int128(uint128(amount0))) << 128) | int256(uint256(uint128(-int128(uint128(amount1)))));
            return (packed, 0);
        } else {
            uint128 removed = uint128(uint256(-params.liquidityDelta));
            uint128 totalLiq = poolLiquidity[id];
            require(totalLiq >= removed, "INSUFFICIENT_LIQ");

            uint256 amount0 = (poolReserve0[id] * uint256(removed)) / uint256(totalLiq);
            uint256 amount1 = (poolReserve1[id] * uint256(removed)) / uint256(totalLiq);

            poolLiquidity[id] = totalLiq - removed;
            poolReserve0[id] -= amount0;
            poolReserve1[id] -= amount1;
            _updateExtsloadSlots(id, sqrtP, poolLiquidity[id]);

            emit LiquidityModified(id, params.tickLower, params.tickUpper, params.liquidityDelta);

            int256 packed =
                (int256(int128(uint128(amount0))) << 128) | int256(uint256(uint128(int128(uint128(amount1)))));
            return (packed, 0);
        }
    }

    function swap(PoolKey memory key, SwapParams memory params, bytes calldata)
        external
        override
        returns (int256 delta)
    {
        bytes32 id = PoolId.unwrap(key.toId());
        require(initializedPools[id], "POOL_NOT_INITIALIZED");
        require(params.amountSpecified != 0, "ZERO_AMOUNT");

        uint256 r0 = poolReserve0[id];
        uint256 r1 = poolReserve1[id];

        // In Uniswap v4, swapping across a zero-liquidity range moves sqrtPriceX96 freely to sqrtPriceLimitX96
        if (poolLiquidity[id] == 0 && r0 == 0 && r1 == 0) {
            uint160 curSqrt = poolSqrtPriceX96[id];
            if (params.zeroForOne) {
                require(params.sqrtPriceLimitX96 < curSqrt && params.sqrtPriceLimitX96 > 4295128739, "INVALID_LIMIT");
            } else {
                require(
                    params.sqrtPriceLimitX96 > curSqrt
                        && params.sqrtPriceLimitX96 < 1461446703485210103287273052203988822378723970342,
                    "INVALID_LIMIT"
                );
            }
            poolSqrtPriceX96[id] = params.sqrtPriceLimitX96;
            _updateExtsloadSlots(id, params.sqrtPriceLimitX96, 0);
            return 0;
        }

        require(params.amountSpecified < 0, "EXACT_INPUT_ONLY");
        require(r0 > 0 && r1 > 0, "EMPTY_POOL");

        uint256 amountIn = uint256(-params.amountSpecified);
        uint256 netIn = (amountIn * (1_000_000 - key.fee)) / 1_000_000;

        if (params.zeroForOne) {
            uint256 amount1Out = (r1 * netIn) / (r0 + netIn);
            poolReserve0[id] = r0 + netIn;
            poolReserve1[id] = r1 - amount1Out;
            delta = (int256(-int128(uint128(amountIn))) << 128) | int256(uint256(uint128(int128(uint128(amount1Out)))));
        } else {
            uint256 amount0Out = (r0 * netIn) / (r1 + netIn);
            poolReserve1[id] = r1 + netIn;
            poolReserve0[id] = r0 - amount0Out;
            delta = (int256(int128(uint128(amount0Out))) << 128)
                | int256(uint256(uint128(-int128(uint128(amount1InSafe(amountIn))))));
        }

        // Update sqrtPriceX96 cleanly to match new reserves
        if (poolReserve0[id] > 0 && poolReserve1[id] > 0) {
            uint160 newSqrt = BulldotV4Math.calculateSqrtPriceX96(poolReserve0[id], poolReserve1[id]);
            poolSqrtPriceX96[id] = newSqrt;
            _updateExtsloadSlots(id, newSqrt, poolLiquidity[id]);
        }
    }

    function getPoolState(PoolKey memory key)
        external
        view
        returns (bool initialized, uint160 sqrtPriceX96, uint128 liquidity)
    {
        return PoolStateLibrary.getPoolState(this, key);
    }

    function amount1InSafe(uint256 v) internal pure returns (uint256) {
        return v;
    }

    function sync(address) external override {}

    function take(address currency, address to, uint256 amount) external override {
        if (amount == 0) return;
        if (currency == address(0)) {
            (bool ok,) = payable(to).call{value: amount}("");
            require(ok, "ETH_TAKE_FAILED");
        } else {
            require(IB20Stock(currency).transfer(to, amount), "ERC20_TAKE_FAILED");
        }
    }

    function settle() external payable override returns (uint256) {
        return msg.value;
    }

    function extsload(bytes32 slot) external view override returns (bytes32 value) {
        return _slots[slot];
    }
}
