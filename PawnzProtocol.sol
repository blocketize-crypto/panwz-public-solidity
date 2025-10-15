// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

contract PawnzProtocol is EIP712 {
    using ECDSA for bytes32;

    struct LimitOrder {
        address makerToken;
        address takerToken;
        uint128 makerAmount;
        uint128 takerAmount;
        address maker;
        address taker;
        uint64 expiry;
        uint256 salt;
    }

    bytes32 public constant LIMIT_ORDER_TYPEHASH = keccak256(
        "LimitOrder(address makerToken,address takerToken,uint128 makerAmount,uint128 takerAmount,address maker,address taker,uint64 expiry,uint256 salt)"
    );

    mapping(bytes32 => bool) public filled;
    mapping(bytes32 => bool) public cancelled;

    address public feeCollector;
    uint256 public feePercent;

    event OrderFilled(bytes32 indexed orderHash, address indexed taker, uint256 timestamp, bytes signature);
    event OrderCancelled(bytes32 indexed orderHash, address indexed maker, uint256 timestamp, bytes signature);

    constructor(address _feeCollector, uint256 _feePercent) EIP712("Pawnz Protocol", "1.0") {
        feeCollector = _feeCollector;
        feePercent = _feePercent;
    }

    function updateFeeInfo(address newFeeCollector, uint256 newFeePercent) external {
        require(msg.sender == feeCollector, "Unauthorized");
        feeCollector = newFeeCollector;
        feePercent = newFeePercent;
    }

    function fillLimitOrder(LimitOrder calldata order, bytes calldata signature) external payable {
        require(block.timestamp <= order.expiry, "Order expired");
        require(order.taker == address(0) || order.taker == msg.sender, "Not authorized taker");

        bytes32 orderHash = _hashTypedDataV4(hashOrder(order));
        require(!filled[orderHash], "Order already filled");
        require(!cancelled[orderHash], "Order cancelled");

        address signer = ECDSA.recover(orderHash, signature);
        require(signer == order.maker, "Invalid signature");

        filled[orderHash] = true;

        uint256 takerFeeAmount = (order.takerAmount * feePercent) / 100;
        uint256 makerFeeAmount = (order.makerAmount * feePercent) / 100;

        // Transfer takerToken from taker to maker
        if (order.takerToken == address(0)) {
            // ETH
            require(msg.value == order.takerAmount, "Incorrect ETH sent");
            (bool sent1, ) = payable(order.maker).call{value: order.takerAmount - takerFeeAmount}("");
            require(sent1, "Failed to send ETH to maker");
            (bool sent2, ) = payable(feeCollector).call{value: takerFeeAmount}("");
            require(sent2, "Failed to send ETH to fee collector");
        } else {
            require(msg.value == 0, "ETH not accepted for ERC20");
            require(
                IERC20(order.takerToken).transferFrom(msg.sender, order.maker, order.takerAmount - takerFeeAmount),
                "Taker token transfer failed"
            );
            require(
                IERC20(order.takerToken).transferFrom(msg.sender, feeCollector, takerFeeAmount),
                "Taker token transfer failed"
            );
        }

        // Transfer makerToken from maker to taker
        if (order.makerToken == address(0)) {
            // ETH
            require(address(this).balance >= order.makerAmount, "Insufficient contract ETH");
            payable(msg.sender).transfer(order.makerAmount);
            (bool sent1, ) = payable(msg.sender).call{value: order.makerAmount - makerFeeAmount}("");
            require(sent1, "Failed to send ETH to taker");
            (bool sent2, ) = payable(feeCollector).call{value: makerFeeAmount}("");
            require(sent2, "Failed to send ETH to fee collector");
        } else {
            require(
                IERC20(order.makerToken).transferFrom(order.maker, msg.sender, order.makerAmount - makerFeeAmount),
                "Maker token transfer failed"
            );
            require(
                IERC20(order.makerToken).transferFrom(order.maker, feeCollector, makerFeeAmount),
                "Maker token transfer failed"
            );
        }

        emit OrderFilled(orderHash, msg.sender, block.timestamp, signature);
    }

    function cancelLimitOrder(LimitOrder calldata order, bytes calldata signature) external {
        require(msg.sender == order.maker, "Only maker can cancel");
        bytes32 orderHash = _hashTypedDataV4(hashOrder(order));
        require(!filled[orderHash], "Order already filled");
        require(!cancelled[orderHash], "Order already cancelled");
        cancelled[orderHash] = true;
        emit OrderCancelled(orderHash, msg.sender, block.timestamp, signature);
    }

    function hashOrder(LimitOrder calldata order) public pure returns (bytes32) {
        return keccak256(abi.encode(
            LIMIT_ORDER_TYPEHASH,
            order.makerToken,
            order.takerToken,
            order.makerAmount,
            order.takerAmount,
            order.maker,
            order.taker,
            order.expiry,
            order.salt
        ));
    }

    // Allow contract to receive ETH
    receive() external payable {}
}