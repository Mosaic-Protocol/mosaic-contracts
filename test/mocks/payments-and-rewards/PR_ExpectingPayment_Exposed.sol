// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Interfaces
import {
    PR_IExpectingPaymentCallback
} from "@pr/interfaces/PR_IExpectingPaymentCallback.sol";

// Internal Dependencies
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";

/**
 * @title PR_ExpectingPayment_Exposed
 * @notice Exposes internal functions and state variables of PR_ExpectingPayment
 *         for testing purposes
 */
contract PR_ExpectingPayment_Exposed is PR_ExpectingPayment {
    // ========================================================================
    // Exposed Getters for Testing

    /// @notice Exposes the payment token for testing
    /// @return paymentToken_ The payment token address
    function paymentToken() external view returns (IERC20) {
        return _paymentToken;
    }

    /// @notice Exposes the start span for testing
    /// @return startSpan_ The start span value
    function startSpan() external view returns (uint) {
        return _startSpan;
    }

    /// @notice Exposes the cliff period for testing
    /// @return cliff_ The cliff period value
    function cliff() external view returns (uint) {
        return _cliff;
    }

    /// @notice Exposes the end span for testing
    /// @return endSpan_ The end span value
    function endSpan() external view returns (uint) {
        return _endSpan;
    }

    /// @notice Exposes the expecting payment callback for testing
    /// @return expectingPaymentCallback_ The callback address
    function expectingPaymentCallback()
        external
        view
        returns (PR_IExpectingPaymentCallback)
    {
        return _expectingPaymentCallback;
    }

    /// @notice Exposes the payment router for testing
    /// @return paymentRouter_ The payment router address
    function paymentRouter() external view returns (PR_PaymentRouterClient) {
        return _paymentRouter;
    }
}
