// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

import {
    CP_Module,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/CP_Module.sol";

// SuT
import {B_PaymentClient, B_IPaymentClient} from "@base/B_PaymentClient.sol";

// Internal Interfaces
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

contract B_PaymentClient_Exposed is B_PaymentClient {
    mapping(address => bool) authorized;

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory // configData
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    //--------------------------------------------------------------------------
    // B_IPaymentClient Wrapper Functions

    function exposed_addPaymentOrder(PaymentOrder memory order) external {
        _addPaymentOrder(order);
    }

    // add a payment order without checking the arguments
    function addPaymentOrderUnchecked(PaymentOrder memory order) external {
        // Add order's token amount to current outstanding amount.
        _outstandingTokenAmounts[order.paymentToken] += order.amount;

        // Add new order to list of oustanding orders.
        _orders.push(order);

        emit PaymentOrderAdded(
            order.recipient,
            order.paymentToken,
            order.amount,
            order.originChainId,
            order.targetChainId,
            order.flags,
            order.data
        );
    }

    function exposed_addPaymentOrders(PaymentOrder[] memory orders) external {
        _addPaymentOrders(orders);
    }

    // for testing the original functionality of the internal functions I created these placeholders

    function exposed_ensureTokenBalance(address token) external {
        return _ensureTokenBalance(token);
    }

    function exposed_ensureTokenAllowance(
        PR_IPaymentProcessor spender,
        address token
    ) external {
        return _ensureTokenAllowance(spender, token);
    }

    function exposed_isAuthorizedPaymentProcessor(PR_IPaymentProcessor processor)
        external
        view
        returns (bool)
    {
        return _isAuthorizedPaymentProcessor(processor);
    }

    function exposed_outstandingTokenAmount(address token, uint amount)
        external
    {
        _outstandingTokenAmounts[token] = amount;
    }

    function exposed_setFlags(bytes32 flags_) external {
        _setFlags(flags_);
    }

    function exposed_assemblePaymentConfig(bytes32[] memory flagValues_)
        external
        view
        returns (bytes32 flags_, bytes32[] memory data_)
    {
        return _assemblePaymentConfig(flagValues_);
    }
}
