// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IMemeStorage {

    function BPS_DIVISOR() external view returns (uint256 BPS_DIVISOR);

    function MIN_LOAN_DURATION() external view returns (uint32 MIN_LOAN_DURATION);

    function _proposalNonce() external view returns (uint256 _proposalNonce);

    function _partialPositionBps() external view returns (uint16 _partialPositionBps);

    function _withdrawableCollateral(bytes32 proposalHash) external view returns (uint256 _withdrawableCollateral);

    function _proposalsMade(bytes32 proposalHash) external view returns (bool _proposalsMade);

    function _creditUsed(bytes32 proposalHash) external view returns (uint256 _creditUsed);
}
