// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;


interface IMemeTypes {

    enum LoanStatus {
        NONE,
        RUNNING,
        PAID_BACK,
        LIQUIDATED,
        EXPIRED
    }

    enum OfferStatus {
        NONE,
        PENDING,
        ACCEPTED
    }

    struct Terms {
        address lender;
        address borrower;
        uint40 startTimestamp;
        uint40 loanExpiration;
        address collateralAddress;
        uint256 collateralAmount;
        address creditAddress;
        uint256 creditAmount;
        address[] referral;
    }

    struct Offer {
        OfferStatus status;
        address lender;
        address borrower;
        uint40 startTimestamp;
        uint40 loanExpiration;
        address collateralAddress;
        uint256 collateralAmount;
        address creditAddress;
        uint256 principalAmount;
        address[] referral;
        bytes32 proposalHash;
    }

    struct Loan {
        LoanStatus status;
        address lender;
        address borrower;
        uint40 startTimestamp;
        uint40 loanExpiration;
        address collateralAddress;
        uint256 collateralAmount;
        address creditAddress;
        uint256 principalAmount;
        address[] referral;
    }

    struct Proposal {
        address collateralAddress;
        uint256 collateralAmount;
        address creditAddress;
        uint256 availableCreditLimit;
        uint40 startTimestamp;
        uint40 loanExpiration;
        address proposer;
        uint256 nonce;
        uint256 minAmount;
    }
}
