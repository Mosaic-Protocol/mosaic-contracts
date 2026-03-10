// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

interface PR_IExpectingPaymentCallback {
    /// @notice Callback function called when a payment expectation is created.
    /// @param payer_ Address of the payer.
    /// @param paymentToken_ Address of the payment token.
    /// @param amount_ Amount of the payment.
    /// @param start_ Start timestamp for vesting.
    /// @param cliff_ Cliff timestamp for vesting.
    /// @param end_ End timestamp for vesting.
    function onExpectingPayment(
        address payer_,
        address paymentToken_,
        uint amount_,
        uint start_,
        uint cliff_,
        uint end_
    ) external;
}
