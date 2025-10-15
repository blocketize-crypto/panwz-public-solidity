// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import { IMemeTypes } from "./IMemeTypes.sol";

interface IMemeEvents is IMemeTypes {
    
    event CollateralUpdated(address token, uint256 apy, uint256 liquidationPercent, bool support);

    event CreditUpdated(address credit, bool support);

    event ProposalCreated(bytes32 proposalHash, address proposer, address collateralAddress, uint256 collateralAmount, address creditAddress, uint256 creditAmount, uint256 startTime, uint256 loanExpiration, uint256 nonce, uint256 minAmount);

    event ProposalCanceled(bytes32 proposalHash);

    event OfferCreated(uint256 offerId, bytes32 proposalHash, address lender, address borrower, uint256 startTimestamp, uint256 loanExpiration, address collateralAddress, uint256 collateralAmount, address creditAddress, uint256 creditAmount, address[] referral);

    event OfferCanceled(uint256 offerId);

    event OfferDeclined(uint256 offerId);

    event LoanCreated(uint256 offerId, uint256 loanId, uint40 startTimestamp);

    event LoanPaidBack(uint256 loanId, uint256[2] referAmounts);

    event LoanClaimed(uint256 loanId, bool defaulted, uint256[2] referAmounts);

    event LiquidationTriggered(uint256 loanId, uint256 auctionTimestamp, uint256[2] referAmounts);

    event AuctionBid(uint256 loanId, address bidder, uint256 bidAmount, uint256 bidTimestamp);

    event ClaimedWinner(uint256 loanId, address winner);

    event PartialRepay(bytes32 proposalHash, uint256 repayAmount);
}
