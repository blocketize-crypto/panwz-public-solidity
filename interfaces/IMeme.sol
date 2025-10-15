// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import { IMemeTypes } from "./IMemeTypes.sol";
import { IMemeErrors } from "./IMemeErrors.sol";
import { IMemeEvents } from "./IMemeEvents.sol";

interface IMeme is IMemeTypes, IMemeErrors, IMemeEvents {

    function getProposalHash(IMemeTypes.Proposal memory proposal) external returns (bytes32 proposalHash_);

}
