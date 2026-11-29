// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/**
 * @notice SECURITY NOTES:
 * - Interface for BulldotBondingCurve: autonomous AMM paired with Coinbase B20 tokenized stock.
 * - Handles creator fees during the bonding phase and triggers graduation once targetShares is reached.
 * - Provides view methods for DEX quotes, liquidity metrics, and simulation without state mutation.
 * - Supports optional per-wallet curve balance speed bump (`maxWalletTokens`, bypassable via wallet splitting) that expires upon graduation.
 */
interface IBulldotBondingCurve {
    error MaxWalletExceeded();
    error InvalidCurveConfig();

    event TokensPurchased(
        address indexed buyer,
        address indexed recipient,
        uint256 b20In,
        uint256 tokensOut,
        uint256 feeB20
    );

    event TokensSold(
        address indexed seller,
        address indexed recipient,
        uint256 tokensIn,
        uint256 b20Out,
        uint256 feeB20
    );

    event Graduated(
        address indexed token,
        address indexed b20Stock,
        bytes32 indexed poolId,
        uint256 b20Reserve,
        uint256 tokenReserve,
        uint160 sqrtPriceX96
    );

    event GraduationExcessBurned(
        address indexed token,
        address indexed b20Stock,
        uint256 tokensBurned,
        uint256 b20Burned
    );

    event CreatorFeeCollected(
        address indexed token,
        address indexed recipient,
        uint256 feeAmount
    );

    function token() external view returns (address);
    function b20Stock() external view returns (address);
    function creator() external view returns (address);
    function feeRecipient() external view returns (address);
    function creatorFeeBps() external view returns (uint256);
    function protocolFeeBps() external view returns (uint256);
    function initialVirtualShares() external view returns (uint256);
    function targetShares() external view returns (uint256);
    function totalSharesAccumulated() external view returns (uint256);
    function isGraduated() external view returns (bool);
    function virtualSharesReserve() external view returns (uint256);
    function virtualTokenReserve() external view returns (uint256);
    function maxWalletTokens() external view returns (uint256);

    function buy(uint256 b20AmountIn, uint256 minTokensOut, address recipient) external returns (uint256 tokensOut);
    function sell(uint256 tokenAmountIn, uint256 minB20Out, address recipient) external returns (uint256 b20Out);
    function graduate() external;

    function getAmountOutForBuy(uint256 b20AmountIn)
        external
        view
        returns (
            uint256 tokensOut,
            uint256 effectiveB20In,
            uint256 refundB20,
            uint256 fee
        );

    function getAmountOutForSell(uint256 tokenAmountIn)
        external
        view
        returns (uint256 b20Out, uint256 fee);

    function getPoolLiquidity()
        external
        view
        returns (
            uint256 rawB20Balance,
            uint256 tokenBalance,
            uint256 virtualB20,
            uint256 virtualTokens,
            uint256 sharesAccumulated,
            uint256 targetCanonicalShares,
            bool graduated
        );
}
