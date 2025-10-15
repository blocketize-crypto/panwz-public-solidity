// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IMemeErrors {

    error ZeroAddress();

    error InvalidAsset();

    error InvalidCollateralPrice(uint256 collateralPrice);

    error InvalidCreditPrice(uint256 creditPrice);

    error InsufficientCollateral(uint256 collateralBalanceInUSD, uint256 creditBalanceInUSD);

    error InvalidBorrower();

    error CollateralAlreadySet(address token, bool support);

    error CreditAlreadySet(address credit, bool support);

    error Expired(uint256 current, uint256 expiration);

    error IncorrectPercentageValue(uint16 partialPositionBps);

    error LoanCannotBeRepaid();

    error LoanRunning();

    error LoanLiquidated();

    error CallerNotLoanOwner();

    error CallerNotLender();
    
    error InvalidDuration(uint256 current, uint256 limit);

    error UnauthorizedCaller();

    error CallerNotProposer();

    error CallerNotBorrower();

    error OfferAlreadyAccepted();

    error DifferentCreditAddress(address loanCreditAddress, address expectedCreditAddress);

    error AcceptorIsProposer(address addr);

    error CreditAmountTooSmall(uint256 amount, uint256 minimum);

    error CreditAmountRemainingBelowMinimum(uint256 amount, uint256 minimum);

    error AvailableCreditLimitExceeded(uint256 creditAvailable);

    error AvailableCreditLimitZero();

    error ProposalDoesNotExists();

    error InvalidStartTime();

    error TransferMismatch();

    error RepayAmountZero();

    error OfferNotAccepted(uint256 offerId);

    error InvalidProposalHash(bytes32 actualProposalHash, bytes32 expectedProposalHash);
}
