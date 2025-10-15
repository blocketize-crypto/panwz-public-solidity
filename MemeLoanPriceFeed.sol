// SPDX-License-Identifier: GPL-3.0-only

pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";


interface PriceFeed {
    function latestAnswer() external view returns (uint256);
}

contract MemeLoanPriceFeed is
    Initializable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable
{
    using SafeERC20 for IERC20Metadata;
    using SafeCast for uint256;

    mapping(address => address) public aggregator;


    function initialize(
    ) public initializer {
        __Ownable_init();
        __ReentrancyGuard_init();
    }

    function addAggregator(address _token, address _aggregator) external onlyOwner {
        aggregator[_token] = _aggregator;
    }

    function getTokenPrice(address _token) external view returns (uint256 tokenPrice) {
        return PriceFeed(aggregator[_token]).latestAnswer();
    }

}
