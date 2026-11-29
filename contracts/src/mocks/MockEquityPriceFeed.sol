// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IAggregatorV3Minimal} from "../interfaces/IAggregatorV3Minimal.sol";

/**
 * @title MockEquityPriceFeed
 * @notice Chainlink AggregatorV3Interface mock feed supporting both equity spot reference prices,
 *         dividend-adjusted total-return values, and US equity market-hours open/closed toggles.
 */
contract MockEquityPriceFeed is IAggregatorV3Minimal {
    error Unauthorized();
    error InvalidPrice();
    error RoundNotComplete();

    uint8 public constant override decimals = 8;
    uint256 public constant override version = 1;
    string private _description;
    address public owner;

    uint80 public latestRoundId = 1;
    int256 public spotAnswer;
    int256 public totalReturnAnswer;
    uint256 public lastUpdatedAt;
    bool public isMarketOpen = true;

    struct Round {
        int256 answer;
        uint256 startedAt;
        uint256 updatedAt;
    }
    mapping(uint80 => Round) internal _rounds;

    event AnswerUpdated(int256 indexed current, uint256 indexed roundId, uint256 updatedAt);
    event TotalReturnUpdated(int256 spotPrice, int256 totalReturnPrice, uint256 updatedAt);
    event MarketStatusUpdated(bool isOpen, uint256 updatedAt);

    constructor(string memory desc, int256 initialPriceUsd8, bool initialMarketOpen) {
        if (initialPriceUsd8 <= 0) revert InvalidPrice();
        owner = msg.sender;
        _description = desc;
        spotAnswer = initialPriceUsd8;
        totalReturnAnswer = initialPriceUsd8;
        isMarketOpen = initialMarketOpen;
        lastUpdatedAt = block.timestamp;
        _rounds[1] = Round({
            answer: initialPriceUsd8,
            startedAt: block.timestamp,
            updatedAt: block.timestamp
        });
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    function description() external view override returns (string memory) {
        return _description;
    }

    function setPrice(int256 newSpotUsd8, int256 newTotalReturnUsd8) external {
        if (newSpotUsd8 <= 0 || newTotalReturnUsd8 <= 0) revert InvalidPrice();
        latestRoundId += 1;
        spotAnswer = newSpotUsd8;
        totalReturnAnswer = newTotalReturnUsd8;
        lastUpdatedAt = block.timestamp;
        _rounds[latestRoundId] = Round({
            answer: newSpotUsd8,
            startedAt: block.timestamp,
            updatedAt: block.timestamp
        });
        emit AnswerUpdated(newSpotUsd8, latestRoundId, block.timestamp);
        emit TotalReturnUpdated(newSpotUsd8, newTotalReturnUsd8, block.timestamp);
    }

    function setMarketOpen(bool open) external {
        isMarketOpen = open;
        emit MarketStatusUpdated(open, block.timestamp);
    }

    function getRoundData(uint80 _roundId)
        external
        view
        override
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        Round memory r = _rounds[_roundId];
        if (r.updatedAt == 0) revert RoundNotComplete();
        return (_roundId, r.answer, r.startedAt, r.updatedAt, _roundId);
    }

    function latestRoundData()
        external
        view
        override
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        Round memory r = _rounds[latestRoundId];
        return (latestRoundId, r.answer, r.startedAt, r.updatedAt, latestRoundId);
    }
}
