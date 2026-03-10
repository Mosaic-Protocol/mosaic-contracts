// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {
    PR_IPaymentRouterClient
} from "./interfaces/PR_IPaymentRouterClient.sol";
import {
    B_IPaymentClient,
    PR_IPaymentProcessor
} from "@base/interfaces/B_IPaymentClient.sol";

// Internal Dependencies
import {B_PaymentClient, CP_Module} from "@base/B_PaymentClient.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

/**
 * @title   Mosaic Payment Router
 *
 * @notice  This module enables pushing payments directly to the Payment Processor.
 *
 * @dev     Extends {B_PaymentClient} to integrate payment processing with
 *          bounty management, supporting dynamic additions, updates, and the locking
 *          of bounties. Utilizes roles for managing permissions and maintaining robust
 *          control over bounty operations.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract PR_PaymentRouterClient is PR_IPaymentRouterClient, B_PaymentClient {
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(B_PaymentClient)
        returns (bool)
    {
        return interfaceId == type(PR_IPaymentRouterClient).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev	The role that allows the pushing of payments.
    bytes32 public constant PAYMENT_PUSHER_ROLE = "PAYMENT_PUSHER";

    uint8 public constant FLAG_START = 1;
    uint8 public constant FLAG_CLIFF = 2;
    uint8 public constant FLAG_END = 3;

    //--------------------------------------------------------------------------
    // Initializer
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory /* configData */
    ) external virtual override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        // Set the flags for the PaymentOrders (this module uses 3 flags).
        bytes32 flags;
        flags |= bytes32(1 << FLAG_START);
        flags |= bytes32(1 << FLAG_CLIFF);
        flags |= bytes32(1 << FLAG_END);

        __B_PaymentClient_init(flags);
    }

    //--------------------------------------------------------------------------
    // Mutating Functions

    /// @inheritdoc PR_IPaymentRouterClient
    function pushPayment(
        address recipient,
        address paymentToken,
        uint amount,
        uint start,
        uint cliff,
        uint end
    ) public onlyModuleRole(PAYMENT_PUSHER_ROLE) {
        bytes32 flags;
        bytes32[] memory data;

        {
            bytes32[] memory paymentParameters = new bytes32[](3);
            paymentParameters[0] = bytes32(start == 0 ? block.timestamp : start);
            paymentParameters[1] = bytes32(cliff);
            paymentParameters[2] = bytes32(end == 0 ? block.timestamp : end);

            (flags, data) = _assemblePaymentConfig(paymentParameters);
        }

        PaymentOrder memory order = PaymentOrder({
            recipient: recipient,
            paymentToken: paymentToken,
            amount: amount,
            originChainId: block.chainid,
            targetChainId: block.chainid,
            flags: flags,
            data: data
        });

        _addPaymentOrder(order);

        // call PaymentProcessor
        __Module_orchestrator.paymentProcessor()
            .processPayments(B_IPaymentClient(address(this)));
    }

    /// @inheritdoc PR_IPaymentRouterClient
    function pushPaymentBatched(
        uint8 numOfOrders,
        address[] calldata recipients,
        address[] calldata paymentTokens,
        uint[] calldata amounts,
        uint start,
        uint cliff,
        uint end
    ) public onlyModuleRole(PAYMENT_PUSHER_ROLE) {
        // Validate all arrays have the same length
        if (
            recipients.length != numOfOrders
                || paymentTokens.length != numOfOrders
                || amounts.length != numOfOrders
        ) {
            revert Module__PR_PaymentRouterClient__ArrayLengthMismatch();
        }

        bytes32 flags;
        bytes32[] memory data;

        {
            bytes32[] memory paymentParameters = new bytes32[](3);
            paymentParameters[0] = bytes32(start);
            paymentParameters[1] = bytes32(cliff);
            paymentParameters[2] = bytes32(end);

            (flags, data) = _assemblePaymentConfig(paymentParameters);
        }

        // Loop through the arrays and add Payments
        for (uint8 i = 0; i < numOfOrders; i++) {
            _addPaymentOrder(
                PaymentOrder({
                    recipient: recipients[i],
                    paymentToken: paymentTokens[i],
                    amount: amounts[i],
                    originChainId: block.chainid,
                    targetChainId: block.chainid,
                    flags: flags,
                    data: data
                })
            );
        }

        // call PaymentProcessor
        __Module_orchestrator.paymentProcessor()
            .processPayments(B_IPaymentClient(address(this)));
    }
}
