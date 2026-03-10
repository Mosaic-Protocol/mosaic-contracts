// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

/**
 * @title   Mosaic Expecting Payment Funding Manager Interface
 *
 * @notice  Interface for the Expecting Payment Funding Manager module that handles
 *          payment expectations and deposits with vesting schedules.
 *
 * @dev     This interface defines the contract for managing expected payments
 *          with start, cliff, and end times for vesting schedules.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface PR_IExpectingPayment {
    // ========================================================================
    // Errors

    // ------------------------------------------------------------------------
    // Configuration Errors

    /// @notice Payment router is invalid or not properly configured.
    error Module__PR_ExpectingPayment__InvalidPaymentRouter();

    /// @notice Payment router is not set.
    error Module__PR_ExpectingPayment__PaymentRouterNotSet();

    /// @notice Expecting payment callback is not set.
    error Module__PR_ExpectingPayment__ExpectingPaymentCallbackNotSet();

    // ------------------------------------------------------------------------
    // Validation Errors

    /// @notice Invalid time parameters provided for vesting schedule.
    error Module__PR_ExpectingPayment__InvalidTimeParameters();

    /// @notice Cliff period is greater than end span.
    error Module__PR_ExpectingPayment__InvalidCliffPeriod();

    // ========================================================================
    // Events

    // ------------------------------------------------------------------------
    // Operation Events

    /// @notice Event emitted when a deposit takes place.
    /// @param from_ The address depositing tokens.
    /// @param amount_ The amount of tokens deposited.
    event Deposit(address indexed from_, uint amount_);

    // ------------------------------------------------------------------------
    // Configuration Events

    /// @notice Event emitted when the payment router is updated.
    /// @param paymentRouter_ The address of the new payment router.
    event PaymentRouterUpdated(address indexed paymentRouter_);

    /// @notice Event emitted when the expecting payment callback is updated.
    /// @param expectingPaymentCallback_ The address of the new expecting
    ///        payment callback.
    event ExpectingPaymentCallbackUpdated(address indexed expectingPaymentCallback_);

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Deposit Functions

    /// @notice Deposits the specified amount and sets up payment expectations.
    /// @param amount_ The amount to deposit.
    function deposit(uint amount_) external;
}
