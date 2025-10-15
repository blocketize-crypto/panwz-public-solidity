// SPDX-License-Identifier: GPL-3.0-only

pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";

contract Aggregator is Initializable, OwnableUpgradeable
{
    using SafeCast for uint256;
    uint256 private price;
    function initialize(
        uint256 _price
    ) public initializer {
        __Ownable_init();
        price = _price;
    }

    function setPrice(uint256 _price) external onlyOwner {
        price = _price;
    }

    function latestAnswer() external view returns (uint256) {
        return price;
    }

}
