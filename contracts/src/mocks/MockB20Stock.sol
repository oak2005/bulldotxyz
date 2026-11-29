// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IB20Stock} from "../interfaces/IB20Stock.sol";

/**
 * @notice SECURITY NOTES:
 * - Mock implementation of Coinbase Tokenized Stock (B20 standard) for Base Sepolia testing.
 * - Real Coinbase tokenized stocks on Base mainnet enforce compliance/transfer policies (`isAuthorized`)
 *   and support corporate actions altering `multiplier` (stock splits and dividend-style adjustments).
 * - This mock implements `isAuthorized()` blocking (default authorized unless flagged blocked),
 *   `simulateStockSplit()`, and `applyDividendAdjustment()` for full integration testing.
 */
contract MockB20Stock is IB20Stock {
    error InsufficientBalance();
    error InsufficientAllowance();
    error ZeroMultiplier();
    error AddressBlocked(address account);

    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;

    // Multiplier scaled to 18 decimals (1e18 = 1.0x).
    uint256 public multiplier = 1e18;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public blockedAddresses;

    event MultiplierUpdated(uint256 oldMultiplier, uint256 newMultiplier);
    event AddressAuthorizationUpdated(address indexed account, bool isAuthorized);
    event DividendAdjusted(uint256 bpsIncrease, uint256 oldMultiplier, uint256 newMultiplier);
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function isAuthorized(address account) public view override returns (bool) {
        return !blockedAddresses[account];
    }

    function setBlocked(address account, bool blocked) external {
        blockedAddresses[account] = blocked;
        emit AddressAuthorizationUpdated(account, !blocked);
    }

    function mint(address to, uint256 amount) external {
        if (!isAuthorized(to)) revert AddressBlocked(to);
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    /**
     * @notice Permissionless testnet faucet delivering +100 stock tokens to authorized callers.
     */
    function faucet() external {
        if (!isAuthorized(msg.sender)) revert AddressBlocked(msg.sender);
        uint256 amount = 100 * 1e18;
        totalSupply += amount;
        balanceOf[msg.sender] += amount;
        emit Transfer(address(0), msg.sender, amount);
    }

    function setMultiplier(uint256 newMultiplier) external {
        if (newMultiplier == 0) revert ZeroMultiplier();
        emit MultiplierUpdated(multiplier, newMultiplier);
        multiplier = newMultiplier;
    }

    /**
     * @notice Simulates a forward or reverse stock split.
     * @param newMultiplier New multiplier in 18-decimal fixed point (e.g. 2e18 for 2-for-1 forward split).
     */
    function simulateStockSplit(uint256 newMultiplier) external {
        if (newMultiplier == 0) revert ZeroMultiplier();
        emit MultiplierUpdated(multiplier, newMultiplier);
        multiplier = newMultiplier;
    }

    /**
     * @notice Simulates dividend-style continuous multiplier growth (increases multiplier by bpsIncrease / 10_000).
     */
    function applyDividendAdjustment(uint256 bpsIncrease) external {
        uint256 oldMult = multiplier;
        uint256 newMult = (oldMult * (10_000 + bpsIncrease)) / 10_000;
        if (newMult == 0) revert ZeroMultiplier();
        multiplier = newMult;
        emit DividendAdjusted(bpsIncrease, oldMult, newMult);
        emit MultiplierUpdated(oldMult, newMult);
    }

    function sharesToTokens(uint256 shares) public view override returns (uint256) {
        return (shares * multiplier) / 1e18;
    }

    function tokensToShares(uint256 tokens) public view override returns (uint256) {
        return (tokens * 1e18) / multiplier;
    }

    function transfer(address recipient, uint256 amount) external override returns (bool) {
        _transfer(msg.sender, recipient, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external override returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address sender, address recipient, uint256 amount) external override returns (bool) {
        uint256 curAllowance = allowance[sender][msg.sender];
        if (curAllowance != type(uint256).max) {
            if (curAllowance < amount) revert InsufficientAllowance();
            unchecked {
                allowance[sender][msg.sender] = curAllowance - amount;
            }
        }
        _transfer(sender, recipient, amount);
        return true;
    }

    function _transfer(address sender, address recipient, uint256 amount) internal {
        if (!isAuthorized(sender)) revert AddressBlocked(sender);
        if (!isAuthorized(recipient)) revert AddressBlocked(recipient);
        if (balanceOf[sender] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[sender] -= amount;
            balanceOf[recipient] += amount;
        }
        emit Transfer(sender, recipient, amount);
    }
}
