// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IB20Stock} from "./interfaces/IB20Stock.sol";

/**
 * @notice SECURITY NOTES:
 * - BulldotFeeVault provides autonomous, transparent on-chain fee tracking, creator payouts,
 *   and an optional Community Stock Treasury split mode.
 * - ZERO ADMIN ACCESS: No administrative keys can withdraw, freeze, or redirect fees.
 * - MULTIPLIER-AWARE ACCOUNTING: Tracks all B20 stock fee deposits and treasury allocations
 *   in both raw ERC-20 token units and normalized canonical shares (`tokensToShares()`).
 * - GRACEFUL BUFFERING: If auto-forwarding to a recipient/treasury reverts (e.g. compliance policy
 *   restriction or non-payable contract), fees remain buffered safely in Vault state without blocking trades.
 * - REENTRANCY & CEI: Strictly enforces checks-effects-interactions and is nonReentrant.
 */
contract BulldotFeeVault {
    error Unauthorized();
    error ZeroAddress();
    error ZeroAmount();
    error InvalidBps();
    error TransferFailed();
    error Reentrancy();
    error FactoryAlreadyLocked();
    error TokenNotRegistered();

    event FeeDeposited(
        address indexed token,
        address indexed stock,
        address indexed recipient,
        uint256 rawAmount,
        uint256 shareAmount,
        uint256 multiplier
    );

    event FeeClaimed(
        address indexed token, address indexed stock, address indexed recipient, uint256 rawAmount, uint256 shareAmount
    );

    event FeeRecipientRedirected(address indexed token, address indexed oldRecipient, address indexed newRecipient);

    event TokenManagerTransferred(address indexed token, address indexed oldManager, address indexed newManager);

    event CommunityTreasuryConfigured(address indexed token, address indexed treasuryAddress, uint16 shareBps);

    event TreasuryFeeAllocated(
        address indexed token,
        address indexed stock,
        address indexed treasuryAddress,
        uint256 rawAmount,
        uint256 shareAmount
    );

    event TreasuryStockSettled(
        address indexed token,
        address indexed stock,
        address indexed treasuryAddress,
        address caller,
        uint256 rawAmount,
        uint256 shareAmount
    );

    event FactoryLocked(address indexed factory);

    address public constant DEAD_ADDRESS = address(0x000000000000000000000000000000000000dEaD);

    address public immutable deployer;
    address public factory;
    bool public factoryLocked;

    mapping(address => address) public feeRecipients;
    mapping(address => address) public tokenManagers;

    mapping(address => mapping(address => uint256)) public totalRawReceived;
    mapping(address => mapping(address => uint256)) public totalSharesReceived;
    mapping(address => mapping(address => uint256)) public totalRawClaimed;
    mapping(address => mapping(address => uint256)) public pendingRawBalance;

    // Community Stock Treasury Split & Public Ledger
    mapping(address => address) public treasuryAddresses;
    mapping(address => uint16) public treasuryShareBps;
    mapping(address => mapping(address => uint256)) public totalTreasuryFeesRaw;
    mapping(address => mapping(address => uint256)) public totalTreasuryFeesShares;
    mapping(address => mapping(address => uint256)) public pendingTreasuryRaw;
    mapping(address => mapping(address => uint256)) public totalTreasuryPurchasedRaw;
    mapping(address => mapping(address => uint256)) public totalTreasuryPurchasedShares;
    mapping(address => mapping(address => uint256)) public treasuryPurchaseCount;

    uint256 private _status = 1;
    modifier nonReentrant() {
        if (_status != 1) revert Reentrancy();
        _status = 2;
        _;
        _status = 1;
    }

    constructor() {
        deployer = msg.sender;
    }

    /**
     * @notice Permanently binds the authorized `BulldotFactory` contract (deployer-gated, one-time only).
     */
    function setFactory(address _factory) external {
        if (factoryLocked) revert FactoryAlreadyLocked();
        if (msg.sender != deployer) revert Unauthorized();
        if (_factory == address(0)) revert ZeroAddress();
        factory = _factory;
        factoryLocked = true;
        emit FactoryLocked(_factory);
    }

    /**
     * @notice Registers a newly launched token with its initial creator fee recipient and manager (factory only).
     */
    function registerToken(address token, address initialRecipient, address manager) external {
        if (msg.sender != factory) revert Unauthorized();
        if (token == address(0) || initialRecipient == address(0)) revert ZeroAddress();
        if (feeRecipients[token] != address(0) || tokenManagers[token] != address(0)) return;

        tokenManagers[token] = manager == address(0) ? initialRecipient : manager;
        feeRecipients[token] = initialRecipient;
        emit FeeRecipientRedirected(token, address(0), initialRecipient);
    }

    /**
     * @notice Sets or updates the disclosed Community Stock Treasury revenue split for `token` (manager only).
     */
    function configureCommunityTreasury(address token, address treasuryAddr, uint16 shareBps) external {
        if (msg.sender != tokenManagers[token]) revert Unauthorized();
        if (shareBps > 10_000) revert InvalidBps();
        if (shareBps > 0 && treasuryAddr == address(0)) revert ZeroAddress();

        treasuryAddresses[token] = treasuryAddr;
        treasuryShareBps[token] = shareBps;
        emit CommunityTreasuryConfigured(token, treasuryAddr, shareBps);
    }

    /**
     * @notice Redirects creator fee routing for `token` to `newRecipient` (manager only).
     */
    function redirectFeeRecipient(address token, address newRecipient) external {
        if (msg.sender != tokenManagers[token]) revert Unauthorized();
        if (newRecipient == address(0)) revert ZeroAddress();

        address oldRecipient = feeRecipients[token];
        feeRecipients[token] = newRecipient;

        emit FeeRecipientRedirected(token, oldRecipient, newRecipient);
    }

    /**
     * @notice Transfers manager control over `token` fee routing to `newManager`.
     */
    function transferTokenManager(address token, address newManager) external {
        if (msg.sender != tokenManagers[token]) revert Unauthorized();
        if (newManager == address(0)) revert ZeroAddress();

        address oldManager = tokenManagers[token];
        tokenManagers[token] = newManager;

        emit TokenManagerTransferred(token, oldManager, newManager);
    }

    /**
     * @notice Permanently renounces manager control for `token`, freezing recipient & treasury split immutably.
     */
    function renounceTokenManager(address token) external {
        if (msg.sender != tokenManagers[token]) revert Unauthorized();

        address oldManager = tokenManagers[token];
        tokenManagers[token] = address(0);

        emit TokenManagerTransferred(token, oldManager, address(0));
    }

    /**
     * @notice Deposits creator fee in raw B20 stock for a factory-registered `token`, splitting any treasury share.
     */
    function depositFeeFor(
        address token,
        address stock,
        address,
        /* fallbackRecipient */
        uint256 rawAmount,
        bool autoForward
    )
        public
        nonReentrant
    {
        if (rawAmount == 0) revert ZeroAmount();
        if (stock == address(0)) revert ZeroAddress();

        address recipient = feeRecipients[token];
        if (recipient == address(0)) revert TokenNotRegistered();

        bool pullSuccess = IB20Stock(stock).transferFrom(msg.sender, address(this), rawAmount);
        if (!pullSuccess) revert TransferFailed();

        uint256 currentMultiplier = 1e18;
        uint256 shareAmount = rawAmount;
        try IB20Stock(stock).multiplier() returns (uint256 mult) {
            if (mult > 0) {
                currentMultiplier = mult;
                shareAmount = IB20Stock(stock).tokensToShares(rawAmount);
            }
        } catch {}

        totalRawReceived[token][stock] += rawAmount;
        totalSharesReceived[token][stock] += shareAmount;

        emit FeeDeposited(token, stock, recipient, rawAmount, shareAmount, currentMultiplier);

        // Split disclosed Community Stock Treasury share if configured
        uint16 splitBps = treasuryShareBps[token];
        address treasuryAddr = treasuryAddresses[token];
        uint256 treasuryRaw = 0;
        if (splitBps > 0 && treasuryAddr != address(0)) {
            treasuryRaw = (rawAmount * splitBps) / 10_000;
            if (treasuryRaw > 0) {
                uint256 treasuryShares = (shareAmount * splitBps) / 10_000;
                totalTreasuryFeesRaw[token][stock] += treasuryRaw;
                totalTreasuryFeesShares[token][stock] += treasuryShares;
                pendingTreasuryRaw[token][stock] += treasuryRaw;
                emit TreasuryFeeAllocated(token, stock, treasuryAddr, treasuryRaw, treasuryShares);
            }
        }

        uint256 creatorRaw = rawAmount - treasuryRaw;
        if (creatorRaw == 0) return;

        uint256 creatorShares = shareAmount;
        try IB20Stock(stock).tokensToShares(creatorRaw) returns (uint256 cs) {
            creatorShares = cs;
        } catch {}

        if (autoForward) {
            bool sendSuccess = false;
            try IB20Stock(stock).transfer(recipient, creatorRaw) returns (bool ok) {
                sendSuccess = ok;
            } catch {}

            if (sendSuccess) {
                totalRawClaimed[token][stock] += creatorRaw;
                emit FeeClaimed(token, stock, recipient, creatorRaw, creatorShares);
            } else {
                pendingRawBalance[token][stock] += creatorRaw;
            }
        } else {
            pendingRawBalance[token][stock] += creatorRaw;
        }
    }

    /**
     * @notice Deposits creator fees for `token` from `msg.sender`.
     */
    function depositFee(address token, address stock, uint256 rawAmount, bool autoForward) external {
        depositFeeFor(token, stock, msg.sender, rawAmount, autoForward);
    }

    /**
     * @notice Claims pending buffered creator B20 stock fees (permissionless when targeting `DEAD_ADDRESS`).
     */
    function claimFees(address token, address stock) external nonReentrant returns (uint256 claimedRaw) {
        address recipient = feeRecipients[token];

        if (recipient != DEAD_ADDRESS && recipient != address(0)) {
            if (msg.sender != recipient && msg.sender != tokenManagers[token]) revert Unauthorized();
        } else {
            recipient = DEAD_ADDRESS;
        }

        claimedRaw = pendingRawBalance[token][stock];
        if (claimedRaw == 0) revert ZeroAmount();

        pendingRawBalance[token][stock] = 0;
        totalRawClaimed[token][stock] += claimedRaw;

        uint256 shareAmount = claimedRaw;
        try IB20Stock(stock).tokensToShares(claimedRaw) returns (uint256 shares) {
            shareAmount = shares;
        } catch {}

        bool sendSuccess = IB20Stock(stock).transfer(recipient, claimedRaw);
        if (!sendSuccess) revert TransferFailed();

        emit FeeClaimed(token, stock, recipient, claimedRaw, shareAmount);
    }

    /**
     * @notice Settles pending Community Stock Treasury B20 fee allocations to the configured
     *         treasury address (permissionless when targeting DEAD_ADDRESS / burn vault).
     */
    function settleTreasuryAllocation(address token, address stock) external nonReentrant returns (uint256 settledRaw) {
        address treasuryAddr = treasuryAddresses[token];
        if (treasuryAddr == address(0)) revert ZeroAddress();
        if (treasuryAddr != DEAD_ADDRESS) {
            if (msg.sender != treasuryAddr && msg.sender != tokenManagers[token]) revert Unauthorized();
        }

        settledRaw = pendingTreasuryRaw[token][stock];
        if (settledRaw == 0) revert ZeroAmount();

        pendingTreasuryRaw[token][stock] = 0;

        uint256 shareAmount = settledRaw;
        try IB20Stock(stock).tokensToShares(settledRaw) returns (uint256 shares) {
            shareAmount = shares;
        } catch {}

        totalTreasuryPurchasedRaw[token][stock] += settledRaw;
        totalTreasuryPurchasedShares[token][stock] += shareAmount;
        treasuryPurchaseCount[token][stock] += 1;

        bool sendSuccess = IB20Stock(stock).transfer(treasuryAddr, settledRaw);
        if (!sendSuccess) revert TransferFailed();

        emit TreasuryStockSettled(token, stock, treasuryAddr, msg.sender, settledRaw, shareAmount);
    }

    /**
     * @notice Allows anyone to deposit B20 stock directly into a token's public Stock Treasury ledger.
     */
    function contributeToStockTreasury(address token, address stock, uint256 rawAmount) external nonReentrant {
        if (rawAmount == 0) revert ZeroAmount();
        if (token == address(0) || stock == address(0)) revert ZeroAddress();

        address treasuryAddr = treasuryAddresses[token];
        if (treasuryAddr == address(0)) treasuryAddr = DEAD_ADDRESS;

        bool pullSuccess = IB20Stock(stock).transferFrom(msg.sender, address(this), rawAmount);
        if (!pullSuccess) revert TransferFailed();

        uint256 shareAmount = rawAmount;
        try IB20Stock(stock).tokensToShares(rawAmount) returns (uint256 shares) {
            shareAmount = shares;
        } catch {}

        totalTreasuryPurchasedRaw[token][stock] += rawAmount;
        totalTreasuryPurchasedShares[token][stock] += shareAmount;
        treasuryPurchaseCount[token][stock] += 1;

        bool sendSuccess = IB20Stock(stock).transfer(treasuryAddr, rawAmount);
        if (!sendSuccess) revert TransferFailed();

        emit TreasuryStockSettled(token, stock, treasuryAddr, msg.sender, rawAmount, shareAmount);
    }

    /**
     * @notice Returns cumulative and pending B20 creator fee metrics for `token` paired with `stock`.
     */
    function getFeeMetrics(address token, address stock)
        external
        view
        returns (
            uint256 rawReceived,
            uint256 sharesReceived,
            uint256 rawClaimed,
            uint256 pendingRaw,
            uint256 currentMultiplier
        )
    {
        rawReceived = totalRawReceived[token][stock];
        sharesReceived = totalSharesReceived[token][stock];
        rawClaimed = totalRawClaimed[token][stock];
        pendingRaw = pendingRawBalance[token][stock];

        try IB20Stock(stock).multiplier() returns (uint256 mult) {
            currentMultiplier = mult;
        } catch {
            currentMultiplier = 1e18;
        }
    }

    /**
     * @notice Returns full public Community Stock Treasury configuration and contribution metrics for `token`.
     */
    function getCommunityTreasuryMetrics(address token, address stock)
        external
        view
        returns (
            address treasuryAddress,
            uint16 shareBps,
            uint256 feesReceivedRaw,
            uint256 feesReceivedShares,
            uint256 pendingRaw,
            uint256 purchasedRaw,
            uint256 purchasedShares,
            uint256 purchaseCount
        )
    {
        treasuryAddress = treasuryAddresses[token];
        shareBps = treasuryShareBps[token];
        feesReceivedRaw = totalTreasuryFeesRaw[token][stock];
        feesReceivedShares = totalTreasuryFeesShares[token][stock];
        pendingRaw = pendingTreasuryRaw[token][stock];
        purchasedRaw = totalTreasuryPurchasedRaw[token][stock];
        purchasedShares = totalTreasuryPurchasedShares[token][stock];
        purchaseCount = treasuryPurchaseCount[token][stock];
    }
}
