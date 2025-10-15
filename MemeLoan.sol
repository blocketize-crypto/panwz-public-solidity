// SPDX-License-Identifier: GPL-3.0-only

pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

import {IMeme} from "./interfaces/IMeme.sol";
import {MemeStorage} from "./MemeStorage.sol";
import {IMemePriceFeed} from "./interfaces/IMemePriceFeed.sol";

contract MemeLoan is
    MemeStorage,
    IMeme,
    Initializable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable
{
    using SafeERC20 for IERC20Metadata;
    using SafeCast for uint256;

    bool private _paused;

    address public triggerManager;
    address public feeCollector;
    uint256 private loan_Id;
    uint256 private offer_Id;
    address public priceFeed;
    mapping(address => bool) public supportCollateral;
    mapping(address => bool) public supportCredit;
    mapping(uint256 => uint256) public liquidationTime;
    mapping(address => uint256) public LiquidationPercent;
    mapping(address => uint256) public apy;
    mapping(uint256 => uint256) public referralPercent;
    address public zeroXExchangeProxy;
    struct LoanWithId {
        uint256 loanId;
        Loan loan;
    }

    mapping(bytes32 => uint256) internal _partialRepayAmount;

    function initialize(
        address _priceFeed,
        address _triggerManager,
        address _feeCollector,
        address _zeroXExchangeProxy
    ) public initializer {
        __Ownable_init();
        __ReentrancyGuard_init();
        priceFeed = _priceFeed;
        _paused = false;
        triggerManager = _triggerManager;
        feeCollector = _feeCollector;
        zeroXExchangeProxy = _zeroXExchangeProxy;
        referralPercent[0] = 2;
        referralPercent[1] = 1;
    }

    modifier whenNotPaused() {
        _requireNotPaused();
        _;
    }

    modifier whenPaused() {
        _requirePaused();
        _;
    }

    function paused() public view virtual returns (bool) {
        return _paused;
    }

    function _requireNotPaused() internal view virtual {
        require(!paused(), "Pausable: paused");
    }

    function _requirePaused() internal view virtual {
        require(paused(), "Pausable: not paused");
    }

    function _pause() internal whenNotPaused {
        _paused = true;
    }

    function _unpause() internal whenPaused {
        _paused = false;
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function updateCollateral(
        address token,
        uint256 _apy,
        uint256 _liquidationPercent,
        bool support
    ) external onlyOwner {
        if (supportCollateral[token] == support) {
            revert CollateralAlreadySet(token, support);
        }
        supportCollateral[token] = support;
        LiquidationPercent[token] = _liquidationPercent;
        apy[token] = _apy;
        emit CollateralUpdated(token, _apy, _liquidationPercent, support);
    }

    function updateCredit(address credit, bool support) external onlyOwner {
        if (supportCredit[credit] == support) {
            revert CreditAlreadySet(credit, support);
        }
        supportCredit[credit] = support;
        emit CreditUpdated(credit, support);
    }

    function setTriggerManager(address _triggerManager) external onlyOwner {
        triggerManager = _triggerManager;
    }

    function setFeeCollector(address _feeCollector) external onlyOwner {
        feeCollector = _feeCollector;
    }

    function createProposal(
        address collateralAddress,
        uint256 collateralAmount,
        address creditAddress,
        uint256 availableCreditLimit,
        uint40 startTimestamp,
        uint40 loanExpiration,
        uint256 minAmount
    ) external nonReentrant whenNotPaused {
        startTimestamp = uint40(block.timestamp);
        if (
            !supportCollateral[collateralAddress] ||
            !supportCredit[creditAddress]
        ) {
            revert InvalidAsset();
        }
        if (
            startTimestamp >= loanExpiration
        ) {
            revert InvalidStartTime();
        }
        if (availableCreditLimit == 0) {
            revert AvailableCreditLimitZero();
        }
        if (loanExpiration - startTimestamp < MIN_LOAN_DURATION) {
            revert InvalidDuration(
                loanExpiration - startTimestamp,
                MIN_LOAN_DURATION
            );
        }
        uint256 collateralPrice = IMemePriceFeed(priceFeed).getTokenPrice(
            collateralAddress
        );
        if (collateralPrice <= 0) {
            revert InvalidCollateralPrice(collateralPrice);
        }

        uint256 collateralBalanceInUSD = (collateralAmount * collateralPrice) /
            (10 ** IERC20Metadata(collateralAddress).decimals() * 10 ** 8);
        uint256 creditPrice = IMemePriceFeed(priceFeed).getTokenPrice(
            creditAddress
        );
        if (creditPrice <= 0) {
            revert InvalidCreditPrice(creditPrice);
        }
        uint256 creditBalanceInUSD = (availableCreditLimit * creditPrice) /
            (10 ** IERC20Metadata(creditAddress).decimals() * 10 ** 8);
        if (collateralBalanceInUSD < creditBalanceInUSD) {
            revert InsufficientCollateral(
                collateralBalanceInUSD,
                creditBalanceInUSD
            );
        }

        {
            Proposal memory proposal = Proposal({
                collateralAddress: collateralAddress,
                collateralAmount: collateralAmount,
                creditAddress: creditAddress,
                availableCreditLimit: availableCreditLimit,
                startTimestamp: startTimestamp,
                loanExpiration: loanExpiration,
                proposer: msg.sender,
                nonce: _proposalNonce++,
                minAmount: minAmount
            });

            bytes32 proposalHash = getProposalHash(proposal);
            _proposalsMade[proposalHash] = true;
            _withdrawableCollateral[proposalHash] = collateralAmount;

            emit ProposalCreated(
                proposalHash,
                msg.sender,
                collateralAddress,
                collateralAmount,
                creditAddress,
                availableCreditLimit,
                startTimestamp,
                loanExpiration,
                _proposalNonce,
                proposal.minAmount
            );
        }

        uint256 balanceBefore = IERC20Metadata(collateralAddress).balanceOf(
            address(this)
        );
        IERC20Metadata(collateralAddress).safeTransferFrom(
            msg.sender,
            address(this),
            collateralAmount
        );
        if (
            IERC20Metadata(collateralAddress).balanceOf(address(this)) -
                balanceBefore !=
            collateralAmount
        ) {
            revert TransferMismatch();
        }
    }

    function cancelProposal(
        Proposal memory proposal
    ) external nonReentrant whenNotPaused {
        if (msg.sender != proposal.proposer) {
            revert CallerNotProposer();
        }

        bytes32 proposalHash = getProposalHash(proposal);

        require(_creditUsed[proposalHash] == 0, "Proposal has Loans");

        if (!_proposalsMade[proposalHash]) {
            revert ProposalDoesNotExists();
        }

        _proposalsMade[proposalHash] = false;
        IERC20Metadata(proposal.collateralAddress).safeTransfer(
            proposal.proposer,
            _withdrawableCollateral[proposalHash]
        );
        emit ProposalCanceled(proposalHash);
    }

    function createOffer(
        Proposal calldata proposal,
        uint256 creditAmount,
        address[] memory referral
    ) external nonReentrant whenNotPaused returns (uint256 offerId_) {
        require(creditAmount > 0, "Credit amount must be greater than 0");
        (bytes32 proposalHash, Terms memory offerTerms) = _acceptProposal(
            msg.sender,
            creditAmount,
            proposal,
            referral
        );

        offerId_ = _createOffer(proposalHash, offerTerms);
        emit OfferCreated(
            offerId_,
            proposalHash,
            offerTerms.lender,
            offerTerms.borrower,
            block.timestamp,
            offerTerms.loanExpiration,
            offerTerms.collateralAddress,
            offerTerms.collateralAmount,
            offerTerms.creditAddress,
            offerTerms.creditAmount,
            offerTerms.referral
        );

        uint256 balanceBefore = IERC20Metadata(offerTerms.creditAddress)
            .balanceOf(address(this));
        IERC20Metadata(offerTerms.creditAddress).safeTransferFrom(
            offerTerms.lender,
            address(this),
            offerTerms.creditAmount
        );
        if (
            IERC20Metadata(offerTerms.creditAddress).balanceOf(address(this)) -
                balanceBefore !=
            offerTerms.creditAmount
        ) {
            revert TransferMismatch();
        }
    }

    function acceptOffer(
        uint256 offer_Id_
    ) external nonReentrant whenNotPaused returns (uint256 loanId_) {
        Offer storage offer = _offers[offer_Id_];
        require(block.timestamp < offer.loanExpiration, "OfferExpired");
        require(block.timestamp >= offer.startTimestamp, "OfferNotStarted");
        if (msg.sender != offer.borrower) {
            revert InvalidBorrower();
        }
        require(offer.status == OfferStatus.PENDING, "Offer not pending");
        _creditUsed[offer.proposalHash] += offer.principalAmount;
        _withdrawableCollateral[offer.proposalHash] -= offer.collateralAmount;

        // Accept proposal and get loan terms
        Terms memory loanTerms = Terms(
            offer.lender,
            offer.borrower,
            uint40(block.timestamp),
            offer.loanExpiration,
            offer.collateralAddress,
            offer.collateralAmount,
            offer.creditAddress,
            offer.principalAmount,
            offer.referral
        );

        offer.status = OfferStatus.ACCEPTED;

        loanId_ = _createLoan(loanTerms);

        emit LoanCreated(offer_Id_, loanId_, uint40(block.timestamp));

        uint256 balanceBefore = IERC20Metadata(loanTerms.creditAddress)
            .balanceOf(loanTerms.borrower);
        IERC20Metadata(loanTerms.creditAddress).safeTransfer(
            loanTerms.borrower,
            loanTerms.creditAmount
        );
        if (
            IERC20Metadata(loanTerms.creditAddress).balanceOf(
                loanTerms.borrower
            ) -
                balanceBefore !=
            loanTerms.creditAmount
        ) {
            revert TransferMismatch();
        }
    }

    function declineOffer(
        uint256 offer_Id_
    ) external nonReentrant whenNotPaused {
        Offer storage offer = _offers[offer_Id_];
        if (msg.sender != offer.borrower) {
            revert CallerNotBorrower();
        }
        if (offer.status != OfferStatus.PENDING) {
            revert OfferAlreadyAccepted();
        }

        offer.status = OfferStatus.NONE;

        IERC20Metadata(offer.creditAddress).safeTransfer(
            offer.lender,
            offer.principalAmount
        );

        emit OfferDeclined(offer_Id_);
    }

    function cancelOffer(
        uint256 offer_Id_
    ) external nonReentrant whenNotPaused {
        Offer storage offer = _offers[offer_Id_];
        if (msg.sender != offer.lender) {
            revert CallerNotLender();
        }
        if (offer.status != OfferStatus.PENDING) {
            revert OfferAlreadyAccepted();
        }

        offer.status = OfferStatus.NONE;

        IERC20Metadata(offer.creditAddress).safeTransfer(
            offer.lender,
            offer.principalAmount
        );

        emit OfferCanceled(offer_Id_);
    }

    function _acceptProposal(
        address acceptor,
        uint256 creditAmount,
        Proposal memory proposal,
        address[] memory referral
    ) internal returns (bytes32 proposalHash_, Terms memory terms_) {
        proposalHash_ = getProposalHash(proposal);

        if (!_proposalsMade[proposalHash_]) {
            revert ProposalDoesNotExists();
        }
        if (proposal.proposer == acceptor) {
            revert AcceptorIsProposer(acceptor);
        }
        if (block.timestamp >= proposal.loanExpiration) {
            revert Expired(block.timestamp, proposal.loanExpiration);
        }

        uint256 used = _creditUsed[proposalHash_];
        uint256 total = used + creditAmount;
        if (total < proposal.availableCreditLimit) {
            // Credit may only be between min and max amounts if it is not exact
            if (creditAmount < proposal.minAmount) {
                revert CreditAmountTooSmall(creditAmount, proposal.minAmount);
            }
            if (proposal.availableCreditLimit - total < proposal.minAmount) {
                revert CreditAmountRemainingBelowMinimum(
                    creditAmount,
                    proposal.minAmount
                );
            }
        } else if (total > proposal.availableCreditLimit) {
            revert AvailableCreditLimitExceeded(
                proposal.availableCreditLimit - used
            );
        }

        // Create loan terms object
        uint256 collateralUsed_ = (creditAmount * proposal.collateralAmount) /
            proposal.availableCreditLimit;

        terms_ = Terms(
            acceptor,
            proposal.proposer,
            uint40(block.timestamp),
            proposal.loanExpiration,
            proposal.collateralAddress,
            collateralUsed_,
            proposal.creditAddress,
            creditAmount,
            referral
        );
    }

    function _createOffer(
        bytes32 proposalHash_,
        Terms memory offerTerms
    ) internal returns (uint256 offerId_) {
        offerId_ = ++offer_Id;

        Offer storage offer = _offers[offerId_];
        offer.status = OfferStatus.PENDING;
        offer.lender = offerTerms.lender;
        offer.borrower = offerTerms.borrower;
        offer.proposalHash = proposalHash_;
        offer.startTimestamp = offerTerms.startTimestamp;
        offer.loanExpiration = offerTerms.loanExpiration;
        offer.collateralAddress = offerTerms.collateralAddress;
        offer.collateralAmount = offerTerms.collateralAmount;
        offer.creditAddress = offerTerms.creditAddress;
        offer.principalAmount = offerTerms.creditAmount;
        offer.referral = offerTerms.referral;
    }

    function _createLoan(
        Terms memory loanTerms
    ) internal returns (uint256 loanId_) {
        loanId_ = ++loan_Id;

        Loan storage loan = _loans[loanId_];
        loan.status = LoanStatus.RUNNING;
        loan.lender = loanTerms.lender;
        loan.borrower = loanTerms.borrower;
        loan.startTimestamp = loanTerms.startTimestamp;
        loan.loanExpiration = loanTerms.loanExpiration;
        loan.collateralAddress = loanTerms.collateralAddress;
        loan.collateralAmount = loanTerms.collateralAmount;
        loan.creditAddress = loanTerms.creditAddress;
        loan.principalAmount = loanTerms.creditAmount;
        loan.referral = loanTerms.referral;
    }

    function repayLoan(
        uint256 loanId,
        address collateralRecipient
    ) external whenNotPaused {
        Loan storage loan = _loans[loanId];
        uint256 totalInterest;

        if (!_isLoanRepayable(loan.status, loan.loanExpiration)) {
            revert LoanCannotBeRepaid();
        }

        uint256 repaymentAmount = loan.principalAmount +
            getInterestAmount(loanId);
        IERC20Metadata(loan.creditAddress).safeTransferFrom(
            msg.sender,
            address(this),
            repaymentAmount
        );
        if (collateralRecipient == address(0)) {
            collateralRecipient = loan.borrower;
        } else if (msg.sender != loan.borrower) {
            revert CallerNotBorrower();
        }
        IERC20Metadata(loan.collateralAddress).safeTransfer(
            collateralRecipient,
            loan.collateralAmount
        );
        loan.status = LoanStatus.PAID_BACK;

        address loanOwner = loan.lender;

        uint256[2] memory referAmount = this.tryClaimRepaidLoan(
            loanId,
            repaymentAmount,
            loan.creditAddress,
            loanOwner,
            loan.referral,
            (totalInterest * loan.principalAmount) / 100
        );
        emit LoanPaidBack(loanId, referAmount);
    }

    function repayMultipleLoans(
        uint256[] calldata loanIds,
        bytes32 _proposalHash,
        address collateralRecipient
    ) external whenNotPaused {
        if (loanIds.length == 0) return;

        address creditAddress = _loans[loanIds[0]].creditAddress;
        address collateralAddress = _loans[loanIds[0]].collateralAddress;
        uint256 totalRepaymentAmount;
        LoanWithId[] memory loansToRepay = new LoanWithId[](loanIds.length);
        uint256 numLoansToRepay;

        // Filter loans that can be repaid
        for (uint256 i; i < loanIds.length; ++i) {
            uint256 loanId = loanIds[i];
            Loan storage loan = _loans[loanId];

            // Checks: loan can be repaid & credit address is the same for all loanIds
            if (_isLoanRepayable(loan.status, loan.loanExpiration)) {
                if (loan.creditAddress != creditAddress) {
                    revert DifferentCreditAddress(
                        loan.creditAddress,
                        creditAddress
                    );
                }
                // Update loan to repaid state and increment the total repayment amount

                totalRepaymentAmount +=
                    loan.principalAmount +
                    getInterestAmount(loanId);
                loan.status = LoanStatus.PAID_BACK;

                loansToRepay[numLoansToRepay] = LoanWithId(loanId, loan);
                numLoansToRepay++;
            }
        }

        // Transfer the repaid credit to the protocol
        totalRepaymentAmount -= _partialRepayAmount[_proposalHash];

        IERC20Metadata(creditAddress).safeTransferFrom(
            msg.sender,
            address(this),
            totalRepaymentAmount
        );

        for (uint256 i; i < numLoansToRepay; ++i) {
            LoanWithId memory loanData = loansToRepay[i];
            Loan memory loan = loanData.loan;
            uint256 loanId = loanData.loanId;

            if (collateralRecipient != address(0)) {
                if (msg.sender != loan.borrower) {
                    revert CallerNotBorrower();
                }
                IERC20Metadata(loan.collateralAddress).safeTransfer(
                    collateralRecipient,
                    loan.collateralAmount
                );
            } else {
                IERC20Metadata(loan.collateralAddress).safeTransfer(
                    loan.borrower,
                    loan.collateralAmount
                );
            }

            address loanOwner = loan.lender;
            // If current loan owner is not original lender, the loan cannot be repaid directly

            uint256[2] memory referAmount = this.tryClaimRepaidLoan(
                loanId,
                loan.principalAmount + getInterestAmount(loanId),
                loan.creditAddress,
                loanOwner,
                loan.referral,
                getInterestAmount(loanId)
            );

            emit LoanPaidBack(loanId, referAmount);
        }
        IERC20Metadata(collateralAddress).safeTransfer(
            msg.sender,
            _withdrawableCollateral[_proposalHash]
        );
    }

    function tryClaimRepaidLoan(
        uint256 loanId,
        uint256 creditAmount,
        address creditAddress,
        address loanOwner,
        address[] memory referral,
        uint256 totalInterest
    ) external whenNotPaused returns (uint256[2] memory referAmount) {
        if (msg.sender != address(this)) {
            revert UnauthorizedCaller();
        }
        if (referral[0] != address(0)) {
            referAmount[0] = (totalInterest * referralPercent[0]) / 100;
            creditAmount -= referAmount[0];
            if (referral[1] != address(0)) {
                referAmount[1] = (totalInterest * referralPercent[1]) / 100;
                creditAmount -= referAmount[1];
                IERC20Metadata(creditAddress).safeTransfer(
                    referral[1],
                    referAmount[1]
                );
            }

            IERC20Metadata(creditAddress).safeTransfer(
                referral[0],
                referAmount[0]
            );
        }
        IERC20Metadata(creditAddress).safeTransfer(loanOwner, creditAmount);
        delete _loans[loanId];
    }

    function partialRepay(
        uint256[] calldata offerIds,
        bytes32 proposalHash,
        uint256 repayAmount
    ) external nonReentrant whenNotPaused {
        if (repayAmount == 0) {
            revert RepayAmountZero();
        }
        address creditAddress;
        for (uint256 i; i < offerIds.length; ++i) {
            Offer memory offer = _offers[offerIds[i]];
            if (msg.sender != offer.borrower) {
                revert CallerNotBorrower();
            }
            if (offer.status != OfferStatus.ACCEPTED) {
                revert OfferNotAccepted(offerIds[i]);
            }
            if (offer.proposalHash != proposalHash) {
                revert InvalidProposalHash(offer.proposalHash, proposalHash);
            }
            creditAddress = offer.creditAddress;
        }

        IERC20Metadata(creditAddress).safeTransferFrom(
            msg.sender,
            address(this),
            repayAmount
        );
        _creditUsed[proposalHash] -= repayAmount;
        _partialRepayAmount[proposalHash] += repayAmount;

        emit PartialRepay(proposalHash, repayAmount);
    }

    function triggerLiquidation(
        uint256[] memory loanIds,
        address allowanceTarget,
        address txTarget,
        address collateralAddress,
        address creditAddress,
        uint256 collateralAmount,
        bytes32 proposalHash,
        bytes calldata swapCallData
    ) external nonReentrant whenNotPaused {
        if (msg.sender != triggerManager) {
            revert UnauthorizedCaller();
        }
        uint256 fundedAmount;
        address borrower;

        for (uint256 i; i < loanIds.length; ++i) {
            Loan storage loan = _loans[loanIds[i]];
            fundedAmount += loan.principalAmount;
        }

        if (loanIds.length == 0) return;
        uint256 beforeAmount = IERC20Metadata(creditAddress).balanceOf(
            address(this)
        );
        IERC20Metadata token = IERC20Metadata(collateralAddress);
        token.safeApprove(allowanceTarget, 0);
        token.safeApprove(allowanceTarget, collateralAmount);
        (bool success, bytes memory res) = txTarget.call{value: 0}(
            swapCallData
        );
        
        require(success, "0x swap failed");

        uint256 afterAmount = IERC20Metadata(creditAddress).balanceOf(
            address(this)
        );
        uint256 totalInterestAmount = getTotalInterestAmount(loanIds);
        uint256 gross = _partialRepayAmount[proposalHash] +
            afterAmount -
            beforeAmount;
        uint256[2] memory referAmount;
        if (gross <= (totalInterestAmount + fundedAmount)) {
            for (uint256 i; i < loanIds.length; ++i) {
                Loan storage loan = _loans[loanIds[i]];
                loan.status = LoanStatus.LIQUIDATED;
                liquidationTime[loanIds[i]] = block.timestamp;
                uint256 creditPercent = ((loan.principalAmount + getInterestAmount(loanIds[i])) * 100) /
                    (totalInterestAmount + fundedAmount);
                IERC20Metadata(loan.creditAddress).safeTransfer(
                    loan.lender,
                    ((gross * creditPercent) / 100)
                );

                delete _loans[loanIds[i]];
                emit LiquidationTriggered(
                    loanIds[i],
                    block.timestamp,
                    referAmount
                );
            }
        } else {
            uint256 swapAmount = gross - totalInterestAmount - fundedAmount;

            for (uint256 i; i < loanIds.length; ++i) {
                Loan storage loan = _loans[loanIds[i]];
                loan.status = LoanStatus.LIQUIDATED;
                liquidationTime[loanIds[i]] = block.timestamp;

                uint256 creditPercent = ((loan.principalAmount + getInterestAmount(loanIds[i])) * 100) /
                    (totalInterestAmount + fundedAmount);
                uint256 totalReferAmount;
                uint256 protocolAmount;

                if (loan.loanExpiration + 3 days < block.timestamp) {
                    if (loan.referral[0] != address(0)) {
                        referAmount[0] =
                            (getInterestAmount(loanIds[i]) *
                                referralPercent[0]) /
                            100;

                        totalReferAmount += referAmount[0];

                        if (loan.referral[1] != address(0)) {
                            referAmount[1] =
                                (getInterestAmount(loanIds[i]) *
                                    referralPercent[1]) /
                                100;
                            totalReferAmount += referAmount[1];
                            IERC20Metadata(loan.creditAddress).safeTransfer(
                                loan.referral[1],
                                referAmount[1]
                            );
                        }
                        IERC20Metadata(loan.creditAddress).safeTransfer(
                            loan.referral[0],
                            referAmount[0]
                        );
                    }
                    uint256 interestAmount = getInterestAmount(loanIds[i]);
                    IERC20Metadata(loan.creditAddress).safeTransfer(
                        loan.lender,
                        loan.principalAmount + interestAmount - totalReferAmount
                    );
                    borrower = loan.borrower;

                    delete _loans[loanIds[i]];
                    emit LiquidationTriggered(
                        loanIds[i],
                        block.timestamp,
                        referAmount
                    );
                } else {
                    if (loan.referral[0] != address(0)) {
                        referAmount[0] =
                            (getInterestAmount(loanIds[i]) *
                                referralPercent[0]) /
                            100;
                        totalReferAmount += referAmount[0];
                        if (loan.referral[1] != address(0)) {
                            referAmount[1] =
                                (getInterestAmount(loanIds[i]) *
                                    referralPercent[1]) /
                                100;
                            totalReferAmount += referAmount[1];
                            IERC20Metadata(loan.creditAddress).safeTransfer(
                                loan.referral[1],
                                referAmount[1]
                            );
                        }
                        IERC20Metadata(loan.creditAddress).safeTransfer(
                            loan.referral[0],
                            referAmount[0]
                        );
                    }

                    IERC20Metadata(loan.creditAddress).safeTransfer(
                        loan.lender,
                        (loan.principalAmount +
                            getInterestAmount(loanIds[i]) +
                            (swapAmount * creditPercent) /
                            100 -
                            totalReferAmount)
                    );

                    delete _loans[loanIds[i]];
                    emit LiquidationTriggered(
                        loanIds[i],
                        block.timestamp,
                        referAmount
                    );
                }

                if (loan.loanExpiration + 3 days < block.timestamp) {
                    protocolAmount = (swapAmount * 2) / 100;
                    IERC20Metadata(creditAddress).safeTransfer(
                        loan.borrower,
                        (swapAmount - protocolAmount)
                    );
                    IERC20Metadata(creditAddress).safeTransfer(
                        feeCollector,
                        protocolAmount
                    );
                } else {
                    protocolAmount = swapAmount / 2;
                    IERC20Metadata(creditAddress).safeTransfer(
                        feeCollector,
                        protocolAmount
                    );
                }
            }
        }
    }

    /* -------------------------------------------------------------------------- */
    /*                              Public Functions                              */
    /* -------------------------------------------------------------------------- */

    function getProposalHash(
        Proposal memory proposal
    ) public pure returns (bytes32 proposalHash_) {
        return keccak256(abi.encode(proposal));
    }

    /* -------------------------------------------------------------------------- */
    /*                             Internal Functions                             */
    /* -------------------------------------------------------------------------- */

    function _isLoanRepayable(
        LoanStatus status,
        uint40 loanExpiration
    ) internal view returns (bool canBeRepaid_) {
        if (status != LoanStatus.RUNNING) {
            return canBeRepaid_;
        }
        if (loanExpiration + 3 days <= block.timestamp) {
            return canBeRepaid_;
        }
        return true;
    }

    function daysBetween(
        uint256 toTimeStamp,
        uint256 fromTimeStamp
    ) public pure returns (uint256) {
        return
            toTimeStamp >= fromTimeStamp
                ? (toTimeStamp - fromTimeStamp) / 1 days > 3
                    ? 3
                    : (toTimeStamp - fromTimeStamp) / 1 days
                : 0;
    }

    function expiredAPY(
        uint256 baseAPY,
        uint256 daysPassed
    ) public pure returns (uint256) {
        if (daysPassed == 0) {
            return 0;
        }
        uint256 sumMultiplier = ((daysPassed + 1) * (daysPassed + 2)) / 2 - 1;
        return baseAPY * sumMultiplier;
    }

    function getTotalInterestAmount(
        uint256[] memory loanIds
    ) public view returns (uint256) {
        uint256 totalInterest;
        for (uint256 i; i < loanIds.length; ++i) {
            uint256 loanId = loanIds[i];
            totalInterest += getInterestAmount(loanId);
        }
        return totalInterest;
    }

    function getInterestAmount(uint256 loanId) public view returns (uint256) {
        Loan storage loan = _loans[loanId];

        uint256 passedExpirationTime = daysBetween(
            block.timestamp,
            loan.loanExpiration
        );
        uint256 totalInterest;
        if (loan.loanExpiration < block.timestamp) {
            totalInterest =
                (apy[loan.collateralAddress] *
                    (loan.loanExpiration - loan.startTimestamp)) /
                365 days +
                expiredAPY(apy[loan.collateralAddress], passedExpirationTime);
        } else {
            totalInterest =
                (apy[loan.collateralAddress] *
                    (block.timestamp - loan.startTimestamp)) /
                365 days;
        }
        return (totalInterest * loan.principalAmount) / 100;
    }

    function getRepayAmount(
        uint256[] calldata loanIds
    ) external view returns (uint256) {
        uint256 repayAmount;
        for (uint256 i; i < loanIds.length; ++i) {
            uint256 loanId = loanIds[i];
            Loan storage loan = _loans[loanId];

            if (!_isLoanRepayable(loan.status, loan.loanExpiration)) {
                revert LoanCannotBeRepaid();
            }
            uint256 passedExpirationTime = daysBetween(
                block.timestamp,
                loan.loanExpiration
            );
            uint256 totalInterest;
            if (loan.loanExpiration < block.timestamp) {
                totalInterest =
                    (apy[loan.collateralAddress] *
                        (loan.loanExpiration - loan.startTimestamp)) /
                    365 days +
                    expiredAPY(
                        apy[loan.collateralAddress],
                        passedExpirationTime
                    );
            } else {
                totalInterest =
                    (apy[loan.collateralAddress] *
                        (block.timestamp - loan.startTimestamp)) /
                    365 days;
            }
            repayAmount +=
                loan.principalAmount +
                (totalInterest * loan.principalAmount) /
                100;
        }
        return repayAmount;
    }
}
