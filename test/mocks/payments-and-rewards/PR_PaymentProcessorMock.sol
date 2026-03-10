// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {IERC20} from "@oz/token/ERC20/IERC20.sol";

import {ERC165} from "@oz/utils/introspection/ERC165.sol";

import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";
import {B_IPaymentClient} from "@base/interfaces/B_IPaymentClient.sol";
import {CP_IModule} from "@cp/CP_Module.sol";

contract PR_PaymentProcessorMock is PR_IPaymentProcessor, ERC165 {
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(ERC165)
        returns (bool)
    {
        bytes4 interfaceId_IPaymentProcessor =
            type(PR_IPaymentProcessor).interfaceId;
        bytes4 interfaceId_IModule = type(CP_IModule).interfaceId;
        return interfaceId == interfaceId_IPaymentProcessor
            || interfaceId == interfaceId_IModule
            || super.supportsInterface(interfaceId);
    }

    uint public processPaymentsTriggered;
    bool public validOrder = true;

    //--------------------------------------------------------------------------
    // PR_IPaymentProcessor Functions

    function processPayments(
        B_IPaymentClient /*client*/
    )
        external
    {
        emit PaymentOrderProcessed(
            address(0),
            address(0),
            address(0),
            0,
            0,
            0,
            bytes32(0),
            new bytes32[](0)
        );
        processPaymentsTriggered += 1;
    }

    function cancelRunningPayments(B_IPaymentClient) external {}

    function token() external pure returns (IERC20) {
        return IERC20(address(0));
    }

    function deleteAllPayments(B_IPaymentClient client) external {
        client.collectPaymentOrders();
    }

    function unclaimable(address, address, address)
        external
        view
        returns (uint)
    {}

    function claimPreviouslyUnclaimable(address, address, address) external {}

    function validPaymentOrder(B_IPaymentClient.PaymentOrder memory)
        external
        view
        returns (bool)
    {
        return validOrder;
    }

    // Mock Functions

    function flipValidOrder() external {
        validOrder = !validOrder;
    }
}
