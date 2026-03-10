// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// SuT
import {B_PaymentClient, B_IPaymentClient} from "@base/B_PaymentClient.sol";

// Internal Interfaces
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

contract B_PaymentClientMock is B_PaymentClient {
    ERC20Mock token;

    mapping(address => uint) public amountPaidCounter;
    mapping(address => bool) authorized;

    //--------------------------------------------------------------------------
    // Mock Functions

    function setIsAuthorized(address who, bool to) external {
        authorized[who] = to;
    }

    function setOrchestrator(CP_IWorkflowCoordinator orchestrator) external {
        __Module_orchestrator = orchestrator;
    }

    function setToken(ERC20Mock token_) external {
        token = token_;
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

    function exposed_addToOutstandingTokenAmounts(address token_, uint amount_)
        external
    {
        _outstandingTokenAmounts[token_] += amount_;
    }

    //--------------------------------------------------------------------------
    // B_IPaymentClient Overriden Functions

    function _ensureTokenBalance(address token_)
        internal
        override(B_PaymentClient)
    {
        uint amount = _outstandingTokenAmounts[token_];

        if (ERC20Mock(token_).balanceOf(address(this)) >= amount) {
            return;
        } else {
            uint amtToMint = amount - ERC20Mock(token_).balanceOf(address(this));
            token.mint(address(this), amtToMint);
        }
    }

    function _ensureTokenAllowance(PR_IPaymentProcessor spender, address _token)
        internal
        override(B_PaymentClient)
    {
        token.approve(address(spender), _outstandingTokenAmounts[_token]);
    }

    function _isAuthorizedPaymentProcessor(PR_IPaymentProcessor)
        internal
        view
        override(B_PaymentClient)
        returns (bool)
    {
        return authorized[_msgSender()];
    }

    function amountPaid(address _token, uint amount)
        public
        override(B_PaymentClient)
    {
        amountPaidCounter[_token] += amount;

        _outstandingTokenAmounts[_token] -= amount;
    }
}
