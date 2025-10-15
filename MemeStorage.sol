// SPDX-License-Identifier: GPL-3.0-only
pragma solidity ^0.8.20;

import {IMemeStorage} from "./interfaces/IMemeStorage.sol";
import {IMemeTypes} from "./interfaces/IMemeTypes.sol";

contract MemeStorage is IMemeStorage {

    address internal constant DEAD_ADDRESS = address(0xdead);

    uint256 public constant BPS_DIVISOR = 10_000;

    uint32 public constant MIN_LOAN_DURATION = 10 minutes;

    uint256 public _proposalNonce;

    uint16 public _partialPositionBps;

    mapping(bytes32 => uint256) public _withdrawableCollateral;

    mapping(bytes32 => bool) public _proposalsMade;

    mapping(bytes32 => uint256) public _creditUsed;

    mapping(uint256 => IMemeTypes.Offer) internal _offers;

    mapping(uint256 => IMemeTypes.Loan) internal _loans;

}
