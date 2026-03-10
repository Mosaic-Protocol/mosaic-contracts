// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title PR_ExpectingPaymentCallbackMock
 * @notice Mock implementation of ExpectingPaymentCallback interface for testing
 */
contract PR_ExpectingPaymentCallbackMock {
    // Events to track callback calls
    event OnExpectingPaymentCalled(
        address indexed payer,
        address indexed paymentToken,
        uint amount,
        uint start,
        uint cliff,
        uint end
    );

    // Storage to track calls
    struct CallData {
        address payer;
        address paymentToken;
        uint amount;
        uint start;
        uint cliff;
        uint end;
    }

    CallData[] public calls;
    bool public shouldRevert = false;

    function onExpectingPayment(
        address payer,
        address paymentToken,
        uint amount,
        uint start,
        uint cliff,
        uint end
    ) external {
        if (shouldRevert) {
            revert("Mock callback reverted");
        }

        calls.push(CallData(payer, paymentToken, amount, start, cliff, end));

        emit OnExpectingPaymentCalled(
            payer, paymentToken, amount, start, cliff, end
        );
    }

    function getCallCount() external view returns (uint) {
        return calls.length;
    }

    function getCall(uint index) external view returns (CallData memory) {
        require(index < calls.length, "Index out of bounds");
        return calls[index];
    }

    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }

    function reset() external {
        delete calls;
        shouldRevert = false;
    }
}
