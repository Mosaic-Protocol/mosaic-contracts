// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    PR_IPaymentRouterClient
} from "@pr/interfaces/PR_IPaymentRouterClient.sol";

/**
 * @title PR_PaymentRouterClient_Mock
 * @notice Mock implementation of PR_PaymentRouterClient for testing
 */
contract PR_PaymentRouterClient_Mock is PR_IPaymentRouterClient {
    // Events to track calls
    event PushPaymentCalled(
        address indexed recipient,
        address indexed paymentToken,
        uint amount,
        uint start,
        uint cliff,
        uint end
    );

    event PushPaymentBatchedCalled(
        uint8 numOfOrders,
        address[] recipients,
        address[] paymentTokens,
        uint[] amounts,
        uint start,
        uint cliff,
        uint end
    );

    // Storage to track calls
    struct PaymentCall {
        address recipient;
        address paymentToken;
        uint amount;
        uint start;
        uint cliff;
        uint end;
    }

    PaymentCall[] public paymentCalls;
    bool public shouldRevert = false;
    bool public supportsInterfaceReturn = true;

    function pushPayment(
        address recipient,
        address paymentToken,
        uint amount,
        uint start,
        uint cliff,
        uint end
    ) external override {
        if (shouldRevert) {
            revert("Mock payment router reverted");
        }

        paymentCalls.push(
            PaymentCall(recipient, paymentToken, amount, start, cliff, end)
        );

        emit PushPaymentCalled(
            recipient, paymentToken, amount, start, cliff, end
        );
    }

    function pushPaymentBatched(
        uint8 numOfOrders,
        address[] calldata recipients,
        address[] calldata paymentTokens,
        uint[] calldata amounts,
        uint start,
        uint cliff,
        uint end
    ) external override {
        if (shouldRevert) {
            revert("Mock payment router reverted");
        }

        emit PushPaymentBatchedCalled(
            numOfOrders, recipients, paymentTokens, amounts, start, cliff, end
        );
    }

    function supportsInterface(bytes4 interfaceId)
        external
        view
        returns (bool)
    {
        if (interfaceId == type(PR_IPaymentRouterClient).interfaceId) {
            return supportsInterfaceReturn;
        }
        return false;
    }

    function getPaymentCallCount() external view returns (uint) {
        return paymentCalls.length;
    }

    function getPaymentCall(uint index)
        external
        view
        returns (PaymentCall memory)
    {
        require(index < paymentCalls.length, "Index out of bounds");
        return paymentCalls[index];
    }

    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }

    function setSupportsInterfaceReturn(bool _supportsInterfaceReturn)
        external
    {
        supportsInterfaceReturn = _supportsInterfaceReturn;
    }

    function reset() external {
        delete paymentCalls;
        shouldRevert = false;
        supportsInterfaceReturn = true;
    }
}
