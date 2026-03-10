// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {PR_IExpectingPayment} from "./interfaces/PR_IExpectingPayment.sol";
import {
    PR_IPaymentRouterClient
} from "./interfaces/PR_IPaymentRouterClient.sol";
import {
    PR_IExpectingPaymentCallback
} from "./interfaces/PR_IExpectingPaymentCallback.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {PR_PaymentRouterClient} from "./PR_PaymentRouterClient.sol";

/**
 * @title   Mosaic Expecting Payment Funding Manager
 *
 * @notice  Funding manager that handles payment expectations with vesting schedules.
 *          Users can deposit tokens and set up payment expectations with start,
 *          cliff, and end times for controlled token distribution.
 *
 * @dev     Extends {CP_Module} and integrates with {PR_PaymentRouterClient} to
 *          manage payment expectations and vesting schedules. Implements callback
 *          mechanism for payment confirmation.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract PR_ExpectingPayment is
    VM_IVaultManager,
    PR_IExpectingPayment,
    CP_Module
{
    using SafeERC20 for IERC20;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(PR_IExpectingPayment).interfaceId
            || interfaceId == type(VM_IVaultManager).interfaceId
            || super.supportsInterface(interfaceId);
    }

    // ========================================================================
    // Storage

    // ------------------------------------------------------------------------
    // State Variables

    /// @notice The token accepted for payments.
    IERC20 internal _paymentToken;

    /// @notice The start span for payment expectations.
    uint internal _startSpan;

    /// @notice The cliff period for payment expectations.
    uint internal _cliff;

    /// @notice The end span for payment expectations.
    uint internal _endSpan;

    /// @notice The callback contract for payment expectations.
    PR_IExpectingPaymentCallback internal _expectingPaymentCallback;

    /// @notice The payment router for managing payments.
    PR_PaymentRouterClient internal _paymentRouter;

    // ------------------------------------------------------------------------
    // Storage Gap

    /// @dev Storage gap for future upgrades.
    uint[50] private __gap;

    // ========================================================================
    // Initialization Functions

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        (address paymentToken_, uint startSpan_, uint cliff_, uint endSpan_) =
            abi.decode(configData, (address, uint, uint, uint));
        _paymentToken = IERC20(paymentToken_);
        _startSpan = startSpan_;
        _cliff = cliff_;
        _endSpan = endSpan_;
        // The payment router and expecting payment callback are set in the
        // setPaymentRouter and setExpectingPaymentCallback functions because
        // the funding manager is deployed first
    }

    // ========================================================================
    // Public Functions - Getter Functions

    // ------------------------------------------------------------------------
    // Token Related Getters

    /// @inheritdoc VM_IVaultManager
    function token() public view virtual returns (IERC20) {
        return _paymentToken;
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Configuration Functions

    /// @notice Sets the payment router.
    /// @param paymentRouter_ The address of the new payment router.
    function setPaymentRouter(address paymentRouter_)
        external
        virtual
        onlyOrchestratorAdmin
        validAddress(paymentRouter_)
    {
        if (!PR_PaymentRouterClient(paymentRouter_)
                .supportsInterface(type(PR_IPaymentRouterClient).interfaceId)) {
            revert Module__PR_ExpectingPayment__InvalidPaymentRouter();
        }
        _paymentRouter = PR_PaymentRouterClient(paymentRouter_);
        emit PaymentRouterUpdated(paymentRouter_);
    }

    /// @notice Sets the expecting payment callback.
    /// @param expectingPaymentCallback_ The address of the new expecting
    ///        payment callback.
    function setExpectingPaymentCallback(address expectingPaymentCallback_)
        external
        virtual
        onlyOrchestratorAdmin
        validAddress(expectingPaymentCallback_)
    {
        _expectingPaymentCallback =
            PR_IExpectingPaymentCallback(expectingPaymentCallback_);
        emit ExpectingPaymentCallbackUpdated(expectingPaymentCallback_);
    }

    // ------------------------------------------------------------------------
    // Deposit Functions

    /// @inheritdoc PR_IExpectingPayment
    function deposit(uint amount_) public virtual {
        if (address(_paymentRouter) == address(0)) {
            revert Module__PR_ExpectingPayment__PaymentRouterNotSet();
        }

        if (address(_expectingPaymentCallback) == address(0)) {
            revert Module__PR_ExpectingPayment__ExpectingPaymentCallbackNotSet();
        }

        // Validate time parameters to prevent invalid vesting schedules
        if (_endSpan <= _startSpan) {
            revert PR_IExpectingPayment.Module__PR_ExpectingPayment__InvalidTimeParameters();
        }

        if (_cliff >= _endSpan) {
            revert PR_IExpectingPayment.Module__PR_ExpectingPayment__InvalidCliffPeriod();
        }

        address from = _msgSender();
        token().safeTransferFrom(from, address(this), amount_);

        uint startTime = block.timestamp + _startSpan;
        uint endTime = block.timestamp + _endSpan;

        _paymentRouter.pushPayment(
            _msgSender(),
            address(_paymentToken),
            amount_,
            startTime,
            _cliff,
            endTime
        );

        _expectingPaymentCallback.onExpectingPayment(
            _msgSender(),
            address(_paymentToken),
            amount_,
            startTime,
            _cliff,
            endTime
        );

        emit PR_IExpectingPayment.Deposit(_msgSender(), amount_);
    }

    // ------------------------------------------------------------------------
    // Transfer Functions

    /// @inheritdoc VM_IVaultManager
    function transferOrchestratorToken(address to_, uint amount_)
        external
        virtual
        onlyPaymentClient
        validAddress(to_)
    {
        token().safeTransfer(to_, amount_);

        emit TransferOrchestratorToken(to_, amount_);
    }
}
